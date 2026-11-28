import 'dart:io';

import 'package:backend/auth/auth_service.dart';
import 'package:backend/auth/jwt_tokens.dart';
import 'package:backend/auth/otp_mailer.dart';
import 'package:backend/auth/password_hasher.dart';
import 'package:backend/db.dart';
import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

late Pool<Object?> _pool;
late DateTime _now;
late DeterministicOtpMailer _mailer;
late AuthService _service;
var _sequence = 0;
var _ipSequence = 0;
final _createdEmails = <String>[];
const _password = 'testpass123';
const _jwtSecret = 'phase2b-jwt-test-secret-with-at-least-32-bytes';

void main() {
  setUpAll(() async {
    final env = DotEnv(includePlatformEnvironment: true);
    final envFile = File('.env');
    if (envFile.existsSync()) env.load([envFile.path]);
    if (env['TEST_DB_NAME'] != 'tutormatch_test') {
      throw StateError('Phase 2b tests require TEST_DB_NAME=tutormatch_test.');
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
  });

  setUp(() {
    _now = DateTime.now().toUtc();
    _mailer = DeterministicOtpMailer();
    _service = _newService();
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
      "DELETE FROM security_events WHERE ip_address LIKE '2001:db8:2::%'",
    );
    await _pool.close();
  });

  test(
    'login wrong email and wrong password have the same generic error',
    () async {
      final email = await _createUser();
      final wrongPassword = await _service.login(
        body: {'email': email, 'password': 'wrong-password2'},
        ipAddress: _ip(),
      );
      final unknownEmail = await _service.login(
        body: {
          'email': 'unknown-${_sequence}@example.test',
          'password': _password,
        },
        ipAddress: _ip(),
      );
      expect(wrongPassword.statusCode, 401);
      expect(unknownEmail.statusCode, 401);
      expect(wrongPassword.body, unknownEmail.body);
      expect(
        (wrongPassword.body['error']! as Map<String, Object?>)['message'],
        'Incorrect email or password.',
      );
    },
  );

  test('login requires a verified email', () async {
    final email = await _createUser(verified: false);
    final response = await _service.login(
      body: {'email': email, 'password': _password},
      ipAddress: _ip(),
    );
    expect(response.statusCode, 403);
    expect(_errorCode(response), 'EMAIL_NOT_VERIFIED');
  });

  test('login lockout tiers use exact counts and durations', () async {
    final email = await _createUser();
    final tiers = <int, Duration>{
      3: const Duration(seconds: 15),
      6: const Duration(seconds: 30),
      9: const Duration(seconds: 60),
      12: const Duration(minutes: 15),
    };
    for (var attempt = 1; attempt <= 12; attempt++) {
      final response = await _service.login(
        body: {'email': email, 'password': 'wrong-password2'},
        ipAddress: _ip(),
      );
      expect(response.statusCode, 401, reason: 'failed attempt $attempt');
      final duration = tiers[attempt];
      if (duration != null) {
        final rows = await _pool.execute(
          'SELECT failed_attempts, locked_until FROM users WHERE email = \$1',
          parameters: [email],
        );
        expect(rows.first[0], attempt);
        expect((rows.first[1] as DateTime).toUtc().difference(_now), duration);
        final locked = await _service.login(
          body: {'email': email, 'password': _password},
          ipAddress: _ip(),
        );
        expect(locked.statusCode, 423);
        expect(_errorCode(locked), 'LOCKED');
        _now = _now.add(duration + const Duration(seconds: 1));
      }
    }
    final afterFullLock = await _service.login(
      body: {'email': email, 'password': 'wrong-password2'},
      ipAddress: _ip(),
    );
    expect(afterFullLock.statusCode, 401);
    final rows = await _pool.execute(
      'SELECT failed_attempts, locked_until FROM users WHERE email = \$1',
      parameters: [email],
    );
    expect(rows.first[0], 1);
    expect(rows.first[1], isNull);
  });

  test(
    'login lock response matches contract and success clears lockout',
    () async {
      final email = await _createUser();
      for (var attempt = 1; attempt <= 3; attempt++) {
        final failed = await _service.login(
          body: {'email': email, 'password': 'wrong-password2'},
          ipAddress: _ip(),
        );
        expect(failed.statusCode, 401, reason: 'failed attempt $attempt');
      }

      final locked = await _service.login(
        body: {'email': email, 'password': _password},
        ipAddress: _ip(),
      );
      expect(locked.statusCode, 423);
      expect(locked.body, {
        'error': {
          'code': 'LOCKED',
          'message': 'Too many wrong passwords. Try again in 15 seconds.',
        },
      });

      _now = _now.add(const Duration(seconds: 16));
      final success = await _service.login(
        body: {'email': email, 'password': _password},
        ipAddress: _ip(),
      );
      expect(success.statusCode, 200);
      final rows = await _pool.execute(
        'SELECT failed_attempts, locked_until FROM users WHERE email = \$1',
        parameters: [email],
      );
      expect(rows.first[0], 0);
      expect(rows.first[1], isNull);
    },
  );

  test('access JWT rejects expiration and signature tampering', () {
    final tokens = JwtTokens(secret: _jwtSecret, clock: () => _now);
    final pair = tokens.createPair(userId: 7, sessionVersion: 2);
    expect(tokens.verify(pair.accessToken, expectedType: 'access'), isNotNull);
    final parts = pair.accessToken.split('.');
    final altered =
        '${parts[0]}.${parts[1]}.'
        '${parts[2].substring(0, parts[2].length - 1)}x';
    expect(tokens.verify(altered, expectedType: 'access'), isNull);
    _now = _now.add(const Duration(minutes: 16));
    expect(tokens.verify(pair.accessToken, expectedType: 'access'), isNull);
  });

  test('refresh rotates tokens and reuse revokes the whole family', () async {
    final email = await _createUser();
    final login = await _login(email);
    final firstRefresh = _bodyToken(login, 'refreshToken');
    final rotated = await _service.refresh(
      body: {'refreshToken': firstRefresh},
      ipAddress: _ip(),
    );
    expect(rotated.statusCode, 200);
    final secondRefresh = _bodyToken(rotated, 'refreshToken');
    expect(secondRefresh, isNot(firstRefresh));

    final reuse = await _service.refresh(
      body: {'refreshToken': firstRefresh},
      ipAddress: _ip(),
    );
    expect(reuse.statusCode, 401);
    expect(_errorCode(reuse), 'REFRESH_TOKEN_REUSED');
    final afterReuse = await _service.refresh(
      body: {'refreshToken': secondRefresh},
      ipAddress: _ip(),
    );
    expect(afterReuse.statusCode, 401);

    final rows = await _pool.execute(
      'SELECT COUNT(*), COUNT(*) FILTER (WHERE revoked_at IS NOT NULL) '
      'FROM refresh_tokens WHERE user_id = '
      '(SELECT id FROM users WHERE email = \$1)',
      parameters: [email],
    );
    expect(rows.first[0], 2);
    expect(rows.first[1], 2);
  });

  test('logout revokes its associated refresh token', () async {
    final email = await _createUser();
    final login = await _login(email);
    final access = _bodyToken(login, 'accessToken');
    final refresh = _bodyToken(login, 'refreshToken');
    final principal = await _service.authenticateAccessToken(access);
    expect(principal, isNotNull);

    await _service.logout(principal: principal!, ipAddress: _ip());
    final rows = await _pool.execute(
      'SELECT revoked_at FROM refresh_tokens WHERE token_digest = \$1',
      parameters: [
        JwtTokens(secret: _jwtSecret, clock: () => _now).digest(refresh),
      ],
    );
    expect(rows.first[0], isA<DateTime>());
    final response = await _service.refresh(
      body: {'refreshToken': refresh},
      ipAddress: _ip(),
    );
    expect(response.statusCode, 401);
  });

  test('session_version change invalidates existing access JWTs', () async {
    final email = await _createUser();
    final login = await _login(email);
    final access = _bodyToken(login, 'accessToken');
    expect(await _service.authenticateAccessToken(access), isNotNull);
    await _pool.execute(
      'UPDATE users SET session_version = session_version + 1 WHERE email = \$1',
      parameters: [email],
    );
    expect(await _service.authenticateAccessToken(access), isNull);
  });

  test(
    'reset token context, wrong-answer lockout and password reset work',
    () async {
      final email = await _createUser();
      final beforeLogin = await _login(email);
      final oldAccess = _bodyToken(beforeLogin, 'accessToken');
      final forgot = await _service.forgotPassword(
        body: {'email': email},
        ipAddress: _ip(),
      );
      expect(forgot.statusCode, 202);
      expect(_mailer.resetTokens, hasLength(1));
      final resetToken = _mailer.resetTokens.single;
      final context = await _service.resetContext(resetToken);
      expect(context.body['required'], isTrue);
      expect(context.body['questions'], hasLength(3));

      final wrongAnswers = [
        {'key': 'childhood_street', 'answer': 'Wrong Street'},
        {'key': 'mother_maiden', 'answer': 'Wrong Answer'},
        {'key': 'favorite_food', 'answer': 'Wrong Food'},
      ];
      for (var attempt = 1; attempt <= 5; attempt++) {
        final wrong = await _service.resetPassword(
          body: {
            'token': resetToken,
            'password': 'NewPassword234',
            'answers': wrongAnswers,
          },
          ipAddress: _ip(),
        );
        expect(wrong.statusCode, 401, reason: 'wrong answer $attempt');
        expect(_errorCode(wrong), 'SECURITY_ANSWER_FAILED');
      }
      final limited = await _service.resetPassword(
        body: {
          'token': resetToken,
          'password': 'NewPassword234',
          'answers': wrongAnswers,
        },
        ipAddress: _ip(),
      );
      expect(limited.statusCode, 429);
      expect(_errorCode(limited), 'RATE_LIMITED');

      _now = _now.add(const Duration(minutes: 11));
      final versionBeforeReset = await _pool.execute(
        'SELECT session_version FROM users WHERE email = \$1',
        parameters: [email],
      );
      final versionBefore = versionBeforeReset.first[0] as int;
      final reset = await _service.resetPassword(
        body: {
          'token': resetToken,
          'password': _password,
          'answers': [
            {'key': 'childhood_street', 'answer': '  RIZAL   Street '},
            {'key': 'mother_maiden', 'answer': 'sAnToS'},
            {'key': 'favorite_food', 'answer': 'Adobo'},
          ],
        },
        ipAddress: _ip(),
      );
      expect(reset.statusCode, 200);
      expect(reset.body.containsKey('sessionVersion'), isFalse);
      final versionAfterReset = await _pool.execute(
        'SELECT session_version FROM users WHERE email = \$1',
        parameters: [email],
      );
      expect(versionAfterReset.first[0], versionBefore + 1);
      expect(await _service.authenticateAccessToken(oldAccess), isNull);
      final reused = await _service.resetPassword(
        body: {
          'token': resetToken,
          'password': 'AnotherPassword123',
          'answers': [
            {'key': 'childhood_street', 'answer': 'Rizal Street'},
            {'key': 'mother_maiden', 'answer': 'Santos'},
            {'key': 'favorite_food', 'answer': 'Adobo'},
          ],
        },
        ipAddress: _ip(),
      );
      expect(_errorCode(reused), 'INVALID_RESET_TOKEN');
      expect((await _login(email)).statusCode, 200);
    },
  );

  test(
    'security-question update keeps an empty answer for the same key',
    () async {
      final email = await _createUser();
      final login = await _login(email);
      final principal = (await _service.authenticateAccessToken(
        _bodyToken(login, 'accessToken'),
      ))!;
      final before = await _service.mySecurityQuestions(principal.userId);
      expect(before.body['questions'], hasLength(3));
      final updated = await _service.updateSecurityQuestions(
        userId: principal.userId,
        ipAddress: _ip(),
        body: {
          'questions': [
            {'key': 'childhood_street', 'answer': ''},
            {'key': 'mother_maiden', 'answer': 'Santos'},
            {'key': 'favorite_food', 'answer': 'Adobo'},
          ],
        },
      );
      expect(updated.statusCode, 200);
      expect(
        (await _service
            .mySecurityQuestions(principal.userId)
            .then((response) => response.body['questions'])),
        hasLength(3),
      );
    },
  );
}

AuthService _newService({String? fixedResetToken}) => AuthService(
  pool: _pool,
  otpPepper: 'test-phase2b-otp-pepper',
  jwtSecret: _jwtSecret,
  mailer: _mailer,
  clock: () => _now,
  otpGenerator: () => '123456',
  resetTokenGenerator: () =>
      fixedResetToken ??
      'reset-token-${++_sequence}-012345678901234567890123456789',
);

Future<String> _createUser({bool verified = true}) async {
  final email = 'phase2b-${++_sequence}@example.test';
  _createdEmails.add(email);
  const hasher = PasswordHasher();
  final passwordHash = hasher.hash(_password);
  final answerHashes = [
    hasher.hash('rizal street'),
    hasher.hash('santos'),
    hasher.hash('adobo'),
  ];
  await _pool.runTx((session) async {
    final users = await session.execute(
      'INSERT INTO users (role, name, first_name, last_name, email, password_hash, '
      'email_verified_at) VALUES (\'student\', \'Phase 2b Tester\', \'Phase\', '
      '\'Tester\', \$1, \$2, \$3) RETURNING id',
      parameters: [email, passwordHash, verified ? _now : null],
    );
    final userId = users.first[0] as int;
    await session.execute(
      'INSERT INTO profiles (user_id, bio, area_barangay, area_city) '
      'VALUES (\$1, \'A test profile for authentication phase two.\', '
      '\'Del Pilar\', \'Cabadbaran City\')',
      parameters: [userId],
    );
    const questions = ['childhood_street', 'mother_maiden', 'favorite_food'];
    for (var index = 0; index < questions.length; index++) {
      await session.execute(
        'INSERT INTO user_security_questions '
        '(user_id, slot, question_key, answer_hash) VALUES (\$1, \$2, \$3, \$4)',
        parameters: [userId, index + 1, questions[index], answerHashes[index]],
      );
    }
  });
  return email;
}

Future<AuthResponse> _login(String email) => _service.login(
  body: {'email': email, 'password': _password},
  ipAddress: _ip(),
);

String _ip() {
  _ipSequence++;
  return '2001:db8:2::${_ipSequence.toRadixString(16)}';
}

String _bodyToken(AuthResponse response, String name) =>
    response.body[name]! as String;

String _errorCode(AuthResponse response) =>
    (response.body['error']! as Map<String, Object?>)['code']! as String;
