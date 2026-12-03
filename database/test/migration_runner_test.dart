import 'dart:io';

import 'package:test/test.dart';

import '../lib/migration_runner.dart';

void main() {
  test('migration files are ordered by numeric filename prefix', () {
    final directory = Directory.systemTemp.createTempSync(
      'tutormatch_migrations',
    );
    addTearDown(() => directory.deleteSync(recursive: true));

    File(
      '${directory.path}${Platform.pathSeparator}002_subject_seed.sql',
    ).writeAsStringSync('SELECT 2');
    File(
      '${directory.path}${Platform.pathSeparator}001_initial_schema.sql',
    ).writeAsStringSync('SELECT 1');
    File(
      '${directory.path}${Platform.pathSeparator}README.txt',
    ).writeAsStringSync('ignored');

    final migrations = loadMigrations(directory);
    expect(migrations.map((migration) => migration.version), [1, 2]);
  });

  test('second load has stable checksums', () {
    final directory = Directory.systemTemp.createTempSync(
      'tutormatch_checksum',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}${Platform.pathSeparator}001_test.sql');
    file.writeAsStringSync('SELECT 1');

    final first = loadMigrations(directory).single.checksum;
    final second = loadMigrations(directory).single.checksum;
    expect(first, second);
  });

  test('changed applied migration checksum is rejected', () {
    final migration = MigrationFile(
      version: 1,
      name: '001_test.sql',
      sql: 'SELECT 2',
    );
    final applied = AppliedMigration(
      version: 1,
      name: '001_test.sql',
      checksum: 'old-checksum',
    );

    expect(() => verifyMigrationChecksum(migration, applied), throwsStateError);
  });
}
