import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

class MigrationFile {
  const MigrationFile({
    required this.version,
    required this.name,
    required this.sql,
  });

  final int version;
  final String name;
  final String sql;

  String get checksum => sha256.convert(utf8.encode(sql)).toString();
}

class AppliedMigration {
  const AppliedMigration({
    required this.version,
    required this.name,
    required this.checksum,
  });

  final int version;
  final String name;
  final String checksum;
}

List<MigrationFile> loadMigrations(Directory directory) {
  final files =
      directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

  final migrations = <MigrationFile>[];
  for (final file in files) {
    final baseName = file.uri.pathSegments.last;
    final match = RegExp(r'^(\d+)_(.+)\.sql$').firstMatch(baseName);
    if (match == null) {
      throw FormatException('Invalid migration filename: $baseName');
    }
    migrations.add(
      MigrationFile(
        version: int.parse(match.group(1)!),
        name: baseName,
        sql: file.readAsStringSync(),
      ),
    );
  }
  return migrations;
}

Future<void> ensureMigrationTable(Session session) async {
  await session.execute('''
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version INTEGER PRIMARY KEY,
      name TEXT NOT NULL,
      checksum CHAR(64) NOT NULL,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
    )
    ''');
}

void verifyMigrationChecksum(
  MigrationFile migration,
  AppliedMigration? applied,
) {
  if (applied != null && applied.checksum != migration.checksum) {
    throw StateError(
      'Checksum mismatch for migration ${migration.name}: '
      'database=${applied.checksum} file=${migration.checksum}',
    );
  }
}
