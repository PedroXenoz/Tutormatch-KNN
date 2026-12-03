import 'dart:convert';
import 'dart:io';

import 'package:dotenv/dotenv.dart';

import '../lib/auth/password_hasher.dart';
import '../lib/db.dart';

const _demoPassword = 'demo1234';
const _subjectAliases = {'sub_math': 'sub_mathematics'};
const _styleAliases = {'hands_on': 'practice', 'project_based': 'real_world'};
const _goalAliases = {'portfolio': 'skill_building'};
const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

Future<void> main(List<String> args) async {
  final reset = args.contains('--reset');
  final unexpected = args.where((argument) => argument != '--reset').toList();
  if (unexpected.isNotEmpty) {
    throw ArgumentError('Unknown argument: ${unexpected.first}');
  }

  final environment = _loadEnvironment();
  final config = databaseConfigFromEnvironment(environment);
  final database = DatabasePool(config);
  try {
    final seedFile = File(
      '${Directory.current.parent.path}${Platform.pathSeparator}reference'
      '${Platform.pathSeparator}TutorMatch_Referrence-master'
      '${Platform.pathSeparator}mock${Platform.pathSeparator}seed.json',
    );
    if (!await seedFile.exists()) {
      throw FileSystemException(
        'Demo seed fixture was not found',
        seedFile.path,
      );
    }
    final seed = jsonDecode(await seedFile.readAsString()) as Map;
    final users = (seed['users'] as List).cast<Map>();
    final profiles = (seed['profiles'] as List).cast<Map>();
    final availability = (seed['availability'] as List).cast<Map>();
    final userByFixtureId = <String, int>{};
    final profileIdByFixtureId = <String, int>{};
    const hasher = PasswordHasher();

    await database.pool.runTx((session) async {
      if (reset) {
        await session.execute(
          "DELETE FROM users WHERE email LIKE \$1 AND email <> \$2",
          parameters: ['%@example.test', 'test1@example.test'],
        );
      }

      for (final subject in (seed['subjects'] as List).cast<Map>()) {
        final id = _subjectAliases[subject['id']] ?? subject['id'] as String;
        await session.execute(
          'INSERT INTO subjects (id, name, category) VALUES (\$1, \$2, \$3) '
          'ON CONFLICT (id) DO NOTHING',
          parameters: [id, subject['name'], subject['category']],
        );
      }

      for (final user in users) {
        final email = (user['email'] as String).trim().toLowerCase();
        if (!email.endsWith('@example.test')) {
          throw FormatException('Refusing to seed non-demo email: $email');
        }
        final role = user['role'] as String;
        if (role != 'student' && role != 'tutor') {
          throw FormatException('Unsupported demo role: $role');
        }
        final passwordHash = hasher.hash(_demoPassword);
        final rows = await session.execute(
          'INSERT INTO users '
          '(role, name, email, password_hash, email_verified_at, status) '
          'VALUES (\$1, \$2, \$3, \$4, CURRENT_TIMESTAMP, \'active\') '
          'ON CONFLICT (email) DO UPDATE SET role = EXCLUDED.role, '
          'name = EXCLUDED.name, password_hash = EXCLUDED.password_hash, '
          'email_verified_at = COALESCE(users.email_verified_at, '
          'CURRENT_TIMESTAMP), status = \'active\', failed_attempts = 0, '
          'locked_until = NULL RETURNING id',
          parameters: [role, user['name'], email, passwordHash],
        );
        userByFixtureId[user['id'] as String] = rows.first[0] as int;
      }

      for (final profile in profiles) {
        final fixtureUserId = profile['userId'] as String;
        final userId = userByFixtureId[fixtureUserId];
        if (userId == null) {
          throw FormatException('Profile has no seeded user: $fixtureUserId');
        }
        final area = profile['area'] as Map? ?? const {};
        final styles = (profile['styleTags'] as List? ?? const [])
            .map((tag) => _styleAliases[tag] ?? tag)
            .toList();
        final goals = (profile['goalTags'] as List? ?? const [])
            .map((tag) => _goalAliases[tag] ?? tag)
            .toList();
        final role = profile['role'] as String;
        final profileRows = await session.execute(
          'INSERT INTO profiles '
          '(photo_url, bio, birthdate, headline, status, format, '
          'area_barangay, area_city, rate_centavos, budget_min_centavos, '
          'budget_max_centavos, currency, style_tags, goal_tags, completeness, '
          'onboarding_step, onboarding_completed_at, verified_at, '
          'response_time_mins, last_active_at, user_id) '
          'VALUES (\$1, \$2, \$3::date, \$4, \$5, \$6, \$7, \$8, \$9, \$10, '
          '\$11, \$12, \$13::jsonb, \$14::jsonb, \$15, 7, CURRENT_TIMESTAMP, '
          '\$16, \$17, \$18, \$19) '
          'ON CONFLICT (user_id) DO UPDATE SET photo_url = EXCLUDED.photo_url, '
          'bio = EXCLUDED.bio, birthdate = EXCLUDED.birthdate, '
          'headline = EXCLUDED.headline, status = EXCLUDED.status, '
          'format = EXCLUDED.format, area_barangay = EXCLUDED.area_barangay, '
          'area_city = EXCLUDED.area_city, rate_centavos = EXCLUDED.rate_centavos, '
          'budget_min_centavos = EXCLUDED.budget_min_centavos, '
          'budget_max_centavos = EXCLUDED.budget_max_centavos, '
          'currency = EXCLUDED.currency, style_tags = EXCLUDED.style_tags, '
          'goal_tags = EXCLUDED.goal_tags, completeness = EXCLUDED.completeness, '
          'onboarding_step = 7, onboarding_completed_at = CURRENT_TIMESTAMP, '
          'verified_at = EXCLUDED.verified_at, '
          'response_time_mins = EXCLUDED.response_time_mins, '
          'last_active_at = EXCLUDED.last_active_at, '
          'updated_at = CURRENT_TIMESTAMP RETURNING id',
          parameters: [
            profile['photoUrl'],
            profile['bio'],
            profile['birthdate'],
            profile['headline'],
            profile['status'] ?? 'active',
            profile['format'],
            area['barangay'],
            area['city'] ?? 'Cabadbaran City',
            role == 'tutor' ? profile['rateCentavos'] : null,
            role == 'student' ? profile['budgetMinCentavos'] : null,
            role == 'student' ? profile['budgetMaxCentavos'] : null,
            profile['currency'] ?? 'PHP',
            jsonEncode(styles),
            jsonEncode(goals),
            profile['completeness'] ?? 0,
            profile['verified'] == true ? DateTime.now().toUtc() : null,
            profile['responseTimeMins'],
            _parseUtc(profile['lastActiveAt']),
            userId,
          ],
        );
        final profileId = profileRows.first[0] as int;
        profileIdByFixtureId[profile['id'] as String] = profileId;

        await session.execute(
          'DELETE FROM profile_subjects WHERE profile_id = \$1',
          parameters: [profileId],
        );
        await session.execute(
          'DELETE FROM availability_slots WHERE profile_id = \$1',
          parameters: [profileId],
        );
        final kind = role == 'tutor' ? 'teach' : 'need';
        for (final subject in (profile['subjects'] as List).cast<Map>()) {
          final subjectId =
              _subjectAliases[subject['id']] ?? subject['id'] as String;
          await session.execute(
            'INSERT INTO profile_subjects '
            '(profile_id, subject_id, level, kind) VALUES (\$1, \$2, \$3, \$4) '
            'ON CONFLICT (profile_id, subject_id, kind, level) DO NOTHING',
            parameters: [profileId, subjectId, subject['level'], kind],
          );
        }
      }

      for (final slot in availability) {
        final profileId = profileIdByFixtureId[slot['profileId'] as String];
        if (profileId == null) {
          throw FormatException(
            'Availability has no seeded profile: ${slot['profileId']}',
          );
        }
        final day = (slot['day'] as String).toLowerCase();
        final dayIndex = _days.indexOf(day);
        if (dayIndex < 0) continue;
        await session.execute(
          'INSERT INTO availability_slots '
          '(profile_id, day_of_week, start_time, end_time, timezone) '
          'VALUES (\$1, \$2, \$3::time, \$4::time, \'Asia/Manila\') '
          'ON CONFLICT (profile_id, day_of_week, start_time, end_time) '
          'DO NOTHING',
          parameters: [profileId, dayIndex + 1, slot['start'], slot['end']],
        );
      }
    });

    stdout.writeln(
      'Seeded ${users.length} demo accounts and ${profiles.length} profiles.',
    );
  } finally {
    await database.close();
  }
}

DateTime? _parseUtc(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.parse(value).toUtc();
}

Map<String, String> _loadEnvironment() {
  final environment = DotEnv(includePlatformEnvironment: true);
  final file = File('.env');
  if (file.existsSync()) environment.load([file.path]);
  environment.addAll(Platform.environment);
  return {
    for (final key in [
      'DB_HOST',
      'DB_PORT',
      'DB_NAME',
      'DB_USER',
      'DB_PASSWORD',
      'DB_SSLMODE',
    ])
      if (environment[key] != null) key: environment[key]!,
  };
}
