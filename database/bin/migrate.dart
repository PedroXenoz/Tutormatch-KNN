import 'dart:io';

import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';

import '../lib/db.dart';
import '../lib/migration_runner.dart';

Future<void> main(List<String> args) async {
  final databaseRoot = Directory.fromUri(Platform.script.resolve('../'));
  final env = DotEnv(includePlatformEnvironment: true);
  final envFile = File('${databaseRoot.path}${Platform.pathSeparator}.env');
  if (envFile.existsSync()) {
    env.load([envFile.path]);
  }

  final required = <String>[
    'DB_HOST',
    'DB_PORT',
    'DB_NAME',
    'MIGRATE_DB_PASSWORD',
  ];
  for (final key in required) {
    if (env[key] == null || env[key]!.isEmpty) {
      throw StateError('Missing $key in database/.env or platform environment');
    }
  }

  var databaseName = env['DB_NAME']!;
  final dbIndex = args.indexOf('--db');
  if (dbIndex >= 0) {
    if (dbIndex + 1 >= args.length) {
      throw ArgumentError('--db requires a database name');
    }
    databaseName = args[dbIndex + 1];
  }
  if (databaseName != 'tutormatch' && databaseName != 'tutormatch_test') {
    throw ArgumentError.value(
      databaseName,
      '--db',
      'Only tutormatch or tutormatch_test is allowed',
    );
  }

  final config = DatabaseConfig(
    host: env['DB_HOST']!,
    port: int.parse(env['DB_PORT']!),
    database: databaseName,
    username: env['MIGRATE_DB_USER'] ?? 'postgres',
    password: env['MIGRATE_DB_PASSWORD']!,
    sslMode: sslModeFromEnvironment(env['DB_SSLMODE']),
  );
  final database = DatabasePool(config);

  try {
    await database.pool.runTx((session) async {
      await ensureMigrationTable(session);
      await session.execute("SET LOCAL TIME ZONE 'UTC'");
      final migrations = loadMigrations(
        Directory('${databaseRoot.path}${Platform.pathSeparator}migrations'),
      );

      final applied = await session.execute(
        'SELECT version, name, checksum FROM schema_migrations '
        'ORDER BY version',
      );
      final appliedByVersion = <int, AppliedMigration>{};
      for (final row in applied) {
        final version = row[0] as int;
        final name = row[1] as String;
        final checksum = row[2] as String;
        appliedByVersion[version] = AppliedMigration(
          version: version,
          name: name,
          checksum: checksum,
        );
      }

      var appliedCount = 0;
      for (final migration in migrations) {
        final existing = appliedByVersion[migration.version];
        if (existing != null) {
          verifyMigrationChecksum(migration, existing);
          stdout.writeln(
            'SKIP ${migration.name} (version ${migration.version})',
          );
          continue;
        }

        await session.execute(migration.sql, queryMode: QueryMode.simple);
        await session.execute(
          'INSERT INTO schema_migrations '
          '(version, name, checksum) VALUES (\$1, \$2, \$3)',
          parameters: [migration.version, migration.name, migration.checksum],
        );
        appliedCount++;
        stdout.writeln(
          'APPLY ${migration.name} (version ${migration.version})',
        );
      }

      if (appliedCount == 0) {
        stdout.writeln('No pending migrations.');
      }
    });
  } finally {
    await database.close();
  }
}
