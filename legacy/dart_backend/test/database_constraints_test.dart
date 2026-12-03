import 'dart:io';

import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../lib/db.dart';

void main() {
  final env = DotEnv(includePlatformEnvironment: true);
  final envFile = File('.env');
  if (envFile.existsSync()) {
    env.load([envFile.path]);
  }

  final testDatabaseConfigured =
      (env['TEST_DB_NAME'] ?? env['DB_NAME']) == 'tutormatch_test' &&
      (env['TEST_DB_HOST'] ?? env['DB_HOST']) != null &&
      (env['TEST_DB_USER'] ?? env['DB_USER']) != null &&
      (env['TEST_DB_PASSWORD'] ?? env['DB_PASSWORD']) != null &&
      (env['TEST_DB_PASSWORD'] ?? env['DB_PASSWORD'])!.isNotEmpty;

  group('tutormatch_test constraints', () {
    test(
      'duplicate email is rejected',
      () async {
        if (!testDatabaseConfigured) return;
        await _withPool((pool) async {
          await _deleteTestUsers(pool);
          await pool.execute(
            "INSERT INTO users "
            "(role, name, email, password_hash) "
            "VALUES ('student', \$1, \$2, 'hash')",
            parameters: ['Test One', 'phase1-duplicate@example.test'],
          );
          await _expectPgException(
            pool.execute(
              "INSERT INTO users "
              "(role, name, email, password_hash) "
              "VALUES ('student', \$1, \$2, 'hash')",
              parameters: ['Test Two', 'phase1-duplicate@example.test'],
            ),
          );
        });
      },
      skip: testDatabaseConfigured
          ? false
          : 'Set DB_NAME=tutormatch_test and run migrations',
    );

    test(
      'invalid status and duplicate pending pairs are rejected',
      () async {
        if (!testDatabaseConfigured) return;
        await _withPool((pool) async {
          await _deleteTestUsers(pool);
          await pool.execute(
            "INSERT INTO users "
            "(role, name, email, password_hash) "
            "VALUES ('student', \$1, \$2, 'hash'), "
            "('tutor', \$3, \$4, 'hash')",
            parameters: [
              'Student Test',
              'phase1-student@example.test',
              'Tutor Test',
              'phase1-tutor@example.test',
            ],
          );
          final users = await pool.execute(
            "SELECT email, id FROM users "
            "WHERE email IN (\$1, \$2)",
            parameters: [
              'phase1-student@example.test',
              'phase1-tutor@example.test',
            ],
          );
          final studentId =
              users.firstWhere(
                    (row) => row[0] == 'phase1-student@example.test',
                  )[1]
                  as int;
          final tutorId =
              users.firstWhere(
                    (row) => row[0] == 'phase1-tutor@example.test',
                  )[1]
                  as int;
          await _expectPgException(
            pool.execute(
              "INSERT INTO match_requests "
              "(from_user_id, to_user_id, status, expires_at) "
              "VALUES (\$1, \$2, 'bad-status', CURRENT_TIMESTAMP)",
              parameters: [studentId, tutorId],
            ),
          );
          await pool.execute(
            "INSERT INTO match_requests "
            "(from_user_id, to_user_id, status, expires_at) "
            "VALUES (\$1, \$2, 'pending', CURRENT_TIMESTAMP + INTERVAL '7 days')",
            parameters: [studentId, tutorId],
          );
          await _expectPgException(
            pool.execute(
              "INSERT INTO match_requests "
              "(from_user_id, to_user_id, status, expires_at) "
              "VALUES (\$1, \$2, 'pending', CURRENT_TIMESTAMP + INTERVAL '7 days')",
              parameters: [tutorId, studentId],
            ),
          );
        });
      },
      skip: testDatabaseConfigured
          ? false
          : 'Set DB_NAME=tutormatch_test and run migrations',
    );

    test(
      'foreign keys and subject seed are enforced',
      () async {
        if (!testDatabaseConfigured) return;
        await _withPool((pool) async {
          final subjectCount = await pool.execute(
            "SELECT COUNT(*) FROM subjects",
          );
          expect(subjectCount.first[0] as int, 16);
          await _expectPgException(
            pool.execute(
              "INSERT INTO match_requests "
              "(from_user_id, to_user_id, subject_id, status, expires_at) "
              "VALUES (999999, 999998, 'sub_missing', 'pending', "
              "CURRENT_TIMESTAMP + INTERVAL '7 days')",
            ),
          );
        });
      },
      skip: testDatabaseConfigured
          ? false
          : 'Set DB_NAME=tutormatch_test and run migrations',
    );
  });
}

Future<void> _withPool(Future<void> Function(Pool<Object?> pool) action) async {
  final env = DotEnv(includePlatformEnvironment: true);
  final envFile = File('.env');
  if (envFile.existsSync()) {
    env.load([envFile.path]);
  }
  final database = DatabasePool(
    DatabaseConfig(
      host: env['TEST_DB_HOST'] ?? env['DB_HOST']!,
      port: int.parse(env['TEST_DB_PORT'] ?? env['DB_PORT'] ?? '5432'),
      database: env['TEST_DB_NAME'] ?? 'tutormatch_test',
      username: env['TEST_DB_USER'] ?? env['DB_USER']!,
      password: env['TEST_DB_PASSWORD'] ?? env['DB_PASSWORD']!,
      sslMode: sslModeFromEnvironment(
        env['TEST_DB_SSLMODE'] ?? env['DB_SSLMODE'],
      ),
    ),
  );
  try {
    await action(database.pool);
  } finally {
    await database.close();
  }
}

Future<void> _deleteTestUsers(Pool<Object?> pool) async {
  await pool.execute(
    "DELETE FROM users WHERE email LIKE 'phase1-%@example.test'",
  );
}

Future<void> _expectPgException(Future<Object?> operation) async {
  try {
    await operation;
    fail('Expected PostgreSQL exception');
  } on PgException {
    return;
  }
}
