import 'dart:io';

import 'package:backend/db.dart';
import 'package:backend/profile/avatar_storage.dart';
import 'package:backend/profile/profile_service.dart';
import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

late Pool<Object?> _pool;
late Directory _avatarDirectory;
late ProfileService _service;
var _emailSequence = 0;
final _createdEmails = <String>[];

const _png = <int>[
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x00,
];

void main() {
  setUpAll(() async {
    final env = DotEnv(includePlatformEnvironment: true);
    final envFile = File('.env');
    if (envFile.existsSync()) env.load([envFile.path]);
    if (env['TEST_DB_NAME'] != 'tutormatch_test') {
      throw StateError('Profile tests require TEST_DB_NAME=tutormatch_test.');
    }
    final password = env['TEST_DB_PASSWORD'] ?? env['DB_PASSWORD'] ?? '';
    if (password.isEmpty) {
      throw StateError('Set TEST_DB_PASSWORD for tutormatch_test.');
    }
    _pool = DatabasePool(
      DatabaseConfig(
        host: env['TEST_DB_HOST'] ?? env['DB_HOST'] ?? 'localhost',
        port: int.parse(env['TEST_DB_PORT'] ?? env['DB_PORT'] ?? '5432'),
        database: 'tutormatch_test',
        username: env['TEST_DB_USER'] ?? env['DB_USER'] ?? 'tutormatch_app',
        password: password,
        sslMode: sslModeFromEnvironment(
          env['TEST_DB_SSLMODE'] ?? env['DB_SSLMODE'],
        ),
      ),
    ).pool;
    _avatarDirectory = await Directory.systemTemp.createTemp(
      'tutormatch-profile-avatars-',
    );
    _service = ProfileService(
      pool: _pool,
      avatars: AvatarStorage(directory: _avatarDirectory),
    );
  });

  tearDownAll(() async {
    for (final email in _createdEmails) {
      await _pool.execute(
        'DELETE FROM users WHERE email = \$1',
        parameters: [email],
      );
    }
    await _pool.close();
    if (await _avatarDirectory.exists()) {
      await _avatarDirectory.delete(recursive: true);
    }
  });

  test('subjects search and levels match the reference vocabulary', () async {
    final subjects = await _service.subjects('calc');
    expect(subjects.statusCode, 200);
    final rows = subjects.body['subjects']! as List<Object?>;
    expect(
      rows.map((row) => (row! as Map<String, Object?>)['id']),
      contains('sub_calculus'),
    );
    expect(
      rows.map((row) => (row! as Map<String, Object?>)['id']),
      isNot(contains('sub_physics')),
    );

    final levels = _service.levels().body['levels']! as List<Object?>;
    expect(levels.map((item) => (item! as Map<String, String>)['id']), [
      'elementary',
      'high_school',
      'senior_high',
      'college',
      'adult',
    ]);
  });

  test(
    'completeness follows source weights for incomplete and complete profiles',
    () async {
      final userId = await _createUser();
      final initial = await _service.myCompleteness(userId);
      expect(initial.body['percent'], 20);
      expect(initial.body['requiredComplete'], isFalse);

      final saved = await _service.updateMyProfile(
        userId: userId,
        body: _completeStudentProfile(),
      );
      expect(saved.statusCode, 200);
      final profile = saved.body['profile']! as Map<String, Object?>;
      expect(profile['completeness'], 90);
      expect(profile['requiredComplete'], isTrue);

      await _pool.execute(
        'UPDATE profiles SET verified_at = CURRENT_TIMESTAMP WHERE user_id = \$1',
        parameters: [userId],
      );
      final verified = await _service.myCompleteness(userId);
      expect(verified.body['percent'], 95);
    },
  );

  test('invalid subjects and overlapping slots write nothing', () async {
    final userId = await _createUser();
    final response = await _service.updateMyProfile(
      userId: userId,
      body: {
        'subjects': [
          {'id': 'missing_subject', 'level': 'college'},
        ],
        'availability': [
          {'day': 'tue', 'start': '18:00', 'end': '20:00'},
          {'day': 'tue', 'start': '19:30', 'end': '21:00'},
        ],
      },
    );
    expect(response.statusCode, 400);
    final fields =
        (response.body['error']! as Map<String, Object?>)['fields']
            as Map<String, Object?>;
    expect(fields['subjects'], isNotNull);
    expect(fields['availability'], 'Availability slots cannot overlap.');

    final profile = await _service.myProfile(userId);
    final payload = profile.body['profile']! as Map<String, Object?>;
    expect(payload['subjects'], isEmpty);
    expect(payload['availability'], isEmpty);
  });

  test(
    'profile PATCH is owner-scoped and persists subjects and availability',
    () async {
      final ownerId = await _createUser();
      final otherId = await _createUser();
      final beforeOther = await _service.myProfile(otherId);
      final otherBio =
          (beforeOther.body['profile']! as Map<String, Object?>)['bio'];

      final response = await _service.updateMyProfile(
        userId: ownerId,
        body: {
          ..._completeStudentProfile(),
          'userId': otherId,
          'bio': 'Owner profile update made through the authenticated account.',
        },
      );
      expect(response.statusCode, 200);
      final profile = response.body['profile']! as Map<String, Object?>;
      expect(profile['userId'], ownerId);
      expect(profile['subjects'], hasLength(2));
      expect(profile['availability'], hasLength(1));

      final afterOther = await _service.myProfile(otherId);
      expect(
        (afterOther.body['profile']! as Map<String, Object?>)['bio'],
        otherBio,
      );
    },
  );

  test('public profile hides blocked users and gates contact fields', () async {
    final viewerId = await _createUser(role: 'student');
    final ownerId = await _createUser(role: 'tutor');
    final ownerProfile = await _profileIdFor(ownerId);
    await _service.updateMyProfile(
      userId: ownerId,
      body: {
        'phone': '+1 (415) 555-0138',
        'addressLine': 'Private address line',
        'province': 'Agusan del Norte',
        'postalCode': '8600',
        'showPhone': true,
        'showAddress': true,
      },
    );

    final strangerView = await _service.publicProfile(
      viewerId: viewerId,
      profileId: ownerProfile,
    );
    expect(strangerView.statusCode, 200);
    var public = strangerView.body['profile']! as Map<String, Object?>;
    expect(public.containsKey('phone'), isFalse);
    expect(public.containsKey('address'), isFalse);
    expect(public['area'], {
      'barangay': 'Del Pilar',
      'city': 'Cabadbaran City',
    });
    expect(public.containsKey('email'), isFalse);
    expect(public.containsKey('birthdate'), isFalse);

    await _pool.execute(
      'INSERT INTO match_requests '
      '(from_user_id, to_user_id, status, responded_at, expires_at) '
      'VALUES (\$1, \$2, \'accepted\', CURRENT_TIMESTAMP, '
      'CURRENT_TIMESTAMP + INTERVAL \'7 days\')',
      parameters: [viewerId, ownerId],
    );
    final matchedView = await _service.publicProfile(
      viewerId: viewerId,
      profileId: ownerProfile,
    );
    public = matchedView.body['profile']! as Map<String, Object?>;
    expect(public['phone'], '+1 (415) 555-0138');
    expect(
      (public['address']! as Map<String, Object?>)['line'],
      'Private address line',
    );

    await _service.updateMyProfile(
      userId: ownerId,
      body: {'showPhone': false, 'showAddress': false},
    );
    final hiddenAgain = await _service.publicProfile(
      viewerId: viewerId,
      profileId: ownerProfile,
    );
    public = hiddenAgain.body['profile']! as Map<String, Object?>;
    expect(public.containsKey('phone'), isFalse);
    expect(public.containsKey('address'), isFalse);

    await _pool.execute(
      'INSERT INTO blocks (blocker_id, blocked_id) VALUES (\$1, \$2)',
      parameters: [ownerId, viewerId],
    );
    final blocked = await _service.publicProfile(
      viewerId: viewerId,
      profileId: ownerProfile,
    );
    expect(blocked.statusCode, 404);
  });

  test(
    'avatar type and size are checked and replacement removes old file',
    () async {
      final userId = await _createUser();
      final unsupported = await _service.uploadAvatar(
        userId: userId,
        contentType: 'application/octet-stream',
        bytes: _png,
      );
      expect(unsupported.statusCode, 400);

      final oversized = await _service.uploadAvatar(
        userId: userId,
        contentType: 'image/png',
        bytes: List<int>.filled(AvatarStorage.maxBytes + 1, 0),
      );
      expect(oversized.statusCode, 400);

      final badSignature = await _service.uploadAvatar(
        userId: userId,
        contentType: 'image/png',
        bytes: List<int>.filled(32, 0),
      );
      expect(badSignature.statusCode, 400);

      final first = await _service.uploadAvatar(
        userId: userId,
        contentType: 'image/png',
        bytes: _png,
      );
      expect(first.statusCode, 201);
      final firstUrl = first.body['photoUrl']! as String;
      final firstFile = File(
        '${_avatarDirectory.path}${Platform.pathSeparator}'
        '${firstUrl.split('/').last}',
      );
      expect(await firstFile.exists(), isTrue);

      final second = await _service.uploadAvatar(
        userId: userId,
        contentType: 'image/png',
        bytes: [..._png, 1],
      );
      expect(second.statusCode, 201);
      final secondUrl = second.body['photoUrl']! as String;
      expect(secondUrl, isNot(firstUrl));
      expect(await firstFile.exists(), isFalse);
      final storedProfile = await _service.myProfile(userId);
      expect(
        (storedProfile.body['profile']! as Map<String, Object?>)['photoUrl'],
        secondUrl,
      );
      final readBack = await _service.readAvatar(secondUrl.split('/').last);
      expect(readBack?.bytes, [..._png, 1]);
      expect(await _service.readAvatar('..\\..\\users.csv'), isNull);
    },
  );
}

Map<String, Object?> _completeStudentProfile() => {
  'bio': 'A detailed student profile for completeness and onboarding tests.',
  'subjects': [
    {'id': 'sub_calculus', 'level': 'senior_high'},
    {'id': 'sub_physics', 'level': 'college'},
  ],
  'styleTags': ['visual', 'step_by_step'],
  'goalTags': ['exam_prep'],
  'budgetMinCentavos': 30000,
  'budgetMaxCentavos': 45000,
  'format': 'both',
  'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
  'availability': [
    {'day': 'tue', 'start': '18:00', 'end': '20:00'},
  ],
};

Future<int> _createUser({
  String role = 'student',
  String bio = 'A profile bio that is long enough.',
}) async {
  final email = 'profile-${++_emailSequence}@example.test';
  _createdEmails.add(email);
  return _pool.runTx((session) async {
    final users = await session.execute(
      'INSERT INTO users '
      '(role, name, first_name, last_name, email, password_hash, '
      'email_verified_at) VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7) '
      'RETURNING id',
      parameters: [
        role,
        'Profile Test User',
        'Profile',
        'Tester',
        email,
        'unused-test-hash',
        DateTime.now().toUtc(),
      ],
    );
    final userId = users.first[0] as int;
    await session.execute(
      'INSERT INTO profiles '
      '(user_id, bio, area_barangay, area_city, phone, address_line) '
      'VALUES (\$1, \$2, \'Del Pilar\', \'Cabadbaran City\', '
      '\'+1 (415) 555-0138\', \'Private address line\')',
      parameters: [userId, bio],
    );
    return userId;
  });
}

Future<int> _profileIdFor(int userId) async {
  final rows = await _pool.execute(
    'SELECT id FROM profiles WHERE user_id = \$1',
    parameters: [userId],
  );
  return rows.first[0] as int;
}
