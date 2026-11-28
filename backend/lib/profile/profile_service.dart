import 'dart:convert';
import 'dart:math';

import 'package:postgres/postgres.dart';

import 'avatar_storage.dart';
import 'profile_rules.dart';
import '../safety/block_helpers.dart';

class ProfileResponse {
  const ProfileResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class ProfileService {
  ProfileService({
    required Pool<Object?> pool,
    required AvatarStorage avatars,
    DateTime Function()? clock,
  }) : _pool = pool,
       _avatars = avatars,
       _clock = clock ?? (() => DateTime.now().toUtc());

  final Pool<Object?> _pool;
  final AvatarStorage _avatars;
  final DateTime Function() _clock;

  static const _levelLabels = <Map<String, String>>[
    {'id': 'elementary', 'label': 'Elementary'},
    {'id': 'high_school', 'label': 'High school'},
    {'id': 'senior_high', 'label': 'Senior high'},
    {'id': 'college', 'label': 'College'},
    {'id': 'adult', 'label': 'Adult learner'},
  ];

  static const _dayIndexes = <String, int>{
    'mon': 1,
    'tue': 2,
    'wed': 3,
    'thu': 4,
    'fri': 5,
    'sat': 6,
    'sun': 7,
  };

  static const _barangayCentroids = <String, (double, double)>{
    'del pilar': (9.1202, 125.5361),
    'calibunan': (9.1020, 125.5210),
    'comagascas': (9.1390, 125.5480),
    'katugasan': (9.1080, 125.5010),
    'concepcion': (9.1320, 125.5400),
    'san agustin': (9.1450, 125.5300),
    'san jose': (9.1180, 125.5280),
    'mabini': (9.1100, 125.5450),
    'la union': (9.1350, 125.5150),
    'sanghan': (9.1000, 125.5400),
    'marang': (9.1500, 125.5600),
    'tagmamarkay': (9.0900, 125.5100),
    'tagongtong': (9.1600, 125.5200),
    'tubo-tubo': (9.0800, 125.5500),
  };

  Future<ProfileResponse> subjects(String query) async {
    final normalized = query.trim();
    final rows = normalized.isEmpty
        ? await _pool.execute(
            'SELECT id, name, category FROM subjects '
            'ORDER BY category, name',
          )
        : await _pool.execute(
            'SELECT id, name, category FROM subjects '
            'WHERE name ILIKE \$1 OR category ILIKE \$1 '
            'ORDER BY category, name',
            parameters: ['%$normalized%'],
          );
    return ProfileResponse(200, {
      'subjects': [
        for (final row in rows)
          {'id': row[0], 'name': row[1], 'category': row[2]},
      ],
    });
  }

  ProfileResponse levels() => ProfileResponse(200, {'levels': _levelLabels});

  Future<ProfileResponse> myProfile(int userId) async {
    final snapshot = await _loadSnapshot(userId);
    if (snapshot == null) return _notFound();
    return ProfileResponse(200, {'profile': _profilePayload(snapshot)});
  }

  Future<ProfileResponse> myCompleteness(int userId) async {
    final snapshot = await _loadSnapshot(userId);
    if (snapshot == null) return _notFound();
    final result = ProfileRules.completeness(
      profile: snapshot.profile,
      subjects: snapshot.subjects,
      availability: snapshot.availability,
    );
    return ProfileResponse(200, {
      'percent': result.percent,
      'requiredComplete': result.requiredComplete,
      'missing': result.missing,
    });
  }

  Future<ProfileResponse> updateMyProfile({
    required int userId,
    required Map<String, Object?> body,
  }) {
    return _pool.runTx((session) async {
      final snapshot = await _loadSnapshot(userId, session: session);
      if (snapshot == null) return _notFound();

      final profile = Map<String, Object?>.from(snapshot.profile);
      final user = Map<String, Object?>.from(snapshot.user);
      final errors = <String, String>{};
      String? updatedName;
      (String, String?, String)? updatedNameParts;

      if (body.containsKey('name')) {
        final name = _normalizeWhitespace(_string(body['name']));
        if (name.length < 2 || name.length > 80) {
          errors['name'] = 'Enter your full name (2-80 characters).';
        } else {
          updatedName = name;
          user['name'] = name;
        }
      }

      const nameKeys = {'firstName', 'middleName', 'lastName'};
      if (body.keys.any(nameKeys.contains)) {
        final firstRaw = _string(
          body['firstName'] ?? user['first_name'],
        ).trim();
        final middleRaw = _string(
          body['middleName'] ?? user['middle_name'],
        ).trim();
        final lastRaw = _string(body['lastName'] ?? user['last_name']).trim();
        final first = _validNamePart(firstRaw) ? firstRaw : null;
        final middle = middleRaw.isEmpty
            ? null
            : _validNamePart(middleRaw)
            ? middleRaw
            : null;
        final last = _validNamePart(lastRaw) ? lastRaw : null;
        if (first == null) {
          errors['firstName'] = 'Use letters only, up to 50 characters.';
        }
        if (middleRaw.isNotEmpty && middle == null) {
          errors['middleName'] = 'Use letters only, up to 50 characters.';
        }
        if (last == null) {
          errors['lastName'] = 'Use letters only, up to 50 characters.';
        }
        if (first != null && last != null) {
          final composed = [first, if (middle != null) middle, last].join(' ');
          if (composed.length > 80) {
            errors['lastName'] = 'Your full name is too long.';
          } else if (errors.isEmpty) {
            updatedName = composed;
            updatedNameParts = (first, middle, last);
            user['name'] = composed;
            user['first_name'] = first;
            user['middle_name'] = middle;
            user['last_name'] = last;
          }
        }
      }

      if (body.containsKey('headline')) {
        profile['headline'] = _optionalText(
          body['headline'],
          120,
          'headline',
          errors,
          'headline',
        );
      }
      if (body.containsKey('bio')) {
        final bio = _string(body['bio']).trim();
        if (bio.length > 600) {
          errors['bio'] = 'Keep the bio under 600 characters.';
        } else {
          profile['bio'] = bio.isEmpty ? null : bio;
        }
      }
      if (body.containsKey('birthdate')) {
        final value = _string(body['birthdate']).trim();
        if (value.isEmpty) {
          profile['birthdate'] = null;
        } else {
          final date = DateTime.tryParse(value);
          if (date == null ||
              date.toIso8601String().substring(0, 10) != value ||
              date.isAfter(DateTime.now())) {
            errors['birthdate'] = 'Use a valid date.';
          } else {
            profile['birthdate'] = value;
          }
        }
      }
      if (body.containsKey('gender')) {
        final gender = _string(body['gender']).trim();
        if (gender.isNotEmpty && !ProfileRules.genders.contains(gender)) {
          errors['gender'] = 'Choose a valid gender option.';
        } else {
          profile['gender'] = gender.isEmpty ? null : gender;
        }
      }
      if (body.containsKey('phone')) {
        profile['phone'] = _parsePhone(body['phone'], errors);
      }
      if (body.containsKey('addressLine')) {
        profile['address_line'] = _optionalText(
          body['addressLine'],
          160,
          'addressLine',
          errors,
          'address',
        );
      }
      if (body.containsKey('province')) {
        profile['province'] = _optionalText(
          body['province'],
          80,
          'province',
          errors,
          'province',
        );
      }
      if (body.containsKey('postalCode')) {
        final postalCode = _string(
          body['postalCode'],
        ).replaceAll(RegExp(r'\s+'), '');
        if (postalCode.isNotEmpty &&
            !RegExp(r'^\d{4,10}$').hasMatch(postalCode)) {
          errors['postalCode'] = 'Use a 4-10 digit ZIP code.';
        } else {
          profile['postal_code'] = postalCode.isEmpty ? null : postalCode;
        }
      }
      for (final field in const [
        ('school', 'school', 120),
        ('gradeLevel', 'grade_level', 40),
        ('course', 'course', 120),
        ('education', 'education', 80),
      ]) {
        if (body.containsKey(field.$1)) {
          profile[field.$2] = _optionalText(
            body[field.$1],
            field.$3,
            field.$1,
            errors,
            field.$1,
          );
        }
      }
      if (body.containsKey('experienceYears')) {
        final value = body['experienceYears'];
        if (value == null || value == '') {
          profile['experience_years'] = null;
        } else {
          final years = value is int ? value : int.tryParse(value.toString());
          if (years == null || years < 0 || years > 60) {
            errors['experienceYears'] = 'Enter between 0 and 60 years.';
          } else {
            profile['experience_years'] = years;
          }
        }
      }
      if (body.containsKey('showPhone')) {
        if (body['showPhone'] is! bool) {
          errors['showPhone'] = 'Choose a valid visibility option.';
        } else {
          profile['show_phone'] = body['showPhone'];
        }
      }
      if (body.containsKey('showAddress')) {
        if (body['showAddress'] is! bool) {
          errors['showAddress'] = 'Choose a valid visibility option.';
        } else {
          profile['show_address'] = body['showAddress'];
        }
      }
      if (body.containsKey('status')) {
        final status = _string(body['status']).trim();
        if (!ProfileRules.statuses.contains(status)) {
          errors['status'] = 'Choose a valid status.';
        } else {
          profile['status'] = status;
        }
      }
      if (body.containsKey('format')) {
        final format = _string(body['format']).trim();
        if (!ProfileRules.formats.contains(format)) {
          errors['format'] = 'Choose a session format.';
        } else {
          profile['format'] = format;
        }
      }
      if (body.containsKey('area')) {
        final area = body['area'];
        if (area is! Map) {
          errors['area'] = 'Enter your barangay and city.';
        } else {
          final barangay = _string(area['barangay']).trim();
          final city = _string(area['city']).trim();
          if (barangay.length > 80) {
            errors['area'] = 'Keep the barangay under 80 characters.';
          } else if (city.length > 80) {
            errors['area'] = 'Keep the city under 80 characters.';
          } else {
            profile['area_barangay'] = barangay.isEmpty ? null : barangay;
            profile['area_city'] = city.isEmpty ? 'Cabadbaran City' : city;
          }
        }
      }

      if (body.containsKey('rateCentavos')) {
        profile['rate_centavos'] = ProfileRules.parseMoney(
          body['rateCentavos'],
          field: 'rate',
          errors: errors,
        );
      }
      if (body.containsKey('budgetMinCentavos')) {
        profile['budget_min_centavos'] = ProfileRules.parseMoney(
          body['budgetMinCentavos'],
          field: 'budget',
          errors: errors,
        );
      }
      if (body.containsKey('budgetMaxCentavos')) {
        profile['budget_max_centavos'] = ProfileRules.parseMoney(
          body['budgetMaxCentavos'],
          field: 'budget',
          errors: errors,
        );
      }
      final budgetMin = profile['budget_min_centavos'] as int?;
      final budgetMax = profile['budget_max_centavos'] as int?;
      if (budgetMin != null && budgetMax != null && budgetMin > budgetMax) {
        errors['budget'] =
            'The minimum budget cannot be higher than the maximum.';
      }

      if (body.containsKey('styleTags')) {
        final tags = ProfileRules.parseTags(
          body['styleTags'],
          allowed: ProfileRules.styleTags,
          field: 'styleTags',
          errors: errors,
        );
        if (tags != null) profile['style_tags'] = tags;
      }
      if (body.containsKey('goalTags')) {
        final tags = ProfileRules.parseTags(
          body['goalTags'],
          allowed: ProfileRules.goalTags,
          field: 'goalTags',
          errors: errors,
        );
        if (tags != null) profile['goal_tags'] = tags;
      }

      var subjects = snapshot.subjects;
      final subjectsProvided = body.containsKey('subjects');
      if (subjectsProvided) {
        final knownSubjects = await session.execute('SELECT id FROM subjects');
        final parsed = ProfileRules.parseSubjects(
          body['subjects'],
          subjectIds: {for (final row in knownSubjects) row[0] as String},
          role: snapshot.user['role']! as String,
          errors: errors,
        );
        if (parsed != null) subjects = parsed;
      }

      var availability = snapshot.availability;
      final availabilityProvided = body.containsKey('availability');
      if (availabilityProvided) {
        final parsed = ProfileRules.parseAvailability(
          body['availability'],
          errors: errors,
        );
        if (parsed != null) availability = parsed;
      }

      var onboardingStep = snapshot.profile['onboarding_step']! as int;
      if (body.containsKey('onboardingStep')) {
        final value = body['onboardingStep'];
        final parsed = value is int ? value : int.tryParse('$value');
        if (parsed == null || parsed < 1 || parsed > 8) {
          errors['onboardingStep'] = 'Choose a valid step.';
        } else {
          onboardingStep = parsed;
        }
      }

      if (errors.isNotEmpty) return _validation(errors);

      final completeness = ProfileRules.completeness(
        profile: profile,
        subjects: subjects,
        availability: availability,
      );
      final finish = body['onboardingCompleted'] == true;
      if (finish && !completeness.requiredComplete) {
        final requiredErrors = <String, String>{};
        const requiredFields = {
          'bio',
          'subjects',
          'availability',
          'rate',
          'budget',
          'format',
          'area',
        };
        for (final missing in completeness.missing) {
          final field = missing['field']! as String;
          if (requiredFields.contains(field)) {
            requiredErrors[field] = switch (field) {
              'bio' => 'Write a short bio (at least 10 characters).',
              'subjects' => 'Add at least one subject.',
              'availability' => 'Add at least one availability slot.',
              'rate' => 'Add your hourly rate.',
              'budget' => 'Add your budget range.',
              'format' => 'Choose a session format.',
              'area' => 'Add your barangay.',
              _ => 'Complete this field.',
            };
          }
        }
        return _validation(
          requiredErrors.isEmpty
              ? {'profile': 'Complete the required profile fields.'}
              : requiredErrors,
          message: 'Complete the required profile fields before finishing.',
        );
      }
      if (finish) {
        final questions = await session.execute(
          'SELECT COUNT(*) FROM user_security_questions WHERE user_id = \$1',
          parameters: [userId],
        );
        if (questions.first[0] != 3) {
          return _validation({
            'securityQuestions': 'Choose 3 different recovery questions.',
          }, message: 'Set up your 3 recovery questions before finishing.');
        }
      }

      var completedAt =
          snapshot.profile['onboarding_completed_at'] as DateTime?;
      if (finish) {
        completedAt = _clock().toUtc();
        onboardingStep = 8;
      } else if (!completeness.requiredComplete) {
        completedAt = null;
      }

      final profileId = snapshot.profile['id'] as int?;
      final values = <Object?>[
        profile['bio'],
        profile['birthdate'],
        profile['gender'],
        profile['phone'],
        profile['address_line'],
        profile['province'],
        profile['postal_code'],
        profile['school'],
        profile['grade_level'],
        profile['course'],
        profile['education'],
        profile['experience_years'],
        profile['show_phone'],
        profile['show_address'],
        profile['headline'],
        profile['status'],
        profile['format'],
        profile['area_barangay'],
        profile['area_city'],
        profile['rate_centavos'],
        profile['budget_min_centavos'],
        profile['budget_max_centavos'],
        profile['currency'],
        jsonEncode(profile['style_tags']),
        jsonEncode(profile['goal_tags']),
        completeness.percent,
        onboardingStep,
        completedAt,
        _clock().toUtc(),
      ];
      if (profileId == null) {
        await session.execute(
          'INSERT INTO profiles '
          '(bio, birthdate, gender, phone, address_line, province, postal_code, '
          'school, grade_level, course, education, experience_years, show_phone, '
          'show_address, headline, status, format, area_barangay, area_city, '
          'rate_centavos, budget_min_centavos, budget_max_centavos, currency, '
          'style_tags, goal_tags, completeness, onboarding_step, '
          'onboarding_completed_at, updated_at, user_id) VALUES '
          '(\$1, \$2::date, \$3, \$4, \$5, \$6, \$7, \$8, \$9, \$10, \$11, '
          '\$12, \$13, \$14, \$15, \$16, \$17, \$18, \$19, \$20, \$21, \$22, '
          '\$23, \$24::jsonb, \$25::jsonb, \$26, \$27, \$28, \$29, \$30)',
          parameters: [...values, userId],
        );
      } else {
        await session.execute(
          'UPDATE profiles SET bio = \$1, birthdate = \$2::date, gender = \$3, '
          'phone = \$4, address_line = \$5, province = \$6, postal_code = \$7, '
          'school = \$8, grade_level = \$9, course = \$10, education = \$11, '
          'experience_years = \$12, show_phone = \$13, show_address = \$14, '
          'headline = \$15, status = \$16, format = \$17, area_barangay = \$18, '
          'area_city = \$19, rate_centavos = \$20, budget_min_centavos = \$21, '
          'budget_max_centavos = \$22, currency = \$23, style_tags = \$24::jsonb, '
          'goal_tags = \$25::jsonb, completeness = \$26, onboarding_step = \$27, '
          'onboarding_completed_at = \$28, updated_at = \$29 WHERE id = \$30',
          parameters: [...values, profileId],
        );
      }

      if (subjectsProvided) {
        final idRows = await session.execute(
          'SELECT id FROM profiles WHERE user_id = \$1',
          parameters: [userId],
        );
        final id = idRows.first[0] as int;
        await session.execute(
          'DELETE FROM profile_subjects WHERE profile_id = \$1',
          parameters: [id],
        );
        for (final subject in subjects) {
          await session.execute(
            'INSERT INTO profile_subjects (profile_id, subject_id, level, kind) '
            'VALUES (\$1, \$2, \$3, \$4)',
            parameters: [id, subject['id'], subject['level'], subject['kind']],
          );
        }
      }

      if (availabilityProvided) {
        final idRows = await session.execute(
          'SELECT id FROM profiles WHERE user_id = \$1',
          parameters: [userId],
        );
        final id = idRows.first[0] as int;
        await session.execute(
          'DELETE FROM availability_slots WHERE profile_id = \$1',
          parameters: [id],
        );
        for (final slot in availability) {
          await session.execute(
            'INSERT INTO availability_slots '
            '(profile_id, day_of_week, start_time, end_time, timezone) '
            'VALUES (\$1, \$2, \$3::time, \$4::time, \'Asia/Manila\')',
            parameters: [
              id,
              _dayIndexes[slot['day']]!,
              slot['start'],
              slot['end'],
            ],
          );
        }
      }

      if (updatedName != null) {
        if (updatedNameParts != null) {
          await session.execute(
            'UPDATE users SET name = \$1, first_name = \$2, middle_name = \$3, '
            'last_name = \$4 WHERE id = \$5',
            parameters: [
              updatedName,
              updatedNameParts.$1,
              updatedNameParts.$2,
              updatedNameParts.$3,
              userId,
            ],
          );
        } else {
          await session.execute(
            'UPDATE users SET name = \$1 WHERE id = \$2',
            parameters: [updatedName, userId],
          );
        }
      }

      final updated = await _loadSnapshot(userId, session: session);
      if (updated == null) {
        throw StateError('Profile disappeared during its update transaction.');
      }
      return ProfileResponse(200, {'profile': _profilePayload(updated)});
    });
  }

  Future<ProfileResponse> publicProfile({
    required int viewerId,
    required int profileId,
  }) async {
    final rows = await _pool.execute(
      'SELECT p.id, p.user_id, p.photo_url, p.headline, p.bio, p.gender, '
      'p.school, p.grade_level, p.course, p.education, p.experience_years, '
      'p.phone, p.address_line, p.province, p.postal_code, p.show_phone, '
      'p.show_address, p.status, p.format, p.area_barangay, p.area_city, '
      'p.rate_centavos, p.budget_min_centavos, p.budget_max_centavos, '
      'p.style_tags, p.goal_tags, p.verified_at, p.response_time_mins, '
      'p.last_active_at, u.id, u.role, u.name, u.last_login_at '
      'FROM profiles p JOIN users u ON u.id = p.user_id '
      'WHERE p.id = \$1 AND u.status = \'active\'',
      parameters: [profileId],
    );
    if (rows.isEmpty) return _notFound();
    final row = rows.first;
    final ownerId = row[1] as int;
    if (ownerId != viewerId && await _isBlocked(viewerId, ownerId)) {
      return _notFound();
    }

    final subjectsResult = await _pool.execute(
      'SELECT ps.subject_id, s.name, ps.level FROM profile_subjects ps '
      'JOIN subjects s ON s.id = ps.subject_id '
      'WHERE ps.profile_id = \$1 ORDER BY s.category, s.name',
      parameters: [profileId],
    );
    final availabilityResult = await _pool.execute(
      'SELECT day_of_week, to_char(start_time, \'HH24:MI\'), '
      'to_char(end_time, \'HH24:MI\') FROM availability_slots '
      'WHERE profile_id = \$1 ORDER BY day_of_week, start_time',
      parameters: [profileId],
    );
    final viewerAreaRows = await _pool.execute(
      'SELECT area_barangay, area_city FROM profiles WHERE user_id = \$1',
      parameters: [viewerId],
    );
    final viewerBarangay = viewerAreaRows.isEmpty
        ? null
        : viewerAreaRows.first[0] as String?;
    final viewerCity = viewerAreaRows.isEmpty
        ? null
        : viewerAreaRows.first[1] as String?;
    final matched = ownerId == viewerId || await _isMatched(viewerId, ownerId);
    final profile = <String, Object?>{
      'id': row[0],
      'userId': row[29],
      'role': row[30],
      'name': row[31],
      'photoUrl': row[2],
      'headline': row[3],
      'bio': row[4],
      'gender': row[5],
      'school': row[6],
      'gradeLevel': row[7],
      'course': row[8],
      'education': row[9],
      'experienceYears': row[10],
      'status': row[17],
      'format': row[18],
      'area': {'barangay': row[19], 'city': row[20]},
      'distanceMeters': _distanceMeters(
        viewerBarangay,
        viewerCity,
        row[19] as String?,
        row[20] as String?,
      ),
      'subjects': [
        for (final subject in subjectsResult)
          {'id': subject[0], 'name': subject[1], 'level': subject[2]},
      ],
      'styleTags': _jsonList(row[24]),
      'goalTags': _jsonList(row[25]),
      'availability': [
        for (final slot in availabilityResult)
          if ((slot[0] as int) >= 1 && (slot[0] as int) <= 7)
            {
              'day': ProfileRules.days[(slot[0] as int) - 1],
              'start': slot[1],
              'end': slot[2],
            },
      ],
      'verified': row[26] != null,
      'responseTimeMins': row[27],
      'lastActiveAt': _dateTimeText(row[28] ?? row[32]),
      'reviews': {'count': 0, 'average': null},
    };

    if (matched && (ownerId == viewerId || row[15] == true)) {
      profile['phone'] = row[11];
    }
    if (matched && (ownerId == viewerId || row[16] == true)) {
      profile['address'] = {
        'line': row[12],
        'barangay': row[19],
        'city': row[20],
        'province': row[13],
        'postalCode': row[14],
      };
    }
    if (row[30] == 'tutor') {
      profile['rateCentavos'] = row[21];
    } else {
      profile['budgetMinCentavos'] = row[22];
      profile['budgetMaxCentavos'] = row[23];
    }
    return ProfileResponse(200, {'profile': profile});
  }

  Future<ProfileResponse> uploadAvatar({
    required int userId,
    required String contentType,
    required List<int> bytes,
  }) async {
    if (!AvatarStorage.isSupportedContentType(contentType)) {
      return _validation({'photo': 'Use a JPG, PNG, or WebP image.'});
    }
    if (bytes.isEmpty || bytes.length > AvatarStorage.maxBytes) {
      return _validation({'photo': 'Keep the image under 1 MB.'});
    }
    final extension = _avatars.extensionFor(contentType, bytes);
    if (extension == null) {
      return _validation({'photo': 'That file is not a valid image.'});
    }

    final stored = await _avatars.store(userId, bytes, extension);
    String? oldPhotoUrl;
    ProfileResponse result;
    try {
      final update = await _pool.runTx((session) async {
        final profiles = await session.execute(
          'SELECT id, photo_url FROM profiles WHERE user_id = \$1 FOR UPDATE',
          parameters: [userId],
        );
        if (profiles.isEmpty) {
          return (
            const ProfileResponse(404, {
              'error': {'code': 'NOT_FOUND', 'message': 'Profile not found.'},
            }),
            null as String?,
          );
        }
        final profileId = profiles.first[0] as int;
        oldPhotoUrl = profiles.first[1] as String?;
        await session.execute(
          'UPDATE profiles SET photo_url = \$1, updated_at = \$2 WHERE id = \$3',
          parameters: [stored.photoUrl, _clock().toUtc(), profileId],
        );
        return (
          ProfileResponse(201, {'photoUrl': stored.photoUrl}),
          oldPhotoUrl,
        );
      });
      result = update.$1;
      oldPhotoUrl = update.$2;
    } on Object {
      await _avatars.delete(stored.photoUrl);
      rethrow;
    }
    if (result.statusCode != 201) {
      await _avatars.delete(stored.photoUrl);
      return result;
    }
    await _avatars.delete(oldPhotoUrl);
    return result;
  }

  Future<AvatarFile?> readAvatar(String filename) => _avatars.read(filename);

  Future<_ProfileSnapshot?> _loadSnapshot(
    int userId, {
    Session? session,
  }) async {
    final users = await _execute(
      'SELECT id, role, name, first_name, middle_name, last_name, email '
      'FROM users WHERE id = \$1 AND status = \'active\'',
      parameters: [userId],
      session: session,
    );
    if (users.isEmpty) return null;
    final userRow = users.first;
    final user = <String, Object?>{
      'id': userRow[0],
      'role': userRow[1],
      'name': userRow[2],
      'first_name': userRow[3],
      'middle_name': userRow[4],
      'last_name': userRow[5],
      'email': userRow[6],
    };

    final profiles = await _execute(
      'SELECT id, user_id, photo_url, bio, birthdate, gender, phone, '
      'address_line, province, postal_code, school, grade_level, course, '
      'education, experience_years, show_phone, show_address, headline, '
      'status, format, area_barangay, area_city, rate_centavos, '
      'budget_min_centavos, budget_max_centavos, currency, style_tags, '
      'goal_tags, completeness, onboarding_step, onboarding_completed_at, '
      'verified_at, response_time_mins, last_active_at, created_at, updated_at '
      'FROM profiles WHERE user_id = \$1',
      parameters: [userId],
      session: session,
    );
    final profile = profiles.isEmpty
        ? _emptyProfile(user)
        : _profileFromRow(profiles.first, user);
    final profileId = profile['id'] as int?;

    final subjectRows = profileId == null
        ? <ResultRow>[]
        : await _execute(
            'SELECT ps.subject_id, s.name, ps.level, ps.kind '
            'FROM profile_subjects ps JOIN subjects s ON s.id = ps.subject_id '
            'WHERE ps.profile_id = \$1 ORDER BY s.category, s.name',
            parameters: [profileId],
            session: session,
          );
    final subjects = [
      for (final row in subjectRows)
        <String, Object?>{
          'id': row[0],
          'name': row[1],
          'level': row[2],
          'kind': row[3],
        },
    ];
    final availabilityRows = profileId == null
        ? <ResultRow>[]
        : await _execute(
            'SELECT day_of_week, to_char(start_time, \'HH24:MI\'), '
            'to_char(end_time, \'HH24:MI\') FROM availability_slots '
            'WHERE profile_id = \$1 ORDER BY day_of_week, start_time',
            parameters: [profileId],
            session: session,
          );
    final availability = [
      for (final row in availabilityRows)
        if ((row[0] as int) >= 1 && (row[0] as int) <= 7)
          <String, Object?>{
            'day': ProfileRules.days[(row[0] as int) - 1],
            'start': row[1],
            'end': row[2],
          },
    ];
    final questionRows = await _execute(
      'SELECT COUNT(*) FROM user_security_questions WHERE user_id = \$1',
      parameters: [userId],
      session: session,
    );
    return _ProfileSnapshot(
      user: user,
      profile: profile,
      subjects: subjects,
      availability: availability,
      securityQuestionsSet: questionRows.first[0] == 3,
    );
  }

  Map<String, Object?> _profilePayload(_ProfileSnapshot snapshot) {
    final profile = snapshot.profile;
    final completeness = ProfileRules.completeness(
      profile: profile,
      subjects: snapshot.subjects,
      availability: snapshot.availability,
    );
    return {
      'id': profile['id'],
      'userId': snapshot.user['id'],
      'role': snapshot.user['role'],
      'name': snapshot.user['name'],
      'firstName': snapshot.user['first_name'],
      'middleName': snapshot.user['middle_name'],
      'lastName': snapshot.user['last_name'],
      'email': snapshot.user['email'],
      'photoUrl': profile['photo_url'],
      'bio': profile['bio'],
      'birthdate': _dateText(profile['birthdate']),
      'gender': profile['gender'],
      'phone': profile['phone'],
      'addressLine': profile['address_line'],
      'province': profile['province'],
      'postalCode': profile['postal_code'],
      'school': profile['school'],
      'gradeLevel': profile['grade_level'],
      'course': profile['course'],
      'education': profile['education'],
      'experienceYears': profile['experience_years'],
      'showPhone': profile['show_phone'],
      'showAddress': profile['show_address'],
      'headline': profile['headline'],
      'status': profile['status'],
      'format': profile['format'],
      'area': {
        'barangay': profile['area_barangay'],
        'city': profile['area_city'],
      },
      'subjects': snapshot.subjects,
      'styleTags': profile['style_tags'],
      'goalTags': profile['goal_tags'],
      'rateCentavos': profile['rate_centavos'],
      'budgetMinCentavos': profile['budget_min_centavos'],
      'budgetMaxCentavos': profile['budget_max_centavos'],
      'currency': profile['currency'],
      'availability': snapshot.availability,
      'completeness': completeness.percent,
      'requiredComplete': completeness.requiredComplete,
      'missing': completeness.missing,
      'onboardingStep': profile['onboarding_step'],
      'onboardingCompleted': profile['onboarding_completed_at'] != null,
      'verified': profile['verified_at'] != null,
      'securityQuestionsSet': snapshot.securityQuestionsSet,
      'createdAt': _dateTimeText(profile['created_at']),
      'updatedAt': _dateTimeText(profile['updated_at']),
    };
  }

  Map<String, Object?> _profileFromRow(
    ResultRow row,
    Map<String, Object?> user,
  ) => {
    'id': row[0],
    'user_id': row[1],
    'photo_url': row[2],
    'bio': row[3],
    'birthdate': row[4],
    'gender': row[5],
    'phone': row[6],
    'address_line': row[7],
    'province': row[8],
    'postal_code': row[9],
    'school': row[10],
    'grade_level': row[11],
    'course': row[12],
    'education': row[13],
    'experience_years': row[14],
    'show_phone': row[15],
    'show_address': row[16],
    'headline': row[17],
    'status': row[18],
    'format': row[19],
    'area_barangay': row[20],
    'area_city': row[21],
    'rate_centavos': row[22],
    'budget_min_centavos': row[23],
    'budget_max_centavos': row[24],
    'currency': row[25],
    'style_tags': _jsonList(row[26]),
    'goal_tags': _jsonList(row[27]),
    'completeness': row[28],
    'onboarding_step': row[29],
    'onboarding_completed_at': row[30],
    'verified_at': row[31],
    'response_time_mins': row[32],
    'last_active_at': row[33],
    'created_at': row[34],
    'updated_at': row[35],
    'role': user['role'],
  };

  Map<String, Object?> _emptyProfile(Map<String, Object?> user) => {
    'id': null,
    'user_id': user['id'],
    'photo_url': null,
    'bio': null,
    'birthdate': null,
    'gender': null,
    'phone': null,
    'address_line': null,
    'province': null,
    'postal_code': null,
    'school': null,
    'grade_level': null,
    'course': null,
    'education': null,
    'experience_years': null,
    'show_phone': false,
    'show_address': false,
    'headline': null,
    'status': 'active',
    'format': null,
    'area_barangay': null,
    'area_city': 'Cabadbaran City',
    'rate_centavos': null,
    'budget_min_centavos': null,
    'budget_max_centavos': null,
    'currency': 'PHP',
    'style_tags': <String>[],
    'goal_tags': <String>[],
    'completeness': 0,
    'onboarding_step': 1,
    'onboarding_completed_at': null,
    'verified_at': null,
    'response_time_mins': null,
    'last_active_at': null,
    'created_at': null,
    'updated_at': null,
    'role': user['role'],
  };

  Future<Result> _execute(
    String sql, {
    List<Object?> parameters = const [],
    Session? session,
  }) {
    if (session != null) {
      return session.execute(sql, parameters: parameters);
    }
    return _pool.execute(sql, parameters: parameters);
  }

  Future<bool> _isBlocked(int userId, int otherId) =>
      isBlockedPair(_pool, userId, otherId);

  Future<bool> _isMatched(int userId, int otherId) async {
    final rows = await _pool.execute(
      'SELECT EXISTS (SELECT 1 FROM match_requests WHERE status = \'accepted\' '
      'AND ((from_user_id = \$1 AND to_user_id = \$2) OR '
      '(from_user_id = \$2 AND to_user_id = \$1)))',
      parameters: [userId, otherId],
    );
    return rows.first[0] as bool;
  }

  static int? _distanceMeters(
    String? fromBarangay,
    String? fromCity,
    String? toBarangay,
    String? toCity,
  ) {
    final from = _barangayCoordinates(fromBarangay, fromCity);
    final to = _barangayCoordinates(toBarangay, toCity);
    if (from == null || to == null) return null;
    const radius = 6371000.0;
    final latitude1 = from.$1 * pi / 180;
    final latitude2 = to.$1 * pi / 180;
    final latitudeDelta = (to.$1 - from.$1) * pi / 180;
    final longitudeDelta = (to.$2 - from.$2) * pi / 180;
    final a =
        pow(sin(latitudeDelta / 2), 2) +
        cos(latitude1) * cos(latitude2) * pow(sin(longitudeDelta / 2), 2);
    final meters = 2 * radius * asin(sqrt(a));
    return (meters / 100).round() * 100;
  }

  static (double, double)? _barangayCoordinates(
    String? barangay,
    String? city,
  ) {
    if (barangay == null || barangay.trim().isEmpty) return null;
    if (city != null && !city.toLowerCase().contains('cabadbaran')) return null;
    final normalized = barangay.trim().toLowerCase();
    final known = _barangayCentroids[normalized];
    if (known != null) return known;
    final digits = RegExp(r'\d+').firstMatch(normalized)?.group(0);
    if (digits == null) return null;
    const center = (9.1236, 125.5345);
    final number = int.parse(digits);
    final angle = (number % 12) * (2 * pi / 12);
    const distance = 0.012;
    return (
      center.$1 + distance * cos(angle),
      center.$2 + distance * sin(angle),
    );
  }

  static String? _optionalText(
    Object? value,
    int maxLength,
    String field,
    Map<String, String> errors,
    String label,
  ) {
    if (value != null && value is! String) {
      errors[field] = 'Enter valid text.';
      return null;
    }
    final text = _normalizeWhitespace(_string(value));
    if (text.isEmpty) return null;
    if (text.length > maxLength) {
      errors[field] = 'Keep the $label under $maxLength characters.';
      return null;
    }
    return text;
  }

  static String? _parsePhone(Object? value, Map<String, String> errors) {
    if (value != null && value is! String) {
      errors['phone'] = 'Enter a valid phone number.';
      return null;
    }
    final phone = _string(value).trim().replaceAll(RegExp(r'\s+'), ' ');
    if (phone.isEmpty) return null;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 ||
        digits.length > 15 ||
        !RegExp(r'^\+?[0-9 ()\-]+$').hasMatch(phone)) {
      errors['phone'] = 'Enter a valid phone number.';
      return null;
    }
    return phone;
  }

  static bool _validNamePart(String name) =>
      name.isNotEmpty &&
      name.length <= 50 &&
      RegExp(r"^[\p{L}\p{M} .'-]+$", unicode: true).hasMatch(name);

  static String _normalizeWhitespace(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static List<Object?> _jsonList(Object? value) {
    if (value == null) return [];
    if (value is List<Object?>) return List<Object?>.from(value);
    if (value is String) {
      final decoded = jsonDecode(value);
      if (decoded is List<Object?>) return decoded;
    }
    throw StateError('Expected a JSON array from a profile column.');
  }

  static String _string(Object? value) => value is String ? value : '';

  static String? _dateText(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value.toIso8601String().substring(0, 10);
    return value.toString().substring(0, 10);
  }

  static String? _dateTimeText(Object? value) {
    if (value == null) return null;
    final date = value is DateTime
        ? value.toUtc()
        : DateTime.parse('$value').toUtc();
    return '${date.toIso8601String().replaceFirst(RegExp(r'\+00:00$'), '')}Z';
  }

  static ProfileResponse _notFound() => const ProfileResponse(404, {
    'error': {'code': 'NOT_FOUND', 'message': 'Profile not found.'},
  });

  static ProfileResponse _validation(
    Map<String, String> fields, {
    String message = 'Please check the highlighted fields.',
  }) => ProfileResponse(400, {
    'error': {'code': 'VALIDATION_ERROR', 'message': message, 'fields': fields},
  });
}

class _ProfileSnapshot {
  const _ProfileSnapshot({
    required this.user,
    required this.profile,
    required this.subjects,
    required this.availability,
    required this.securityQuestionsSet,
  });

  final Map<String, Object?> user;
  final Map<String, Object?> profile;
  final List<Map<String, Object?>> subjects;
  final List<Map<String, Object?>> availability;
  final bool securityQuestionsSet;
}
