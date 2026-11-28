import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';

import '../auth/auth_principal.dart';
import '../profile/profile_rules.dart';
import 'search_engine.dart';
import 'search_models.dart';

class SearchResponse {
  const SearchResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class SearchService {
  SearchService({required Pool<Object?> pool}) : _pool = pool;

  final Pool<Object?> _pool;

  Future<SearchResponse> search({
    required AuthPrincipal principal,
    required String expectedRole,
    required Map<String, String> query,
  }) async {
    if (principal.role != expectedRole) {
      return SearchResponse(
        HttpStatus.forbidden,
        _error(
          'FORBIDDEN',
          expectedRole == 'student'
              ? 'Students search for tutors.'
              : 'Tutors search for students.',
        ),
      );
    }

    final parsed = await _parseCriteria(principal.role, query);
    if (parsed.errors.isNotEmpty) {
      return SearchResponse(HttpStatus.badRequest, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': parsed.errors,
        },
      });
    }

    final viewer = await _loadViewer(principal);
    if (viewer == null) {
      return SearchResponse(
        HttpStatus.unauthorized,
        _error('UNAUTHORIZED', 'Please log in again.'),
      );
    }
    final candidates = await _loadCandidates(
      principal.role == 'student' ? 'tutor' : 'student',
    );
    final blockedUserIds = await _loadBlockedUserIds(principal.userId);
    final page = SearchEngine.search(
      viewer: viewer,
      candidates: candidates,
      criteria: parsed.criteria,
      blockedUserIds: blockedUserIds,
    );
    await _recordSearch(
      principal.userId,
      principal.role,
      parsed.criteria,
      page.total,
    );
    return SearchResponse(200, {
      'query': parsed.criteria.toQueryJson(principal.role),
      'total': page.total,
      'page': page.page,
      'limit': page.limit,
      'results': page.results,
      'relaxedFilters': page.relaxedFilters,
      'suggestions': page.suggestions,
    });
  }

  Future<_ParsedCriteria> _parseCriteria(
    String role,
    Map<String, String> query,
  ) async {
    final errors = <String, String>{};
    final q = (query['q'] ?? '').trim();
    final subjectId = (query['subjectId'] ?? '').trim();
    final level = (query['level'] ?? '').trim();
    final format = (query['format'] ?? '').trim();
    final availabilityRaw = (query['availability'] ?? '').trim();
    final styleRaw = (query['style'] ?? '').trim();
    final goalRaw = (query['goal'] ?? '').trim();
    final sort = (query['sort'] ?? 'score').trim().toLowerCase();

    final normalizedSubject = subjectId.isEmpty ? null : subjectId;
    if (normalizedSubject != null) {
      final subject = await _pool.execute(
        'SELECT id FROM subjects WHERE id = \$1',
        parameters: [normalizedSubject],
      );
      if (subject.isEmpty) {
        errors['subjectId'] = 'Choose a valid subject.';
      }
    }

    final normalizedLevel = level.isEmpty ? null : level;
    if (normalizedLevel != null && !ProfileRules.levels.contains(level)) {
      errors['level'] = 'Choose a valid level.';
    }
    final normalizedFormat = format.isEmpty ? null : format;
    if (normalizedFormat != null &&
        !ProfileRules.formats.contains(normalizedFormat)) {
      errors['format'] = 'Choose a valid format.';
    }

    final allowedSorts = role == 'student'
        ? {'score', 'distance', 'rate'}
        : {'score', 'distance', 'budget'};
    if (!allowedSorts.contains(sort)) {
      errors['sort'] = 'Choose a valid sort order.';
    }

    final availability = _parseAvailability(availabilityRaw);
    if (availability.error != null) {
      errors['availability'] = availability.error!;
    }
    final styleFilter = _parseTags(
      styleRaw,
      ProfileRules.styleTags,
      'style',
      errors,
    );
    final goalFilter = _parseTags(
      goalRaw,
      ProfileRules.goalTags,
      'goal',
      errors,
    );
    final hardMaxRate = role == 'student'
        ? _parseInt(
            query['maxRateCentavos'],
            'maxRateCentavos',
            0,
            10000000,
            errors,
          )
        : null;
    final hardMinBudget = role == 'tutor'
        ? _parseInt(
            query['minBudgetCentavos'],
            'minBudgetCentavos',
            0,
            10000000,
            errors,
          )
        : null;
    final maxDistance = _parseInt(
      query['maxDistanceMeters'],
      'maxDistanceMeters',
      0,
      1000000,
      errors,
    );
    final page = _parseInt(query['page'], 'page', 1, 1000, errors) ?? 1;
    final limit = _parseInt(query['limit'], 'limit', 1, 50, errors) ?? 10;

    return _ParsedCriteria(
      SearchCriteria(
        q: q.length > 120 ? q.substring(0, 120) : q,
        subjectId: normalizedSubject,
        level: normalizedLevel,
        format: normalizedFormat,
        hardMaxRate: hardMaxRate,
        hardMinBudget: hardMinBudget,
        maxDistanceMeters: maxDistance,
        availabilityRaw: availabilityRaw,
        availability: availability.slots,
        styleRaw: styleRaw,
        styleFilter: styleFilter,
        goalRaw: goalRaw,
        goalFilter: goalFilter,
        sort: sort,
        page: page,
        limit: limit,
      ),
      errors,
    );
  }

  Future<SearchProfile?> _loadViewer(AuthPrincipal principal) async {
    final users = await _pool.execute(
      'SELECT id, role, name, status, email_verified_at, last_login_at '
      'FROM users WHERE id = \$1',
      parameters: [principal.userId],
    );
    if (users.isEmpty) return null;
    final user = users.first;
    final profileRows = await _pool.execute(
      'SELECT id, user_id, photo_url, bio, headline, status, gender, school, '
      'grade_level, course, education, experience_years, format, '
      'area_barangay, area_city, rate_centavos, budget_min_centavos, '
      'budget_max_centavos, currency, style_tags, goal_tags, completeness, '
      'onboarding_completed_at, verified_at, response_time_mins, last_active_at '
      'FROM profiles WHERE user_id = \$1',
      parameters: [principal.userId],
    );
    if (profileRows.isEmpty) {
      return SearchProfile(
        id: null,
        userId: principal.userId,
        role: principal.role,
        name: principal.name,
        accountActive: user[3] == 'active',
        emailVerified: user[4] != null,
        lastActiveAt: user[5] as DateTime?,
      );
    }
    final row = profileRows.first;
    final profileId = row[0] as int;
    return _profileFromRow(
      row,
      userId: principal.userId,
      role: principal.role,
      name: principal.name,
      accountActive: user[3] == 'active',
      emailVerified: user[4] != null,
      lastLoginAt: user[5] as DateTime?,
      subjects: await _loadSubjectsForProfile(profileId),
      availability: await _loadAvailabilityForProfile(profileId),
    );
  }

  Future<List<SearchProfile>> _loadCandidates(String role) async {
    final rows = await _pool.execute(
      'SELECT p.id, p.user_id, p.photo_url, p.bio, p.headline, p.status, '
      'p.gender, p.school, p.grade_level, p.course, p.education, '
      'p.experience_years, p.format, p.area_barangay, p.area_city, '
      'p.rate_centavos, p.budget_min_centavos, p.budget_max_centavos, '
      'p.currency, p.style_tags, p.goal_tags, p.completeness, '
      'p.onboarding_completed_at, p.verified_at, p.response_time_mins, '
      'p.last_active_at, u.role, u.name, u.status, u.email_verified_at, '
      'u.last_login_at '
      'FROM profiles p JOIN users u ON u.id = p.user_id '
      'WHERE u.role = \$1 AND u.status = \'active\' '
      'AND u.email_verified_at IS NOT NULL '
      'AND p.onboarding_completed_at IS NOT NULL ORDER BY p.id',
      parameters: [role],
    );
    if (rows.isEmpty) return [];

    final subjectRows = await _pool.execute(
      'SELECT ps.profile_id, ps.subject_id, s.name, s.category, ps.level '
      'FROM profile_subjects ps JOIN subjects s ON s.id = ps.subject_id '
      'JOIN profiles p ON p.id = ps.profile_id '
      'JOIN users u ON u.id = p.user_id '
      'WHERE u.role = \$1 AND u.status = \'active\' '
      'AND u.email_verified_at IS NOT NULL '
      'AND p.onboarding_completed_at IS NOT NULL '
      'ORDER BY ps.profile_id, s.category, s.name, ps.level',
      parameters: [role],
    );
    final availabilityRows = await _pool.execute(
      'SELECT a.profile_id, a.day_of_week, '
      'to_char(a.start_time, \'HH24:MI\'), '
      'to_char(a.end_time, \'HH24:MI\') '
      'FROM availability_slots a JOIN profiles p ON p.id = a.profile_id '
      'JOIN users u ON u.id = p.user_id '
      'WHERE u.role = \$1 AND u.status = \'active\' '
      'AND u.email_verified_at IS NOT NULL '
      'AND p.onboarding_completed_at IS NOT NULL '
      'ORDER BY a.profile_id, a.day_of_week, a.start_time',
      parameters: [role],
    );
    final subjectsByProfile = <int, List<SearchSubject>>{};
    for (final row in subjectRows) {
      subjectsByProfile
          .putIfAbsent(row[0] as int, () => [])
          .add(
            SearchSubject(
              id: row[1] as String,
              name: row[2] as String,
              category: row[3] as String,
              level: row[4] as String,
            ),
          );
    }
    final availabilityByProfile = <int, List<SearchSlot>>{};
    for (final row in availabilityRows) {
      final dayNumber = row[1] as int;
      if (dayNumber < 1 || dayNumber > ProfileRules.days.length) continue;
      availabilityByProfile
          .putIfAbsent(row[0] as int, () => [])
          .add(
            SearchSlot(
              day: ProfileRules.days[dayNumber - 1],
              start: row[2] as String,
              end: row[3] as String,
            ),
          );
    }
    return [
      for (final row in rows)
        _profileFromRow(
          row,
          userId: row[1] as int,
          role: row[26] as String,
          name: row[27] as String,
          accountActive: row[28] == 'active',
          emailVerified: row[29] != null,
          lastLoginAt: row[30] as DateTime?,
          subjects: subjectsByProfile[row[0] as int] ?? const [],
          availability: availabilityByProfile[row[0] as int] ?? const [],
        ),
    ];
  }

  Future<List<SearchSubject>> _loadSubjectsForProfile(int profileId) async {
    final rows = await _pool.execute(
      'SELECT ps.subject_id, s.name, s.category, ps.level '
      'FROM profile_subjects ps JOIN subjects s ON s.id = ps.subject_id '
      'WHERE ps.profile_id = \$1 ORDER BY s.category, s.name, ps.level',
      parameters: [profileId],
    );
    return [
      for (final row in rows)
        SearchSubject(
          id: row[0] as String,
          name: row[1] as String,
          category: row[2] as String,
          level: row[3] as String,
        ),
    ];
  }

  Future<List<SearchSlot>> _loadAvailabilityForProfile(int profileId) async {
    final rows = await _pool.execute(
      'SELECT day_of_week, to_char(start_time, \'HH24:MI\'), '
      'to_char(end_time, \'HH24:MI\') FROM availability_slots '
      'WHERE profile_id = \$1 ORDER BY day_of_week, start_time',
      parameters: [profileId],
    );
    return [
      for (final row in rows)
        if (row[0] is int &&
            (row[0] as int) >= 1 &&
            (row[0] as int) <= ProfileRules.days.length)
          SearchSlot(
            day: ProfileRules.days[(row[0] as int) - 1],
            start: row[1] as String,
            end: row[2] as String,
          ),
    ];
  }

  SearchProfile _profileFromRow(
    ResultRow row, {
    required int userId,
    required String role,
    required String name,
    required bool accountActive,
    required bool emailVerified,
    required DateTime? lastLoginAt,
    required List<SearchSubject> subjects,
    required List<SearchSlot> availability,
  }) {
    return SearchProfile(
      id: row[0] as int?,
      userId: userId,
      role: role,
      name: name,
      photoUrl: row[2] as String?,
      bio: row[3] as String?,
      headline: row[4] as String?,
      status: row[5] as String?,
      gender: row[6] as String?,
      school: row[7] as String?,
      gradeLevel: row[8] as String?,
      course: row[9] as String?,
      education: row[10] as String?,
      experienceYears: row[11] as int?,
      format: row[12] as String?,
      areaBarangay: row[13] as String?,
      areaCity: row[14] as String?,
      rateCentavos: row[15] as int?,
      budgetMinCentavos: row[16] as int?,
      budgetMaxCentavos: row[17] as int?,
      currency: row[18] as String? ?? 'PHP',
      styleTags: _stringList(row[19]),
      goalTags: _stringList(row[20]),
      completeness: row[21] as int? ?? 0,
      onboardingCompleted: row[22] != null,
      accountActive: accountActive,
      emailVerified: emailVerified,
      verified: row[23] != null,
      responseTimeMins: row[24] as int?,
      lastActiveAt: row[25] as DateTime? ?? lastLoginAt,
      subjects: subjects,
      availability: availability,
    );
  }

  Future<Set<int>> _loadBlockedUserIds(int userId) async {
    final rows = await _pool.execute(
      'SELECT blocked_id FROM blocks WHERE blocker_id = \$1 '
      'UNION SELECT blocker_id FROM blocks WHERE blocked_id = \$1',
      parameters: [userId],
    );
    return rows.map((row) => row[0] as int).toSet();
  }

  Future<void> _recordSearch(
    int userId,
    String role,
    SearchCriteria criteria,
    int resultCount,
  ) async {
    final payload = jsonEncode({
      'role': role,
      'subjectId': criteria.subjectId,
      'level': criteria.level,
      'format': criteria.format,
      'filters': {
        'maxRateCentavos': criteria.hardMaxRate,
        'minBudgetCentavos': criteria.hardMinBudget,
        'availability': criteria.availabilityRaw.isEmpty
            ? null
            : criteria.availabilityRaw,
        'maxDistanceMeters': criteria.maxDistanceMeters,
      },
      'resultCount': resultCount,
    });
    try {
      await _pool.execute(
        'INSERT INTO analytics_events (user_id, name, payload) '
        'VALUES (\$1, \$2, \$3::jsonb)',
        parameters: [userId, 'search_submitted', payload],
      );
    } on PgException catch (error) {
      stderr.writeln('Search analytics insert failed: $error');
    }
  }

  static List<String> _stringList(Object? value) {
    if (value is List) {
      return value.whereType<String>().toList();
    }
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded.whereType<String>().toList();
      } on FormatException {
        return [];
      }
    }
    return [];
  }

  static List<String> _parseTags(
    String raw,
    Set<String> allowed,
    String field,
    Map<String, String> errors,
  ) {
    if (raw.isEmpty) return [];
    final result = <String>[];
    for (final token in raw.split(',')) {
      final tag = token.trim();
      if (tag.isEmpty) continue;
      if (!allowed.contains(tag)) {
        errors[field] = 'Choose valid tags.';
        return [];
      }
      if (!result.contains(tag)) result.add(tag);
    }
    return result;
  }

  static int? _parseInt(
    String? raw,
    String field,
    int minimum,
    int maximum,
    Map<String, String> errors,
  ) {
    if (raw == null || raw.trim().isEmpty) return null;
    final value = int.tryParse(raw.trim());
    if (value == null) {
      errors[field] = 'Enter a whole number.';
      return null;
    }
    if (value < minimum) {
      errors[field] = 'Enter a value of at least $minimum.';
      return null;
    }
    if (value > maximum) {
      errors[field] = 'Enter a value no higher than $maximum.';
      return null;
    }
    return value;
  }

  static _ParsedAvailability _parseAvailability(String raw) {
    if (raw.isEmpty) return const _ParsedAvailability([]);
    final result = <SearchSlot>[];
    for (final source in raw.split(',')) {
      final token = source.trim().toLowerCase();
      if (token.isEmpty) continue;
      final category = SearchEngine.availabilityFilters[token];
      if (category != null) {
        result.addAll(category);
        continue;
      }
      final match = RegExp(
        r'^([a-z]{3}):(\d{1,2}:\d{2})-(\d{1,2}:\d{2})$',
      ).firstMatch(token);
      if (match == null) {
        return const _ParsedAvailability(
          [],
          error: 'Choose valid availability.',
        );
      }
      final day = match.group(1)!;
      final start = match.group(2)!;
      final end = match.group(3)!;
      final startMinutes = _toMinutes(start);
      final endMinutes = _toMinutes(end);
      if (!ProfileRules.days.contains(day) ||
          startMinutes == null ||
          endMinutes == null ||
          startMinutes >= endMinutes) {
        return const _ParsedAvailability(
          [],
          error: 'Choose valid availability.',
        );
      }
      result.add(SearchSlot(day: day, start: start, end: end));
    }
    return _ParsedAvailability(result);
  }

  static int? _toMinutes(String value) {
    if (value == '24:00') return 24 * 60;
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 24 || minute > 59 || (hour == 24 && minute != 0)) return null;
    return hour * 60 + minute;
  }

  static Map<String, Object?> _error(String code, String message) => {
    'error': {'code': code, 'message': message},
  };
}

class _ParsedAvailability {
  const _ParsedAvailability(this.slots, {this.error});

  final List<SearchSlot> slots;
  final String? error;
}

class _ParsedCriteria {
  const _ParsedCriteria(this.criteria, this.errors);

  final SearchCriteria criteria;
  final Map<String, String> errors;
}
