import 'dart:convert';

import 'package:postgres/postgres.dart';

import 'analytics_rules.dart';

class AnalyticsResponse {
  const AnalyticsResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class AnalyticsService {
  AnalyticsService({required Pool<Object?> pool, DateTime Function()? clock})
    : _pool = pool,
      _clock = clock ?? (() => DateTime.now().toUtc());

  final Pool<Object?> _pool;
  final DateTime Function() _clock;

  Future<AnalyticsResponse> trackEvent({
    required int userId,
    required Map<String, Object?> body,
  }) async {
    final name = (body['name']?.toString() ?? '').trim().toLowerCase();
    if (!analyticsEventNames.contains(name)) {
      return _validation({'name': 'Choose a valid event name.'});
    }
    final rawPayload = body['payload'];
    if (rawPayload != null && rawPayload is! Map) {
      return _validation({'payload': 'Payload must be an object.'});
    }
    final payload = rawPayload == null
        ? <String, Object?>{}
        : Map<String, Object?>.from(rawPayload as Map);
    final cleaned = cleanAnalyticsPayload(payload) as Map<String, Object?>;
    final encoded = jsonEncode(cleaned);
    if (utf8.encode(encoded).length > analyticsPayloadMaxBytes) {
      return _validation({'payload': 'Payload is too large.'});
    }
    await _pool.execute(
      'INSERT INTO analytics_events (user_id, name, payload, created_at) '
      'VALUES (\$1, \$2, \$3::jsonb, \$4)',
      parameters: [userId, name, encoded, _clock().toUtc()],
    );
    return const AnalyticsResponse(204, {});
  }

  Future<AnalyticsResponse> summary({required int userId}) async {
    final users = await _pool.execute(
      'SELECT role FROM users WHERE id = \$1 AND status = \'active\'',
      parameters: [userId],
    );
    if (users.isEmpty || users.first[0] != 'admin') {
      return _error(403, 'FORBIDDEN', 'Admin access is required.');
    }

    final userRows = await _pool.execute(
      'SELECT role, COUNT(*) FROM users WHERE status = \'active\' GROUP BY role',
    );
    final requestRows = await _pool.execute(
      'SELECT status, COUNT(*) FROM match_requests GROUP BY status',
    );
    final sessionRows = await _pool.execute(
      'SELECT status, COUNT(*) FROM session_proposals GROUP BY status',
    );
    final reportRows = await _pool.execute(
      'SELECT status, COUNT(*) FROM reports GROUP BY status',
    );
    final eventRows = await _pool.execute(
      'SELECT name, COUNT(*) FROM analytics_events WHERE created_at >= \$1 '
      'GROUP BY name ORDER BY COUNT(*) DESC, name ASC',
      parameters: [_clock().toUtc().subtract(const Duration(days: 30))],
    );
    final messages = await _pool.execute('SELECT COUNT(*) FROM messages');
    final userCounts = _countsByName(userRows);
    final requestCounts = _countsByName(requestRows);
    final sessionCounts = _countsByName(sessionRows);
    final reportCounts = _countsByName(reportRows);
    final eventCounts = _countsByName(eventRows);
    final totalRequests = _sum(requestCounts);
    final totalSessions = _sum(sessionCounts);
    final totalReports = _sum(reportCounts);
    final completedSessions = sessionCounts['completed'] ?? 0;
    final acceptedRequests = requestCounts['accepted'] ?? 0;

    return AnalyticsResponse(200, {
      'generatedAt': _clock().toUtc().toIso8601String(),
      'users': userCounts,
      'requests': {
        'byStatus': requestCounts,
        'total': totalRequests,
        'acceptanceRate': _rate(acceptedRequests, totalRequests),
      },
      'sessions': {
        'byStatus': sessionCounts,
        'total': totalSessions,
        'completionRate': _rate(completedSessions, totalSessions),
      },
      'reports': {'byStatus': reportCounts, 'total': totalReports},
      'messages': {'total': messages.first[0]},
      'analyticsEventsLast30Days': eventCounts,
    });
  }

  static Map<String, int> _countsByName(Result rows) => {
    for (final row in rows) row[0] as String: row[1] as int,
  };

  static int _sum(Map<String, int> values) =>
      values.values.fold(0, (total, value) => total + value);

  static double _rate(int numerator, int denominator) => denominator == 0
      ? 0
      : double.parse((numerator / denominator).toStringAsFixed(4));

  static AnalyticsResponse _validation(Map<String, String> fields) =>
      AnalyticsResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });

  static AnalyticsResponse _error(int status, String code, String message) =>
      AnalyticsResponse(status, {
        'error': {'code': code, 'message': message},
      });
}
