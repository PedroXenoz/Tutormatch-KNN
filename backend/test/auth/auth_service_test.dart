import 'dart:convert';
import 'dart:io';

import 'package:backend/auth/auth_service.dart';
import 'package:backend/auth/otp_mailer.dart';
import 'package:backend/db.dart';
import 'package:crypto/crypto.dart';
import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

late Pool<Object?> _pool;
late DateTime _now;
late DeterministicOtpMailer _mailer;
late String _ip;
var _emailSequence = 0;
final _createdEmails = <String>[];

void main() {
  setUpAll(() async {
    final env = DotEnv(includePlatformEnvironment: true);
    final envFile = File('.env');
    if (envFile.existsSync()) env.load([envFile.path]);
    if (env['TEST_DB_NAME'] != 'tutormatch_test') {
      throw StateError(
        'Auth tests require TEST_DB_NAME=tutormatch_test; refusing another database.',
      );
    }
    final settings = DatabaseConfig(
      host: env['TEST_DB_HOST'] ?? env['DB_HOST'] ?? 'localhost',
      port: int.parse(env['TEST_DB_PORT'] ?? env['DB_PORT'] ?? '5432'),
      database: 'tutormatch_test',
      username: env['TEST_DB_USER'] ?? env['DB_USER'] ?? 'tutormatch_app',
      password: env['TEST_DB_PASSWORD'] ?? env['DB_PASSWORD'] ?? '',
      sslMode: sslModeFromEnvironment(
        env['TEST_DB_SSLMODE'] ?? env['DB_SSLMODE'],
      ),
    );
    if (settings.password.isEmpty) {
      throw StateError(
        'Set TEST_DB_PASSWORD for the tutormatch_test database.',
      );
    }
    _pool = DatabasePool(settings).pool;
    await _pool.execute(
      "DELETE FROM security_events WHERE ip_address LIKE '198.51.100.%'",
    );
    await _pool.execute(
      "DELETE FROM security_events WHERE ip_address LIKE '2001:db8::%'",
    );
  });

  setUp(() {
    _now = DateTime.utc(2026, 1, 1);
    _mailer = DeterministicOtpMailer();
    _ip =
        '2001:db8::${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
  });

  tearDownAll(() async {
    for (final email in _createdEmails) {
      await _pool.execute(
        'DELETE FROM users WHERE email = \$1',
        parameters: [email],
      );
      await _pool.execute(
        'DELETE FROM security_events WHERE email_tried = \$1',
        parameters: [email],
      );
    }
    await _pool.execute(
      "DELETE FROM security_events WHERE ip_address LIKE '198.51.100.%'",
    );
    await _pool.execute(
      "DELETE FROM security_events WHERE ip_address LIKE '2001:db8::%'",
    );
    await _pool.close();
  });

  test(
    'failed signup rolls back user, profile, availability and recovery rows',
    () async {
      final email = _nextEmail();
      final service = _service(
        signupStageCallback: (_) async => throw StateError('injected failure'),
      );

      await expectLater(
        service.register(body: _validSignup(email), ipAddress: _ip),
        throwsStateError,
      );
      final rows = await _pool.execute(
        'SELECT COUNT(*) FROM users WHERE email = \$1',
        parameters: [email],
      );
      expect(rows.first[0], 0);
      expect(_mailer.deliveredOtps, isEmpty);
    },
  );

  test(
    'signup stores only a peppered HMAC digest and correct OTP verifies',
    () async {
      final email = _nextEmail();
      final response = await _service().register(
        body: _validSignup(email),
        ipAddress: _ip,
        userAgent: 'auth test',
      );
      expect(response.statusCode, 201);
      expect(response.body['verificationRequired'], isTrue);
      expect(_mailer.deliveredOtps, ['123456']);

      final rows = await _pool.execute(
        'SELECT otp_hash, expires_at, attempts, used_at FROM email_otps '
        'WHERE user_id = (SELECT id FROM users WHERE email = \$1) '
        'ORDER BY id DESC LIMIT 1',
        parameters: [email],
      );
      final storedHash = rows.first[0] as String;
      expect(storedHash, hasLength(64));
      expect(storedHash, isNot('123456'));
      expect(
        storedHash,
        Hmac(
          sha256,
          utf8.encode('test-only-pepper-value'),
        ).convert(utf8.encode('123456')).toString(),
      );
      expect(
        rows.first[1],
        DateTime.utc(2026, 1, 1).add(const Duration(minutes: 5)),
      );
      final signupRows = await _pool.execute(
        'SELECT '
        '(SELECT COUNT(*) FROM profiles WHERE user_id = users.id), '
        '(SELECT COUNT(*) FROM availability_slots WHERE profile_id = '
        '(SELECT id FROM profiles WHERE user_id = users.id)), '
        '(SELECT COUNT(*) FROM user_security_questions WHERE user_id = users.id) '
        'FROM users WHERE email = \$1',
        parameters: [email],
      );
      expect(signupRows.first[0], 1);
      expect(signupRows.first[1], 1);
      expect(signupRows.first[2], 3);
      final verify = await _service().verifyEmail(
        body: {'email': email, 'otp': '123456'},
        ipAddress: _ip,
      );
      expect(verify.statusCode, 200);
      expect(verify.body['user'], containsPair('id', isA<int>()));
      final userRows = await _pool.execute(
        'SELECT email_verified_at FROM users WHERE email = \$1',
        parameters: [email],
      );
      expect(userRows.first[0], isA<DateTime>());
    },
  );

  test('expired code is consumed and rejected', () async {
    final email = _nextEmail();
    await _service().register(body: _validSignup(email), ipAddress: _ip);
    _now = _now.add(const Duration(minutes: 5, seconds: 1));

    final result = await _service().verifyEmail(
      body: {'email': email, 'otp': '123456'},
      ipAddress: _ip,
    );
    expect(result.statusCode, 400);
    expect(_errorCode(result), 'OTP_EXPIRED');
    final rows = await _pool.execute(
      'SELECT used_at FROM email_otps '
      'WHERE user_id = (SELECT id FROM users WHERE email = \$1) '
      'ORDER BY id DESC LIMIT 1',
      parameters: [email],
    );
    expect(rows.first[0], isA<DateTime>());
  });

  test(
    'fifth wrong code burns OTP and prevents correct verification',
    () async {
      final email = _nextEmail();
      await _service().register(body: _validSignup(email), ipAddress: _ip);
      for (var attempt = 0; attempt < 5; attempt++) {
        final response = await _service().verifyEmail(
          body: {'email': email, 'otp': '000000'},
          ipAddress: _ip,
        );
        expect(response.statusCode, 400);
        expect(_errorCode(response), 'INVALID_OTP');
      }
      final rows = await _pool.execute(
        'SELECT attempts, used_at FROM email_otps '
        'WHERE user_id = (SELECT id FROM users WHERE email = \$1) '
        'ORDER BY id DESC LIMIT 1',
        parameters: [email],
      );
      expect(rows.first[0], 5);
      expect(rows.first[1], isA<DateTime>());
      final finalAttempt = await _service().verifyEmail(
        body: {'email': email, 'otp': '123456'},
        ipAddress: _ip,
      );
      expect(_errorCode(finalAttempt), 'OTP_EXPIRED');
    },
  );

  test(
    'resend is generic for existing and unknown accounts and waits 60s',
    () async {
      final email = _nextEmail();
      await _service().register(body: _validSignup(email), ipAddress: _ip);
      final service = _service();
      final existing = await service.resendOtp(
        body: {'email': email},
        ipAddress: _ip,
      );
      final missing = await service.resendOtp(
        body: {'email': 'nobody-${_emailSequence}@example.test'},
        ipAddress: _ip,
      );
      expect(existing.statusCode, 202);
      expect(existing.body, missing.body);
      expect(_mailer.deliveredOtps, ['123456']);

      _now = _now.add(const Duration(seconds: 61));
      final resent = await service.resendOtp(
        body: {'email': email},
        ipAddress: _ip,
      );
      expect(resent.statusCode, 202);
      expect(_mailer.deliveredOtps, ['123456', '123456']);
    },
  );

  test(
    'resend is rate limited after five IP attempts in ten minutes',
    () async {
      final service = _service();
      for (var attempt = 0; attempt < 5; attempt++) {
        expect(
          (await service.resendOtp(
            body: {'email': 'unknown-${_emailSequence}@example.test'},
            ipAddress: _ip,
          )).statusCode,
          202,
        );
      }
      final limited = await service.resendOtp(
        body: {'email': 'unknown-${_emailSequence}@example.test'},
        ipAddress: _ip,
      );
      expect(limited.statusCode, 429);
      expect(_errorCode(limited), 'RATE_LIMITED');
    },
  );

  test('duplicate email is rejected', () async {
    final email = _nextEmail();
    final service = _service();
    expect(
      (await service.register(
        body: _validSignup(email),
        ipAddress: _ip,
      )).statusCode,
      201,
    );
    final duplicate = await service.register(
      body: _validSignup(email),
      ipAddress: _ip,
    );
    expect(duplicate.statusCode, 409);
    expect(_errorCode(duplicate), 'CONFLICT');
  });

  test('password confirmation mismatch is rejected', () async {
    final email = _nextEmail();
    final body = _validSignup(email)..['confirmPassword'] = 'different-pass2';
    final response = await _service().register(body: body, ipAddress: _ip);
    expect(response.statusCode, 400);
    expect(_fieldErrors(response), contains('confirmPassword'));
    await _expectNoAccount(email);
  });

  test('admin role is rejected at signup', () async {
    final email = _nextEmail();
    final body = _validSignup(email)..['role'] = 'admin';
    final response = await _service().register(body: body, ipAddress: _ip);
    expect(response.statusCode, 400);
    expect(_fieldErrors(response), contains('role'));
    await _expectNoAccount(email);
  });

  test('duplicate security questions are rejected at signup', () async {
    final email = _nextEmail();
    final body = _validSignup(email)
      ..['securityQuestions'] = [
        {'key': 'first_pet', 'answer': 'Milo'},
        {'key': 'first_pet', 'answer': 'Rex'},
        {'key': 'mother_maiden', 'answer': 'Santos'},
      ];
    final response = await _service().register(body: body, ipAddress: _ip);
    expect(response.statusCode, 400);
    expect(_fieldErrors(response), contains('securityQuestions'));
    await _expectNoAccount(email);
  });
}

Future<void> _expectNoAccount(String email) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM users WHERE email = \$1',
    parameters: [email],
  );
  expect(rows.first[0], 0);
}

AuthService _service({SignupStageCallback? signupStageCallback}) => AuthService(
  pool: _pool,
  otpPepper: 'test-only-pepper-value',
  jwtSecret: 'test-jwt-secret-that-is-at-least-thirty-two-bytes',
  mailer: _mailer,
  clock: () => _now,
  otpGenerator: () => '123456',
  signupStageCallback: signupStageCallback,
);

String _nextEmail() {
  final email = 'phase2a-${++_emailSequence}@example.test';
  _createdEmails.add(email);
  return email;
}

Map<String, Object?> _validSignup(String email) => {
  'role': 'student',
  'firstName': 'Ana',
  'middleName': 'Mae',
  'lastName': 'Cabahug',
  'email': email,
  'password': 'correct-horse2',
  'confirmPassword': 'correct-horse2',
  'terms': true,
  'birthdate': '2009-04-12',
  'gender': 'female',
  'phone': '0917 123 4567',
  'addressLine': 'Purok 2, Poblacion',
  'barangay': 'Del Pilar',
  'city': 'Cabadbaran City',
  'province': 'Agusan del Norte',
  'postalCode': '8600',
  'headline': 'Grade 11 STEM student',
  'bio': 'Preparing for college entrance exams.',
  'school': 'CSU Cabadbaran',
  'gradeLevel': 'Grade 11',
  'course': 'STEM',
  'experienceYears': null,
  'showPhone': false,
  'showAddress': false,
  'availability': [
    {'day': 'tue', 'start': '18:00', 'end': '20:00'},
  ],
  'securityQuestions': [
    {'key': 'childhood_street', 'answer': 'Rizal Street'},
    {'key': 'mother_maiden', 'answer': 'Santos'},
    {'key': 'favorite_food', 'answer': 'Adobo'},
  ],
};

String _errorCode(AuthResponse response) =>
    (response.body['error']! as Map<String, Object?>)['code']! as String;

List<String> _fieldErrors(AuthResponse response) {
  final error = response.body['error']! as Map<String, Object?>;
  final fields = error['fields']! as Map<String, Object?>;
  return fields.keys.cast<String>().toList();
}
