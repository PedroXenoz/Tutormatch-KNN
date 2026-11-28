import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

import 'password_hasher.dart';
import 'otp_mailer.dart';
import 'auth_principal.dart';
import 'jwt_tokens.dart';

typedef UtcClock = DateTime Function();
typedef OtpGenerator = String Function();
typedef SignupStageCallback = Future<void> Function(String stage);
typedef ResetTokenGenerator = String Function();

class AuthResponse {
  const AuthResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class AuthService {
  AuthService({
    required Pool<Object?> pool,
    required String otpPepper,
    required String jwtSecret,
    required OtpMailer mailer,
    UtcClock? clock,
    OtpGenerator? otpGenerator,
    ResetTokenGenerator? resetTokenGenerator,
    SignupStageCallback? signupStageCallback,
  }) : _pool = pool,
       _otpPepper = otpPepper,
       _jwtSecret = jwtSecret,
       _mailer = mailer,
       _clock = clock ?? (() => DateTime.now().toUtc()),
       _otpGenerator = otpGenerator ?? _generateOtp,
       _resetTokenGenerator = resetTokenGenerator ?? _generateResetToken,
       _signupStageCallback = signupStageCallback {
    if (otpPepper.trim().isEmpty) {
      throw ArgumentError.value(otpPepper, 'otpPepper', 'Must not be empty.');
    }
  }

  static const _otpExpiry = Duration(minutes: 5);
  static const _otpResendWait = Duration(seconds: 60);
  static const _otpIpWindow = Duration(minutes: 10);
  static const _registrationWindow = Duration(hours: 1);
  static const _otpIpLimit = 5;
  static const _registrationIpLimit = 5;
  static const _otpMaxAttempts = 5;
  static const _loginIpLimit = 10;
  static const _loginWindow = Duration(minutes: 1);
  static const _forgotIpLimit = 5;
  static const _forgotWindow = Duration(minutes: 15);
  static const _answerLimit = 5;
  static const _answerWindow = Duration(minutes: 10);
  static const _resetTokenLifetime = Duration(minutes: 30);
  static const _lockoutTiers = <(int, Duration)>[
    (3, Duration(seconds: 15)),
    (6, Duration(seconds: 30)),
    (9, Duration(seconds: 60)),
    (12, Duration(minutes: 15)),
  ];
  static const _sessionPingSeconds = 10;
  static const _questionText = <String, String>{
    'childhood_street': 'What was the name of the street you grew up on?',
    'first_pet': 'What was the name of your first pet?',
    'mother_maiden': "What is your mother's maiden name?",
    'first_school': 'What elementary school did you attend?',
    'childhood_nickname': 'What was your childhood nickname?',
    'favorite_teacher': 'What was the name of your favorite teacher?',
    'first_job': 'What was the name of your first employer?',
    'birth_city': 'In what city or town were you born?',
    'favorite_food': 'What is your favorite home-cooked food?',
    'childhood_friend':
        'What was the first name of your best childhood friend?',
  };
  static const _days = <String, int>{
    'mon': 1,
    'tue': 2,
    'wed': 3,
    'thu': 4,
    'fri': 5,
    'sat': 6,
    'sun': 7,
  };
  static const _genders = {'male', 'female', 'other', 'prefer_not_to_say'};
  static const _questionKeys = {
    'childhood_street',
    'first_pet',
    'mother_maiden',
    'first_school',
    'childhood_nickname',
    'favorite_teacher',
    'first_job',
    'birth_city',
    'favorite_food',
    'childhood_friend',
  };

  final Pool<Object?> _pool;
  final String _otpPepper;
  final String _jwtSecret;
  final OtpMailer _mailer;
  final UtcClock _clock;
  final OtpGenerator _otpGenerator;
  final ResetTokenGenerator _resetTokenGenerator;
  final SignupStageCallback? _signupStageCallback;
  final PasswordHasher _passwordHasher = const PasswordHasher();
  late final JwtTokens _tokens = JwtTokens(secret: _jwtSecret, clock: _clock);

  Future<AuthResponse> register({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final email = _normalizeEmail(body['email']);
    if (await _isRateLimited(
      eventType: 'registration_attempt',
      ipAddress: ipAddress,
      window: _registrationWindow,
      limit: _registrationIpLimit,
    )) {
      await _logEvent(
        'rate_limited',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        details: 'registration',
      );
      return _error(
        429,
        'RATE_LIMITED',
        'Too many registration attempts. Try again later.',
      );
    }
    await _logEvent(
      'registration_attempt',
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: email,
    );

    final fields = <String, String>{};
    final role = _string(body['role']).trim();
    if (role != 'student' && role != 'tutor') {
      fields['role'] = 'Choose Student or Tutor.';
    }
    if (email == null) fields['email'] = 'Enter a valid email address.';

    final firstRaw = _string(body['firstName']).trim();
    final middleRaw = _string(body['middleName']).trim();
    final lastRaw = _string(body['lastName']).trim();
    final firstName = _cleanNamePart(firstRaw);
    final middleName = middleRaw.isEmpty ? null : _cleanNamePart(middleRaw);
    final lastName = _cleanNamePart(lastRaw);
    if (firstRaw.isEmpty) {
      fields['firstName'] = 'Enter your first name.';
    } else if (firstName == null) {
      fields['firstName'] =
          'Use letters only, up to 50 characters (no numbers).';
    }
    if (middleRaw.isNotEmpty && middleName == null) {
      fields['middleName'] =
          'Use letters only, up to 50 characters (no numbers).';
    }
    if (lastRaw.isEmpty) {
      fields['lastName'] = 'Enter your last name.';
    } else if (lastName == null) {
      fields['lastName'] =
          'Use letters only, up to 50 characters (no numbers).';
    }
    final name = [
      if (firstName != null) firstName,
      if (middleName != null) middleName,
      if (lastName != null) lastName,
    ].join(' ');
    if (name.length > 80) fields['lastName'] = 'Your full name is too long.';

    final password = _string(body['password']);
    final confirmation = _string(body['confirmPassword'] ?? body['confirm']);
    final passwordError = _passwordError(password);
    if (passwordError != null) {
      fields['password'] = passwordError;
    } else if (confirmation != password) {
      fields['confirmPassword'] = "Passwords don't match.";
    }
    if (body['terms'] != true) {
      fields['terms'] = 'Please accept the terms to continue.';
    }

    final birthdateRaw = _string(body['birthdate']).trim();
    DateTime? birthdate;
    if (birthdateRaw.isEmpty) {
      fields['birthdate'] = 'Enter your birthdate.';
    } else {
      birthdate = DateTime.tryParse(birthdateRaw);
      if (birthdate == null ||
          !_validIsoDate(birthdateRaw) ||
          birthdate.isAfter(_clock())) {
        fields['birthdate'] = birthdate == null || !_validIsoDate(birthdateRaw)
            ? 'Use a valid date.'
            : 'Birthdate cannot be in the future.';
        birthdate = null;
      }
    }

    final bio = _cleanText(body['bio'], 600, 'bio', fields, multiline: true);
    if (bio == null && !fields.containsKey('bio')) {
      fields['bio'] = 'Write a short bio (at least 10 characters).';
    } else if (bio != null && bio.length < 10) {
      fields['bio'] = 'Write a short bio (at least 10 characters).';
    }
    final headline = _cleanText(body['headline'], 120, 'headline', fields);
    final barangay = _cleanText(body['barangay'], 80, 'barangay', fields);
    if (barangay == null && !fields.containsKey('barangay')) {
      fields['barangay'] = 'Enter your barangay.';
    }
    final city = _cleanText(body['city'], 80, 'city', fields);
    if (city == null && !fields.containsKey('city')) {
      fields['city'] = 'Enter your city or municipality.';
    }

    final availability = _parseAvailability(body['availability'], fields);
    if (availability.isEmpty && !fields.containsKey('availability')) {
      fields['availability'] = 'Add at least one availability slot.';
    }

    final gender = _string(body['gender']).trim().isEmpty
        ? null
        : _string(body['gender']).trim();
    if (gender != null && !_genders.contains(gender)) {
      fields['gender'] = 'Choose a valid gender option.';
    }
    final phone = _parsePhone(body['phone'], fields);
    final addressLine = _cleanText(
      body['addressLine'],
      160,
      'addressLine',
      fields,
    );
    final province = _cleanText(body['province'], 80, 'province', fields);
    final postalRaw = _string(
      body['postalCode'],
    ).replaceAll(RegExp(r'\s+'), '');
    String? postalCode;
    if (postalRaw.isNotEmpty) {
      if (!RegExp(r'^\d{4,10}$').hasMatch(postalRaw)) {
        fields['postalCode'] = 'Use a 4-10 digit ZIP code.';
      } else {
        postalCode = postalRaw;
      }
    }
    final school = _cleanText(body['school'], 120, 'school', fields);
    final gradeLevel = _cleanText(body['gradeLevel'], 40, 'gradeLevel', fields);
    final course = _cleanText(body['course'], 120, 'course', fields);
    final education = _cleanText(body['education'], 80, 'education', fields);
    final experienceYears = _parseExperienceYears(
      body['experienceYears'],
      fields,
    );
    final showPhone = body['showPhone'] == true;
    final showAddress = body['showAddress'] == true;
    final questions = _parseQuestions(body['securityQuestions'], fields);

    if (fields.isNotEmpty) {
      return AuthResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });
    }

    final normalizedEmail = email!;
    final existing = await _pool.execute(
      'SELECT id FROM users WHERE email = \$1',
      parameters: [normalizedEmail],
    );
    if (existing.isNotEmpty) {
      await _logEvent(
        'registration_duplicate',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: normalizedEmail,
      );
      return _error(
        409,
        'CONFLICT',
        'An account with this email already exists.',
      );
    }

    final passwordHash = _passwordHasher.hash(password);
    final questionHashes = questions
        .map(
          (question) => (
            key: question.key,
            answerHash: _passwordHasher.hash(question.normalizedAnswer),
          ),
        )
        .toList();
    final completeness =
        (bio!.length >= 10 ? 10 : 0) +
        (availability.isNotEmpty ? 20 : 0) +
        (barangay!.isNotEmpty ? 10 : 0);

    int userId;
    try {
      userId = await _pool.runTx((session) async {
        final userRows = await session.execute(
          'INSERT INTO users '
          '(role, name, first_name, middle_name, last_name, email, password_hash) '
          'VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7) RETURNING id',
          parameters: [
            role,
            name,
            firstName,
            middleName,
            lastName,
            normalizedEmail,
            passwordHash,
          ],
        );
        final id = userRows.first[0] as int;
        await session.execute(
          'INSERT INTO profiles '
          '(user_id, bio, birthdate, gender, phone, address_line, area_barangay, '
          'area_city, province, postal_code, school, grade_level, course, education, '
          'experience_years, show_phone, show_address, headline, completeness, onboarding_step) '
          'VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7, \$8, \$9, \$10, \$11, \$12, '
          '\$13, \$14, \$15, \$16, \$17, \$18, \$19, 1)',
          parameters: [
            id,
            bio,
            birthdateRaw,
            gender,
            phone,
            addressLine,
            barangay,
            city,
            province,
            postalCode,
            school,
            gradeLevel,
            course,
            education,
            experienceYears,
            showPhone,
            showAddress,
            headline,
            completeness,
          ],
        );
        final profileRows = await session.execute(
          'SELECT id FROM profiles WHERE user_id = \$1',
          parameters: [id],
        );
        final profileId = profileRows.first[0] as int;
        for (final slot in availability) {
          await session.execute(
            'INSERT INTO availability_slots '
            '(profile_id, day_of_week, start_time, end_time, timezone) '
            'VALUES (\$1, \$2, \$3, \$4, \$5)',
            parameters: [
              profileId,
              slot.dayIndex,
              slot.start,
              slot.end,
              'Asia/Manila',
            ],
          );
        }
        for (var index = 0; index < questionHashes.length; index++) {
          final question = questionHashes[index];
          await session.execute(
            'INSERT INTO user_security_questions '
            '(user_id, slot, question_key, answer_hash) VALUES (\$1, \$2, \$3, \$4)',
            parameters: [id, index + 1, question.key, question.answerHash],
          );
        }
        await _signupStageCallback?.call('before_commit');
        return id;
      });
    } on ServerException catch (error) {
      if (error.code == '23505') {
        await _logEvent(
          'registration_duplicate',
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: normalizedEmail,
        );
        return _error(
          409,
          'CONFLICT',
          'An account with this email already exists.',
        );
      }
      rethrow;
    }

    await _logEvent(
      'registration',
      userId: userId,
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: normalizedEmail,
      details: '$role, full sign-up',
    );
    final emailSent = await _issueOtp(
      userId: userId,
      email: normalizedEmail,
      name: name,
      ipAddress: ipAddress,
      userAgent: userAgent,
    );
    return AuthResponse(201, {
      'user': {
        'id': userId,
        'role': role,
        'name': name,
        'firstName': firstName,
        'middleName': middleName,
        'lastName': lastName,
        'email': normalizedEmail,
        'emailVerified': false,
      },
      'verificationRequired': true,
      'emailSent': emailSent,
      'message': emailSent
          ? 'Account created. Check your email for the 6-digit verification code.'
          : 'Account created, but the verification email could not be sent. Use Resend code.',
    });
  }

  Future<AuthResponse> verifyEmail({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final email = _normalizeEmail(body['email']);
    final otp = _string(body['otp']).trim();
    final fields = <String, String>{};
    if (email == null) fields['email'] = 'Enter a valid email address.';
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      fields['otp'] = 'Enter the 6-digit code.';
    }
    if (fields.isNotEmpty) {
      return AuthResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });
    }

    return _pool.runTx((session) async {
      final users = await session.execute(
        'SELECT id, role, name, email_verified_at, status, session_version '
        'FROM users '
        'WHERE email = \$1 FOR UPDATE',
        parameters: [email],
      );
      if (users.isEmpty || users.first[4] != 'active') {
        await _logEvent(
          'otp_verify_failed',
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'unknown or inactive account',
          executor: session,
        );
        return _error(400, 'INVALID_OTP', 'That code is invalid or expired.');
      }
      final userId = users.first[0] as int;
      final role = users.first[1] as String;
      final name = users.first[2] as String;
      final sessionVersion = users.first[5] as int;
      if (users.first[3] != null) {
        return _error(
          409,
          'ALREADY_VERIFIED',
          'Email already verified. Please log in.',
        );
      }

      final codes = await session.execute(
        'SELECT id, otp_hash, expires_at, attempts FROM email_otps '
        'WHERE user_id = \$1 AND used_at IS NULL '
        'ORDER BY id DESC LIMIT 1 FOR UPDATE',
        parameters: [userId],
      );
      if (codes.isEmpty) {
        await _logEvent(
          'otp_verify_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'no active code',
          executor: session,
        );
        return _error(
          400,
          'OTP_EXPIRED',
          'That code has expired. Request a new one.',
        );
      }

      final codeId = codes.first[0] as int;
      final expiresAt = (codes.first[2] as DateTime).toUtc();
      final attempts = codes.first[3] as int;
      if (expiresAt.isBefore(_clock())) {
        await session.execute(
          'UPDATE email_otps SET used_at = \$1 WHERE id = \$2',
          parameters: [_clock(), codeId],
        );
        await _logEvent(
          'otp_verify_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'expired code',
          executor: session,
        );
        return _error(
          400,
          'OTP_EXPIRED',
          'That code has expired. Request a new one.',
        );
      }
      if (attempts >= _otpMaxAttempts) {
        await session.execute(
          'UPDATE email_otps SET used_at = \$1 WHERE id = \$2',
          parameters: [_clock(), codeId],
        );
        await _logEvent(
          'otp_verify_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'too many code attempts',
          executor: session,
        );
        return _error(
          400,
          'OTP_LOCKED',
          'Too many wrong codes. Request a new one.',
        );
      }
      final expectedHash = codes.first[1] as String;
      if (!_constantTimeEquals(expectedHash, _hashOtp(otp))) {
        final nextAttempts = attempts + 1;
        await session.execute(
          'UPDATE email_otps SET attempts = \$1, used_at = \$2 WHERE id = \$3',
          parameters: [
            nextAttempts,
            nextAttempts >= _otpMaxAttempts ? _clock() : null,
            codeId,
          ],
        );
        await _logEvent(
          'otp_verify_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'wrong code, attempt $nextAttempts',
          executor: session,
        );
        return _error(400, 'INVALID_OTP', 'That code is invalid or expired.');
      }

      await session.execute(
        'UPDATE email_otps SET used_at = \$1 WHERE id = \$2',
        parameters: [_clock(), codeId],
      );
      await session.execute(
        'UPDATE users SET email_verified_at = \$1, failed_attempts = 0, '
        'locked_until = NULL WHERE id = \$2',
        parameters: [_clock(), userId],
      );
      final tokens = await _insertTokenPair(
        session,
        userId: userId,
        sessionVersion: sessionVersion,
      );
      await _logEvent(
        'email_verified',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        executor: session,
      );
      return AuthResponse(200, {
        'user': {'id': userId, 'role': role, 'name': name},
        'onboardingRequired': await _onboardingRequired(session, userId, role),
        ...tokens.toJson(),
      });
    });
  }

  Future<AuthResponse> login({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final email = _normalizeEmail(body['email']);
    final password = _string(body['password']);
    if (await _isRateLimited(
      eventType: 'login_failed',
      ipAddress: ipAddress,
      window: _loginWindow,
      limit: _loginIpLimit,
    )) {
      await _logEvent(
        'rate_limited',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        details: 'login',
      );
      return _error(
        429,
        'RATE_LIMITED',
        'Too many login attempts. Try again in a minute.',
      );
    }

    final fields = <String, String>{};
    if (email == null) fields['email'] = 'Enter a valid email address.';
    if (password.isEmpty) fields['password'] = 'Enter your password.';
    if (fields.isNotEmpty) {
      return AuthResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });
    }
    return _completeLogin(
      email: email!,
      password: password,
      ipAddress: ipAddress,
      userAgent: userAgent,
    );
  }

  Future<AuthPrincipal?> authenticateAccessToken(String token) async {
    final claims = _tokens.verify(token, expectedType: 'access');
    final userId = claims?.userId;
    final sessionVersion = claims?.sessionVersion;
    if (claims == null || userId == null || sessionVersion == null) {
      return null;
    }
    final users = await _pool.execute(
      'SELECT id, role, name, email, session_version, status, email_verified_at '
      'FROM users WHERE id = \$1',
      parameters: [userId],
    );
    if (users.isEmpty) return null;
    final row = users.first;
    if (row[4] != sessionVersion || row[5] != 'active' || row[6] == null) {
      return null;
    }
    return AuthPrincipal(
      userId: row[0] as int,
      role: row[1] as String,
      name: row[2] as String,
      email: row[3] as String,
      sessionVersion: row[4] as int,
      refreshJti: claims.refreshJti,
    );
  }

  Future<AuthResponse> refresh({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final refreshToken = _string(body['refreshToken']).trim();
    final claims = _tokens.verify(refreshToken, expectedType: 'refresh');
    if (claims == null ||
        claims.userId == null ||
        claims.sessionVersion == null ||
        claims.jti == null ||
        claims.familyId == null) {
      await _logEvent(
        'refresh_failed',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: 'invalid refresh token',
      );
      return _error(401, 'INVALID_REFRESH_TOKEN', 'Please log in again.');
    }

    return _pool.runTx((session) async {
      final rows = await session.execute(
        'SELECT id, user_id, jti::text, family_id::text, expires_at, '
        'rotated_at, revoked_at FROM refresh_tokens '
        'WHERE token_digest = \$1 FOR UPDATE',
        parameters: [_tokens.digest(refreshToken)],
      );
      if (rows.isEmpty) {
        await _logEvent(
          'refresh_failed',
          userId: claims.userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          details: 'unknown refresh token',
          executor: session,
        );
        return _error(401, 'INVALID_REFRESH_TOKEN', 'Please log in again.');
      }

      final tokenRow = rows.first;
      final userId = tokenRow[1] as int;
      final familyId = tokenRow[3] as String;
      final rotatedAt = tokenRow[5] as DateTime?;
      final revokedAt = tokenRow[6] as DateTime?;
      if (userId != claims.userId ||
          tokenRow[2] != claims.jti ||
          familyId != claims.familyId) {
        return _error(401, 'INVALID_REFRESH_TOKEN', 'Please log in again.');
      }
      if (rotatedAt != null || revokedAt != null) {
        await _revokeFamily(session, familyId);
        await _logEvent(
          'refresh_reuse_detected',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          details: 'refresh token reuse; family revoked',
          executor: session,
        );
        return _error(401, 'REFRESH_TOKEN_REUSED', 'Please log in again.');
      }
      final expiresAt = (tokenRow[4] as DateTime).toUtc();
      if (!expiresAt.isAfter(_clock())) {
        await session.execute(
          'UPDATE refresh_tokens SET revoked_at = \$1 WHERE id = \$2',
          parameters: [_clock(), tokenRow[0]],
        );
        return _error(401, 'INVALID_REFRESH_TOKEN', 'Please log in again.');
      }

      final users = await session.execute(
        'SELECT role, name, email, session_version, status, email_verified_at '
        'FROM users WHERE id = \$1 FOR UPDATE',
        parameters: [userId],
      );
      if (users.isEmpty ||
          users.first[3] != claims.sessionVersion ||
          users.first[4] != 'active' ||
          users.first[5] == null) {
        await _revokeFamily(session, familyId);
        return _error(401, 'INVALID_REFRESH_TOKEN', 'Please log in again.');
      }

      final pair = _tokens.createPair(
        userId: userId,
        sessionVersion: claims.sessionVersion!,
        familyId: familyId,
      );
      await session.execute(
        'UPDATE refresh_tokens SET rotated_at = \$1, replacement_digest = \$2 '
        'WHERE id = \$3',
        parameters: [_clock(), pair.refreshDigest, tokenRow[0]],
      );
      await _insertRefreshRow(session, userId: userId, pair: pair);
      await _logEvent(
        'token_refreshed',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: users.first[2] as String,
        executor: session,
      );
      return AuthResponse(200, {
        'user': {
          'id': userId,
          'role': users.first[0] as String,
          'name': users.first[1] as String,
          'email': users.first[2] as String,
        },
        ...pair.toJson(),
      });
    });
  }

  Future<void> logout({
    required AuthPrincipal principal,
    required String ipAddress,
    String? userAgent,
  }) async {
    if (principal.refreshJti != null) {
      await _pool.execute(
        'UPDATE refresh_tokens SET revoked_at = \$1 '
        'WHERE user_id = \$2 AND jti = \$3::uuid AND revoked_at IS NULL',
        parameters: [_clock(), principal.userId, principal.refreshJti],
      );
    }
    await _logEvent(
      'logout',
      userId: principal.userId,
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: principal.email,
      details: 'refresh token revoked',
    );
  }

  Future<AuthResponse> currentUser(AuthPrincipal principal) async {
    final users = await _pool.execute(
      'SELECT first_name, middle_name, last_name FROM users WHERE id = \$1',
      parameters: [principal.userId],
    );
    if (users.isEmpty) {
      return _error(401, 'UNAUTHORIZED', 'Please log in again.');
    }
    final profileRows = await _pool.execute(
      'SELECT id, completeness, status, onboarding_completed_at, '
      '(length(trim(COALESCE(bio, \'\'))) >= 10 '
      'AND EXISTS (SELECT 1 FROM profile_subjects ps WHERE ps.profile_id = profiles.id) '
      'AND EXISTS (SELECT 1 FROM availability_slots av WHERE av.profile_id = profiles.id) '
      'AND CASE WHEN \$2 = \'tutor\' THEN rate_centavos IS NOT NULL '
      'ELSE budget_min_centavos IS NOT NULL AND budget_max_centavos IS NOT NULL END '
      'AND format IS NOT NULL AND length(trim(COALESCE(area_barangay, \'\'))) > 0) '
      'AS required_complete FROM profiles WHERE user_id = \$1',
      parameters: [principal.userId, principal.role],
    );
    Map<String, Object?>? profile;
    var onboardingRequired = true;
    if (profileRows.isNotEmpty) {
      final row = profileRows.first;
      final complete = row[4] as bool;
      onboardingRequired = !complete || row[3] == null;
      profile = {'id': row[0], 'completeness': row[1], 'status': row[2]};
    }
    final nameParts = users.first;
    return AuthResponse(200, {
      'user': {
        'id': principal.userId,
        'role': principal.role,
        'name': principal.name,
        'firstName': nameParts[0],
        'middleName': nameParts[1],
        'lastName': nameParts[2],
        'email': principal.email,
      },
      'profile': profile,
      'onboardingRequired': onboardingRequired,
    });
  }

  AuthResponse sessionPing() =>
      const AuthResponse(200, {'ok': true, 'idleSeconds': _sessionPingSeconds});

  AuthResponse securityQuestionBank() => AuthResponse(200, {
    'questions': [
      for (final entry in _questionText.entries)
        {'key': entry.key, 'text': entry.value},
    ],
  });

  Future<AuthResponse> mySecurityQuestions(int userId) async {
    final rows = await _pool.execute(
      'SELECT question_key FROM user_security_questions '
      'WHERE user_id = \$1 ORDER BY slot',
      parameters: [userId],
    );
    return AuthResponse(200, {
      'questions': [
        for (final row in rows)
          {'key': row[0] as String, 'text': _questionText[row[0] as String]},
      ],
    });
  }

  Future<AuthResponse> updateSecurityQuestions({
    required int userId,
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final rows = body['questions'];
    final fields = <String, String>{};
    final existingRows = await _pool.execute(
      'SELECT question_key, answer_hash FROM user_security_questions '
      'WHERE user_id = \$1',
      parameters: [userId],
    );
    final existing = {
      for (final row in existingRows) row[0] as String: row[1] as String,
    };
    if (rows is! List || rows.length != 3) {
      fields['securityQuestions'] = 'Choose 3 different questions.';
    }
    final parsed = <(String, String)>[];
    final seen = <String>{};
    if (rows is List) {
      for (final value in rows) {
        if (value is! Map) {
          fields['securityQuestions'] = 'Choose questions from the list.';
          continue;
        }
        final key = _string(value['key']).trim();
        if (!_questionText.containsKey(key)) {
          fields['securityQuestions'] = 'Choose questions from the list.';
          continue;
        }
        if (!seen.add(key)) {
          fields['securityQuestions'] = 'Choose 3 different questions.';
          continue;
        }
        final answer = _normalizeAnswer(value['answer']);
        if (answer.isEmpty) {
          final oldHash = existing[key];
          if (oldHash == null) {
            fields['securityQuestions'] =
                'Enter an answer for each new recovery question.';
          } else {
            parsed.add((key, oldHash));
          }
        } else if (answer.length < 2 || answer.length > 100) {
          fields['securityQuestions'] = answer.length < 2
              ? 'Enter an answer with at least 2 characters.'
              : 'Keep each answer under 100 characters.';
        } else {
          parsed.add((key, _passwordHasher.hash(answer)));
        }
      }
    }
    if (fields.isNotEmpty || parsed.length != 3) {
      return AuthResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });
    }

    await _pool.runTx((session) async {
      await session.execute(
        'DELETE FROM user_security_questions WHERE user_id = \$1',
        parameters: [userId],
      );
      for (var index = 0; index < parsed.length; index++) {
        final question = parsed[index];
        await session.execute(
          'INSERT INTO user_security_questions '
          '(user_id, slot, question_key, answer_hash) VALUES (\$1, \$2, \$3, \$4)',
          parameters: [userId, index + 1, question.$1, question.$2],
        );
      }
    });
    await _logEvent(
      'security_questions_updated',
      userId: userId,
      ipAddress: ipAddress,
      userAgent: userAgent,
    );
    return const AuthResponse(200, {'ok': true});
  }

  Future<AuthResponse> forgotPassword({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final email = _normalizeEmail(body['email']);
    if (await _isRateLimited(
      eventType: 'password_reset_attempt',
      ipAddress: ipAddress,
      window: _forgotWindow,
      limit: _forgotIpLimit,
    )) {
      await _logEvent(
        'rate_limited',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        details: 'forgot password',
      );
      return _error(
        429,
        'RATE_LIMITED',
        'Please wait before requesting another reset link.',
      );
    }
    await _logEvent(
      'password_reset_attempt',
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: email,
    );
    const generic = AuthResponse(202, {
      'message':
          'If an account exists for that email, a reset link has been sent.',
    });
    if (email == null) return generic;
    final users = await _pool.execute(
      'SELECT id, name, status FROM users WHERE email = \$1',
      parameters: [email],
    );
    if (users.isEmpty || users.first[2] != 'active') {
      await _logEvent(
        'password_reset_ignored',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        userId: users.isEmpty ? null : users.first[0] as int,
      );
      return generic;
    }
    final userId = users.first[0] as int;
    final token = _resetTokenGenerator();
    if (token.length < 32) {
      throw StateError('Reset token generator returned insufficient entropy.');
    }
    final tokenHash = sha256.convert(utf8.encode(token)).toString();
    await _pool.runTx((session) async {
      await session.execute(
        'UPDATE password_resets SET used_at = \$1 '
        'WHERE user_id = \$2 AND used_at IS NULL',
        parameters: [_clock(), userId],
      );
      await session.execute(
        'INSERT INTO password_resets (user_id, token_hash, expires_at, ip_address) '
        'VALUES (\$1, \$2, \$3, \$4)',
        parameters: [
          userId,
          tokenHash,
          _clock().add(_resetTokenLifetime),
          ipAddress,
        ],
      );
    });
    final sent = await _mailer.sendPasswordReset(
      email: email,
      name: users.first[1] as String,
      token: token,
      expiresInMinutes: 30,
    );
    await _logEvent(
      sent ? 'password_reset_sent' : 'password_reset_delivery_failed',
      userId: userId,
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: email,
    );
    return generic;
  }

  Future<AuthResponse> resetContext(String token) async {
    if (token.trim().isEmpty) {
      return const AuthResponse(200, {'required': false, 'questions': []});
    }
    final tokenHash = sha256.convert(utf8.encode(token.trim())).toString();
    final rows = await _pool.execute(
      'SELECT pr.user_id, pr.expires_at FROM password_resets pr '
      'JOIN users u ON u.id = pr.user_id '
      'WHERE pr.token_hash = \$1 AND pr.used_at IS NULL AND u.status = \'active\' '
      'ORDER BY pr.id DESC LIMIT 1',
      parameters: [tokenHash],
    );
    if (rows.isEmpty ||
        !(rows.first[1] as DateTime).toUtc().isAfter(_clock())) {
      return const AuthResponse(200, {'required': false, 'questions': []});
    }
    final questions = await mySecurityQuestions(rows.first[0] as int);
    final data = questions.body['questions']! as List<Object?>;
    return AuthResponse(200, {'required': data.length == 3, 'questions': data});
  }

  Future<AuthResponse> resetPassword({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final token = _string(body['token']).trim();
    final password = _string(body['password']);
    final fields = <String, String>{};
    if (token.isEmpty) fields['token'] = 'This reset link is invalid.';
    final passwordError = _passwordError(password);
    if (passwordError != null) fields['password'] = passwordError;
    if (fields.isNotEmpty) {
      return AuthResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });
    }

    final digest = sha256.convert(utf8.encode(token)).toString();
    return _pool.runTx((session) async {
      final resets = await session.execute(
        'SELECT pr.id, pr.user_id, pr.expires_at, u.email, u.status, u.name '
        'FROM password_resets pr JOIN users u ON u.id = pr.user_id '
        'WHERE pr.token_hash = \$1 AND pr.used_at IS NULL '
        'ORDER BY pr.id DESC LIMIT 1 FOR UPDATE OF pr',
        parameters: [digest],
      );
      if (resets.isEmpty) {
        await _logEvent(
          'password_reset_failed',
          ipAddress: ipAddress,
          userAgent: userAgent,
          details: 'unknown or used token',
          executor: session,
        );
        return _error(
          400,
          'INVALID_RESET_TOKEN',
          'This reset link is invalid or expired.',
        );
      }
      final reset = resets.first;
      final resetId = reset[0] as int;
      final userId = reset[1] as int;
      final email = reset[3] as String;
      final expiresAt = (reset[2] as DateTime).toUtc();
      if (!expiresAt.isAfter(_clock()) || reset[4] != 'active') {
        if (!expiresAt.isAfter(_clock())) {
          await session.execute(
            'UPDATE password_resets SET used_at = \$1 WHERE id = \$2',
            parameters: [_clock(), resetId],
          );
        }
        await _logEvent(
          'password_reset_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: expiresAt.isAfter(_clock())
              ? 'inactive account'
              : 'expired token',
          executor: session,
        );
        return _error(
          400,
          'INVALID_RESET_TOKEN',
          'This reset link is invalid or expired.',
        );
      }

      final questionRows = await session.execute(
        'SELECT question_key, answer_hash FROM user_security_questions '
        'WHERE user_id = \$1 ORDER BY slot',
        parameters: [userId],
      );
      if (questionRows.length == 3) {
        final answers = _parseResetAnswers(body['answers']);
        final expectedKeys = questionRows
            .map((row) => row[0] as String)
            .toSet();
        if (answers == null ||
            answers.keys.toSet().difference(expectedKeys).isNotEmpty ||
            expectedKeys.difference(answers.keys.toSet()).isNotEmpty) {
          return AuthResponse(400, {
            'error': {
              'code': 'VALIDATION_ERROR',
              'message': 'Answer all 3 recovery questions.',
              'fields': {'answers': 'Answer all 3 recovery questions.'},
            },
          });
        }
        final ipLimited = await _countEvents(
          eventType: 'security_answer_failed',
          window: _answerWindow,
          ipAddress: ipAddress,
          executor: session,
        );
        final accountLimited = await _countEvents(
          eventType: 'security_answer_failed',
          window: _answerWindow,
          userId: userId,
          executor: session,
        );
        if (ipLimited >= _answerLimit || accountLimited >= _answerLimit) {
          await _logEvent(
            'rate_limited',
            userId: userId,
            ipAddress: ipAddress,
            userAgent: userAgent,
            email: email,
            details: 'security answers',
            executor: session,
          );
          return _error(
            429,
            'RATE_LIMITED',
            'Too many incorrect answers. Try again later.',
          );
        }
        final valid = questionRows.every((row) {
          final questionKey = row[0] as String;
          final answerHash = row[1] as String;
          return _passwordHasher.verify(
            answerHash,
            _normalizeAnswer(answers[questionKey]),
          );
        });
        if (!valid) {
          await _logEvent(
            'security_answer_failed',
            userId: userId,
            ipAddress: ipAddress,
            userAgent: userAgent,
            email: email,
            details: 'password reset',
            executor: session,
          );
          return _error(
            401,
            'SECURITY_ANSWER_FAILED',
            'One or more answers are incorrect.',
          );
        }
        await _logEvent(
          'security_answer_passed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'password reset',
          executor: session,
        );
      }

      final passwordHash = _passwordHasher.hash(password);
      await session.execute(
        'UPDATE users SET password_hash = \$1, session_version = session_version + 1, '
        'password_changed_at = \$2, failed_attempts = 0, locked_until = NULL, '
        'email_verified_at = COALESCE(email_verified_at, \$2) '
        'WHERE id = \$3',
        parameters: [passwordHash, _clock(), userId],
      );
      await session.execute(
        'UPDATE password_resets SET used_at = \$1 WHERE id = \$2',
        parameters: [_clock(), resetId],
      );
      await session.execute(
        'UPDATE refresh_tokens SET revoked_at = \$1 '
        'WHERE user_id = \$2 AND revoked_at IS NULL',
        parameters: [_clock(), userId],
      );
      await _logEvent(
        'password_reset_completed',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        executor: session,
      );
      return AuthResponse(200, {
        'message': 'Password updated. Please log in with your new password.',
        'email': email,
      });
    });
  }

  Future<AuthResponse> _completeLogin({
    required String email,
    required String password,
    required String ipAddress,
    String? userAgent,
  }) async {
    return _pool.runTx((session) async {
      final users = await session.execute(
        'SELECT id, role, name, first_name, middle_name, last_name, email, '
        'password_hash, email_verified_at, failed_attempts, locked_until, '
        'session_version, status FROM users WHERE email = \$1 FOR UPDATE',
        parameters: [email],
      );
      if (users.isEmpty) {
        await _logEvent(
          'login_failed',
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'unknown email',
          executor: session,
        );
        return _error(401, 'UNAUTHORIZED', 'Incorrect email or password.');
      }

      final row = users.first;
      final userId = row[0] as int;
      final role = row[1] as String;
      final name = row[2] as String;
      if (row[12] != 'active') {
        await _logEvent(
          'login_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'suspended account',
          executor: session,
        );
        return _error(403, 'FORBIDDEN', 'This account is suspended.');
      }

      var attempts = row[9] as int;
      final lockedUntil = row[10] as DateTime?;
      if (lockedUntil != null && lockedUntil.toUtc().isAfter(_clock())) {
        await _logEvent(
          'login_locked',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'account locked',
          executor: session,
        );
        final remaining = lockedUntil.toUtc().difference(_clock());
        final seconds = max(1, (remaining.inMilliseconds / 1000).round());
        final wait = seconds <= 60
            ? '$seconds second${seconds == 1 ? '' : 's'}'
            : '${max(1, (seconds / 60).ceil())} minute'
                  '${(seconds / 60).ceil() == 1 ? '' : 's'}';
        return _error(
          423,
          'LOCKED',
          'Too many wrong passwords. Try again in $wait.',
        );
      }
      if (lockedUntil != null && attempts >= 12) {
        attempts = 0;
        await session.execute(
          'UPDATE users SET failed_attempts = 0, locked_until = NULL '
          'WHERE id = \$1',
          parameters: [userId],
        );
      }

      final passwordHash = row[7] as String;
      if (!_passwordHasher.verify(passwordHash, password)) {
        attempts++;
        final lockout = _lockoutForAttempt(attempts);
        final nextLock = lockout == null ? null : _clock().add(lockout);
        await session.execute(
          'UPDATE users SET failed_attempts = \$1, locked_until = \$2 '
          'WHERE id = \$3',
          parameters: [attempts, nextLock, userId],
        );
        await _logEvent(
          'login_failed',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          details: 'wrong password, attempt $attempts',
          executor: session,
        );
        if (lockout != null) {
          await _logEvent(
            'account_locked',
            userId: userId,
            ipAddress: ipAddress,
            userAgent: userAgent,
            email: email,
            details:
                'locked for ${lockout.inSeconds} seconds after attempt $attempts',
            executor: session,
          );
        }
        return _error(401, 'UNAUTHORIZED', 'Incorrect email or password.');
      }

      if (row[8] == null) {
        await _logEvent(
          'login_unverified',
          userId: userId,
          ipAddress: ipAddress,
          userAgent: userAgent,
          email: email,
          executor: session,
        );
        return _error(
          403,
          'EMAIL_NOT_VERIFIED',
          'Verify your email before logging in.',
        );
      }

      await session.execute(
        'UPDATE users SET failed_attempts = 0, locked_until = NULL, '
        'last_login_at = \$1, last_login_ip = \$2 WHERE id = \$3',
        parameters: [_clock(), ipAddress, userId],
      );
      final sessionVersion = row[11] as int;
      final tokens = await _insertTokenPair(
        session,
        userId: userId,
        sessionVersion: sessionVersion,
      );
      await _logEvent(
        'login_success',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        executor: session,
      );
      return AuthResponse(200, {
        'user': {'id': userId, 'role': role, 'name': name, 'email': email},
        'onboardingRequired': await _onboardingRequired(session, userId, role),
        ...tokens.toJson(),
      });
    });
  }

  Future<TokenPair> _insertTokenPair(
    Session session, {
    required int userId,
    required int sessionVersion,
    String? familyId,
  }) async {
    final pair = _tokens.createPair(
      userId: userId,
      sessionVersion: sessionVersion,
      familyId: familyId,
    );
    await _insertRefreshRow(session, userId: userId, pair: pair);
    return pair;
  }

  Future<void> _insertRefreshRow(
    Session session, {
    required int userId,
    required TokenPair pair,
  }) async {
    await session.execute(
      'INSERT INTO refresh_tokens '
      '(user_id, token_digest, jti, family_id, expires_at) '
      'VALUES (\$1, \$2, \$3::uuid, \$4::uuid, \$5)',
      parameters: [
        userId,
        pair.refreshDigest,
        pair.refreshJti,
        pair.familyId,
        _clock().add(const Duration(days: 30)),
      ],
    );
  }

  Future<void> _revokeFamily(Session session, String familyId) async {
    await session.execute(
      'UPDATE refresh_tokens SET revoked_at = COALESCE(revoked_at, \$1) '
      'WHERE family_id = \$2::uuid',
      parameters: [_clock(), familyId],
    );
  }

  Future<bool> _onboardingRequired(
    Session session,
    int userId,
    String role,
  ) async {
    final rows = await session.execute(
      'SELECT onboarding_completed_at, '
      '(length(trim(COALESCE(bio, \'\'))) >= 10 '
      'AND EXISTS (SELECT 1 FROM profile_subjects ps WHERE ps.profile_id = profiles.id) '
      'AND EXISTS (SELECT 1 FROM availability_slots av WHERE av.profile_id = profiles.id) '
      'AND CASE WHEN \$2 = \'tutor\' THEN rate_centavos IS NOT NULL '
      'ELSE budget_min_centavos IS NOT NULL AND budget_max_centavos IS NOT NULL END '
      'AND format IS NOT NULL AND length(trim(COALESCE(area_barangay, \'\'))) > 0) '
      'AS required_complete FROM profiles WHERE user_id = \$1',
      parameters: [userId, role],
    );
    if (rows.isEmpty) return true;
    return !(rows.first[1] as bool) || rows.first[0] == null;
  }

  static Duration? _lockoutForAttempt(int attempts) {
    for (final (threshold, duration) in _lockoutTiers) {
      if (attempts == threshold) return duration;
    }
    if (attempts > 12) return const Duration(minutes: 15);
    return null;
  }

  static Map<String, Object?>? _parseResetAnswers(Object? raw) {
    if (raw is! List || raw.length != 3) return null;
    final answers = <String, Object?>{};
    for (final item in raw) {
      if (item is! Map) return null;
      final key = _string(item['key']).trim();
      if (key.isEmpty || answers.containsKey(key)) return null;
      answers[key] = item['answer'];
    }
    return answers;
  }

  static String _normalizeAnswer(Object? value) =>
      _string(value).trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static String _generateResetToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<AuthResponse> resendOtp({
    required Map<String, Object?> body,
    required String ipAddress,
    String? userAgent,
  }) async {
    final email = _normalizeEmail(body['email']);
    if (await _isRateLimited(
      eventType: 'otp_resend_attempt',
      ipAddress: ipAddress,
      window: _otpIpWindow,
      limit: _otpIpLimit,
    )) {
      await _logEvent(
        'rate_limited',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        details: 'otp resend',
      );
      return _error(
        429,
        'RATE_LIMITED',
        'Please wait before requesting another code.',
      );
    }

    await _logEvent(
      'otp_resend_attempt',
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: email,
    );
    const generic = AuthResponse(202, {
      'message':
          'If that account needs verification, a new code has been sent.',
    });
    if (email == null) return generic;

    final users = await _pool.execute(
      'SELECT id, name, status, email_verified_at FROM users WHERE email = \$1',
      parameters: [email],
    );
    if (users.isEmpty || users.first[2] != 'active' || users.first[3] != null) {
      await _logEvent(
        'otp_resend_ignored',
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
        userId: users.isEmpty ? null : users.first[0] as int,
      );
      return generic;
    }
    final userId = users.first[0] as int;
    final count = await _countEvents(
      eventType: 'otp_sent',
      window: _otpResendWait,
      userId: userId,
    );
    if (count > 0) {
      await _logEvent(
        'otp_resend_throttled',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
      );
      return generic;
    }
    await _issueOtp(
      userId: userId,
      email: email,
      name: users.first[1] as String,
      ipAddress: ipAddress,
      userAgent: userAgent,
    );
    return generic;
  }

  Future<bool> _issueOtp({
    required int userId,
    required String email,
    required String name,
    required String ipAddress,
    String? userAgent,
  }) async {
    final otp = _otpGenerator();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      throw StateError('The configured OTP generator must return six digits.');
    }
    final now = _clock();
    await _pool.runTx((session) async {
      await session.execute(
        'UPDATE email_otps SET used_at = \$1 '
        'WHERE user_id = \$2 AND used_at IS NULL',
        parameters: [now, userId],
      );
      await session.execute(
        'INSERT INTO email_otps (user_id, otp_hash, expires_at, ip_address) '
        'VALUES (\$1, \$2, \$3, \$4)',
        parameters: [userId, _hashOtp(otp), now.add(_otpExpiry), ipAddress],
      );
    });
    final sent = await _mailer.sendOtp(
      email: email,
      name: name,
      otp: otp,
      expiresInMinutes: 5,
    );
    await _logEvent(
      'otp_sent',
      userId: userId,
      ipAddress: ipAddress,
      userAgent: userAgent,
      email: email,
      details: 'email verification code; delivered=$sent',
    );
    if (!sent) {
      await _logEvent(
        'otp_delivery_failed',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        email: email,
      );
    }
    return sent;
  }

  Future<bool> _isRateLimited({
    required String eventType,
    required String ipAddress,
    required Duration window,
    required int limit,
  }) async {
    return (await _countEvents(
          eventType: eventType,
          window: window,
          ipAddress: ipAddress,
        )) >=
        limit;
  }

  Future<int> _countEvents({
    required String eventType,
    required Duration window,
    String? ipAddress,
    int? userId,
    Session? executor,
  }) async {
    final rows = await (executor ?? _pool).execute(
      userId == null
          ? 'SELECT COUNT(*) FROM security_events WHERE event_type = \$1 '
                'AND ip_address = \$2 AND created_at >= \$3'
          : 'SELECT COUNT(*) FROM security_events WHERE event_type = \$1 '
                'AND user_id = \$2 AND created_at >= \$3',
      parameters: [eventType, userId ?? ipAddress, _clock().subtract(window)],
    );
    return rows.first[0] as int;
  }

  Future<void> _logEvent(
    String eventType, {
    required String ipAddress,
    String? userAgent,
    String? email,
    String? details,
    int? userId,
    Session? executor,
  }) async {
    await (executor ?? _pool).execute(
      'INSERT INTO security_events '
      '(event_type, user_id, email_tried, ip_address, user_agent, details, created_at) '
      'VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7)',
      parameters: [
        eventType,
        userId,
        email?.toLowerCase(),
        ipAddress,
        userAgent?.substring(0, min(userAgent.length, 255)),
        details?.substring(0, min(details.length, 255)),
        _clock(),
      ],
    );
  }

  String _hashOtp(String otp) => Hmac(
    sha256,
    utf8.encode(_otpPepper),
  ).convert(utf8.encode(otp)).toString();

  static String _generateOtp() =>
      Random.secure().nextInt(1000000).toString().padLeft(6, '0');

  static bool _constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left.codeUnitAt(index) ^ right.codeUnitAt(index);
    }
    return difference == 0;
  }

  static AuthResponse _error(int status, String code, String message) =>
      AuthResponse(status, {
        'error': {'code': code, 'message': message},
      });

  static String _string(Object? value) => value is String ? value : '';

  static String? _normalizeEmail(Object? value) {
    final email = _string(value).trim().toLowerCase();
    if (email.isEmpty ||
        email.length > 254 ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return null;
    }
    return email;
  }

  static String? _cleanNamePart(String input) {
    final value = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (value.isEmpty || value.length > 50) return null;
    final letters = RegExp(r'\p{L}', unicode: true);
    if (!value.runes.every((rune) {
      final character = String.fromCharCode(rune);
      return letters.hasMatch(character) ||
          character == ' ' ||
          character == '.' ||
          character == "'" ||
          character == '-';
    })) {
      return null;
    }
    return value;
  }

  static String? _passwordError(String password) {
    if (password.length < 8) return 'Use at least 8 characters.';
    if (password.length > 128) return 'Use no more than 128 characters.';
    if (!RegExp(r'[A-Za-z]').hasMatch(password)) {
      return 'Include at least one letter.';
    }
    if (!RegExp(r'\d').hasMatch(password))
      return 'Include at least one number.';
    return null;
  }

  static bool _validIsoDate(String value) =>
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);

  static String? _cleanText(
    Object? raw,
    int maxLength,
    String field,
    Map<String, String> fields, {
    bool multiline = false,
  }) {
    final input = _string(raw);
    final value = multiline
        ? input.trim()
        : input.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (value.isEmpty) return null;
    if (value.length > maxLength) {
      fields[field] = 'Keep the $field under $maxLength characters.';
      return null;
    }
    return value;
  }

  static String? _parsePhone(Object? raw, Map<String, String> fields) {
    final value = _string(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (value.isEmpty) return null;
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 ||
        digits.length > 15 ||
        !RegExp(r'^\+?[0-9 ()\-]+$').hasMatch(value)) {
      fields['phone'] = 'Enter a valid phone number.';
      return null;
    }
    return value;
  }

  static int? _parseExperienceYears(Object? raw, Map<String, String> fields) {
    if (raw == null || raw == '') return null;
    final value = raw is int ? raw : int.tryParse(_string(raw));
    if (value == null) {
      fields['experienceYears'] = 'Enter a whole number of years.';
    } else if (value < 0 || value > 60) {
      fields['experienceYears'] = 'Enter between 0 and 60 years.';
    }
    return value != null && value >= 0 && value <= 60 ? value : null;
  }

  static List<_AvailabilitySlot> _parseAvailability(
    Object? raw,
    Map<String, String> fields,
  ) {
    if (raw is! List) {
      fields['availability'] = 'Add at least one availability slot.';
      return [];
    }
    if (raw.length > 21) {
      fields['availability'] = 'Choose up to 21 slots.';
      return [];
    }
    final slots = <_AvailabilitySlot>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is! Map) {
        fields['availability'] = 'Choose valid availability slots.';
        return [];
      }
      final day = _string(item['day']).trim().toLowerCase();
      final start = _string(item['start']).trim();
      final end = _string(item['end']).trim();
      if (!_days.containsKey(day)) {
        fields['availability'] = 'Choose a valid day.';
        return [];
      }
      final startMinutes = _minutesAfterMidnight(start);
      final endMinutes = _minutesAfterMidnight(end);
      if (startMinutes == null || endMinutes == null) {
        fields['availability'] = 'Choose valid start and end times.';
        return [];
      }
      if (startMinutes >= endMinutes) {
        fields['availability'] = 'End time must be after start time.';
        return [];
      }
      final key = '$day|$start|$end';
      if (seen.add(key)) {
        slots.add(_AvailabilitySlot(_days[day]!, start, end));
      }
    }
    return slots;
  }

  static int? _minutesAfterMidnight(String value) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static List<_RecoveryQuestion> _parseQuestions(
    Object? raw,
    Map<String, String> fields,
  ) {
    if (raw is! List || raw.length != 3) {
      fields['securityQuestions'] = 'Choose 3 different recovery questions.';
      return [];
    }
    final parsed = <_RecoveryQuestion>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is! Map) {
        fields['securityQuestions'] = 'Choose questions from the list.';
        return [];
      }
      final key = _string(item['key']).trim();
      if (!_questionKeys.contains(key)) {
        fields['securityQuestions'] = 'Choose questions from the list.';
        return [];
      }
      if (!seen.add(key)) {
        fields['securityQuestions'] = 'Choose 3 different questions.';
        return [];
      }
      final answer = _string(
        item['answer'],
      ).trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
      if (answer.length < 2) {
        fields['securityQuestions'] =
            'Enter an answer with at least 2 characters.';
        return [];
      }
      if (answer.length > 100) {
        fields['securityQuestions'] = 'Keep each answer under 100 characters.';
        return [];
      }
      parsed.add(_RecoveryQuestion(key, answer));
    }
    return parsed;
  }
}

class _AvailabilitySlot {
  const _AvailabilitySlot(this.dayIndex, this.start, this.end);

  final int dayIndex;
  final String start;
  final String end;
}

class _RecoveryQuestion {
  const _RecoveryQuestion(this.key, this.normalizedAnswer);

  final String key;
  final String normalizedAnswer;
}
