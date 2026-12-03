import 'dart:convert';
import 'dart:io';

import 'package:backend/analytics/analytics_service.dart';
import 'package:backend/auth/auth_principal.dart';
import 'package:backend/db.dart';
import 'package:backend/interactions/interaction_service.dart';
import 'package:backend/profile/avatar_storage.dart';
import 'package:backend/profile/profile_service.dart';
import 'package:backend/safety/safety_service.dart';
import 'package:backend/search/search_service.dart';
import 'package:backend/sessions/session_service.dart';
import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

late Pool<Object?> _pool;
late InteractionService _interactions;
late SessionService _sessions;
late SafetyService _safety;
late AnalyticsService _analytics;
var _emailSequence = 0;
var _clock = DateTime.utc(2026, 1, 1, 12);
final _createdEmails = <String>[];
var _testEmailStart = 0;

void main() {
  setUpAll(() async {
    final env = DotEnv(includePlatformEnvironment: true);
    final envFile = File('.env');
    if (envFile.existsSync()) env.load([envFile.path]);
    if (env['TEST_DB_NAME'] != 'tutormatch_test') {
      throw StateError('Phase 4b tests require TEST_DB_NAME=tutormatch_test.');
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
    _testEmailStart = _createdEmails.length;
    _clock = DateTime.utc(2026, 1, 1, 12);
    _interactions = InteractionService(pool: _pool, clock: () => _clock);
    _sessions = SessionService(pool: _pool, clock: () => _clock);
    _safety = SafetyService(pool: _pool, clock: () => _clock);
    _analytics = AnalyticsService(pool: _pool, clock: () => _clock);
  });

  tearDown(() async {
    final emails = _createdEmails.skip(_testEmailStart).toList();
    for (final email in emails) {
      await _pool.execute(
        'DELETE FROM users WHERE email = \$1',
        parameters: [email],
      );
    }
    _createdEmails.removeRange(_testEmailStart, _createdEmails.length);
  });

  tearDownAll(() async {
    for (final email in _createdEmails) {
      await _pool.execute(
        'DELETE FROM users WHERE email = \$1',
        parameters: [email],
      );
    }
    await _pool.close();
  });

  test(
    'session proposals require an accepted participant conversation',
    () async {
      final pair = await _createPair();
      final unavailable = await _sessions.create(
        userId: pair.studentId,
        body: _proposalBody(999999),
      );
      expect(unavailable.statusCode, 404);

      final request = await _sendRequest(pair.studentId, pair.tutorId);
      expect(request.statusCode, 201);
      expect(await _conversationCount(_requestId(request)), 0);

      final requestId = _requestId(request);
      final accepted = await _interactions.updateRequest(
        userId: pair.tutorId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: const {'action': 'accept'},
      );
      final conversationId = accepted.body['conversationId']! as int;
      final invalid = await _sessions.create(
        userId: pair.studentId,
        body: {..._proposalBody(conversationId), 'durationMins': 45},
      );
      expect(invalid.statusCode, 400);

      final created = await _sessions.create(
        userId: pair.studentId,
        body: _proposalBody(conversationId),
      );
      expect(created.statusCode, 201);
      expect(_session(created)['status'], 'proposed');
      expect(
        (await _sessions.create(
          userId: pair.tutorId,
          body: _proposalBody(conversationId),
        )).statusCode,
        409,
      );

      final listed = await _sessions.list(
        userId: pair.tutorId,
        query: const {'from': '2026-01-03', 'to': '2026-01-03'},
      );
      expect(listed.statusCode, 200);
      expect(listed.body['sessions'], hasLength(1));
      expect(
        (listed.body['sessions']! as List<Object?>).single!
            as Map<String, Object?>,
        containsPair('otherUser', isA<Map<String, Object?>>()),
      );
    },
  );

  test('session actions enforce actor roles and transition states', () async {
    final pair = await _createPair();
    final conversationId = await _acceptedConversation(pair);
    final created = await _sessions.create(
      userId: pair.studentId,
      body: _proposalBody(conversationId),
    );
    final sessionId = _sessionId(created);

    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: sessionId,
        body: const {'action': 'accept'},
      )).statusCode,
      403,
    );
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: sessionId,
        body: const {'action': 'decline'},
      )).statusCode,
      403,
    );
    expect(
      (await _sessions.update(
        userId: await _createUser('student'),
        sessionId: sessionId,
        body: const {'action': 'accept'},
      )).statusCode,
      404,
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: sessionId,
        body: const {'action': 'accept'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: sessionId,
        body: const {'action': 'accept'},
      )).statusCode,
      409,
    );
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: sessionId,
        body: {'action': 'reschedule', 'startsAt': '2026-01-04T13:00:00'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: sessionId,
        body: {'action': 'reschedule', 'startsAt': '2026-01-05T13:00:00'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: sessionId,
        body: const {'action': 'accept'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: sessionId,
        body: const {'action': 'complete'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: sessionId,
        body: const {'action': 'cancel'},
      )).statusCode,
      409,
    );
    expect(await _systemMessageCount(conversationId), greaterThanOrEqualTo(6));
    expect(await _sessionNotificationCount(pair.studentId), greaterThan(0));
    expect(await _sessionNotificationCount(pair.tutorId), greaterThan(0));
    expect(await _analyticsCount(pair.studentId, 'session_proposed'), 1);
    expect(await _analyticsCount(pair.tutorId, 'session_accepted'), 2);
    expect(await _analyticsCount(pair.studentId, 'session_rescheduled'), 1);
    expect(await _analyticsCount(pair.tutorId, 'session_rescheduled'), 1);
    expect(await _analyticsCount(pair.studentId, 'session_completed'), 1);
  });

  test('session decline and cancellation obey proposal-state rules', () async {
    final pair = await _createPair();
    final conversationId = await _acceptedConversation(pair);
    final declined = await _sessions.create(
      userId: pair.studentId,
      body: _proposalBody(conversationId),
    );
    final declinedId = _sessionId(declined);
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: declinedId,
        body: const {'action': 'complete'},
      )).statusCode,
      409,
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: declinedId,
        body: const {'action': 'decline'},
      )).statusCode,
      200,
    );
    expect(
      (await _sessions.update(
        userId: pair.studentId,
        sessionId: declinedId,
        body: const {'action': 'cancel'},
      )).statusCode,
      409,
    );

    final cancelled = await _sessions.create(
      userId: pair.studentId,
      body: _proposalBody(conversationId),
    );
    expect(
      (await _sessions.update(
        userId: pair.tutorId,
        sessionId: _sessionId(cancelled),
        body: const {'action': 'cancel'},
      )).statusCode,
      200,
    );
  });

  test(
    'reports validate targets, reasons, and details and allow repeats',
    () async {
      final pair = await _createPair();
      expect(
        (await _safety.createReport(
          userId: pair.studentId,
          body: {'reportedUserId': pair.studentId, 'reason': 'spam'},
        )).statusCode,
        400,
      );
      expect(
        (await _safety.createReport(
          userId: pair.studentId,
          body: {'reportedUserId': 999999, 'reason': 'spam'},
        )).statusCode,
        404,
      );
      expect(
        (await _safety.createReport(
          userId: pair.studentId,
          body: {'reportedUserId': pair.tutorId, 'reason': 'invalid'},
        )).statusCode,
        400,
      );
      expect(
        (await _safety.createReport(
          userId: pair.studentId,
          body: {
            'reportedUserId': pair.tutorId,
            'reason': 'other',
            'details': List.filled(1001, 'x').join(),
          },
        )).statusCode,
        400,
      );

      final conversationId = await _acceptedConversation(pair);
      final otherPair = await _createPair();
      final mismatchedConversation = await _safety.createReport(
        userId: pair.studentId,
        body: {
          'reportedUserId': otherPair.tutorId,
          'conversationId': conversationId,
          'reason': 'other',
        },
      );
      expect(mismatchedConversation.statusCode, 400);
      expect(
        (await _safety.reportConversation(
          userId: otherPair.studentId,
          conversationId: conversationId,
          body: const {'reason': 'spam'},
        )).statusCode,
        404,
      );

      final first = await _safety.createReport(
        userId: pair.studentId,
        body: {
          'reportedUserId': pair.tutorId,
          'conversationId': conversationId,
          'reason': 'no_show',
        },
      );
      final repeated = await _safety.createReport(
        userId: pair.studentId,
        body: {'reportedUserId': pair.tutorId, 'reason': 'no_show'},
      );
      expect(first.statusCode, 201);
      expect(repeated.statusCode, 201);
    },
  );

  test(
    'report-and-block rolls back report and block together on failure',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      final failingService = SafetyService(
        pool: _pool,
        clock: () => _clock,
        afterReportInserted: (_) async => throw StateError('forced rollback'),
      );
      await expectLater(
        failingService.createReport(
          userId: pair.studentId,
          body: {
            'reportedUserId': pair.tutorId,
            'conversationId': conversationId,
            'reason': 'harassment',
            'block': true,
          },
        ),
        throwsStateError,
      );
      expect(await _reportCount(pair.studentId, pair.tutorId), 0);
      expect(await _blockCount(pair.studentId, pair.tutorId), 0);
      expect(await _conversationStatus(conversationId), 'active');
    },
  );

  test('report-and-block applies all block effects atomically', () async {
    final pair = await _createPair();
    final conversationId = await _acceptedConversation(pair);
    final pending = await _sendRequest(pair.studentId, pair.tutorId);
    expect(pending.statusCode, 201);
    final result = await _safety.reportConversation(
      userId: pair.studentId,
      conversationId: conversationId,
      body: const {'reason': 'harassment', 'block': true},
    );
    expect(result.statusCode, 201);
    expect(await _reportCount(pair.studentId, pair.tutorId), 1);
    expect(await _blockCount(pair.studentId, pair.tutorId), 1);
    expect(await _conversationStatus(conversationId), 'blocked');
    expect(await _requestStatus(_requestId(pending)), 'cancelled');
    expect(await _analyticsCount(pair.studentId, 'block_created'), 1);
    expect(
      (await _interactions.sendMessage(
        userId: pair.studentId,
        conversationId: conversationId,
        ipAddress: '127.0.0.1',
        body: const {'body': 'blocked message'},
      )).statusCode,
      403,
    );
  });

  test(
    'blocks hide pairs, lock chat, cancel pending requests, and unblock safely',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      final pending = await _sendRequest(pair.studentId, pair.tutorId);
      expect(pending.statusCode, 201);
      expect(
        (await _safety.blockUser(
          userId: pair.studentId,
          otherUserId: pair.studentId,
        )).statusCode,
        400,
      );

      expect(
        (await _safety.blockUser(
          userId: pair.studentId,
          otherUserId: pair.tutorId,
        )).statusCode,
        204,
      );
      expect(await _conversationStatus(conversationId), 'blocked');
      expect(await _requestStatus(_requestId(pending)), 'cancelled');
      expect(
        (await _sendRequest(pair.studentId, pair.tutorId)).statusCode,
        403,
      );
      expect(
        (await _interactions.sendMessage(
          userId: pair.studentId,
          conversationId: conversationId,
          ipAddress: '127.0.0.1',
          body: const {'body': 'blocked'},
        )).statusCode,
        403,
      );

      final search = SearchService(pool: _pool);
      final searchResult = await search.search(
        principal: await _principal(pair.studentId),
        expectedRole: 'student',
        query: const {'subjectId': 'sub_calculus'},
      );
      final results = searchResult.body['results']! as List<Object?>;
      expect(
        results.where(
          (item) =>
              ((item! as Map<String, Object?>)['profile']!
                  as Map<String, Object?>)['userId'] ==
              pair.tutorId,
        ),
        isEmpty,
      );

      final profile = ProfileService(
        pool: _pool,
        avatars: AvatarStorage(directory: Directory.systemTemp),
      );
      final tutorProfile = await _profileId(pair.tutorId);
      expect(
        (await profile.publicProfile(
          viewerId: pair.studentId,
          profileId: tutorProfile,
        )).statusCode,
        404,
      );

      expect(
        (await _safety.unblockUser(
          userId: pair.studentId,
          otherUserId: pair.tutorId,
        )).statusCode,
        204,
      );
      expect(await _conversationStatus(conversationId), 'active');
      expect(await _requestStatus(_requestId(pending)), 'cancelled');
      expect(
        (await _sendRequest(pair.studentId, pair.tutorId)).statusCode,
        201,
      );
    },
  );

  test(
    'mutual blocks keep shared chat locked until both sides unblock',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      await _safety.blockUser(
        userId: pair.studentId,
        otherUserId: pair.tutorId,
      );
      await _safety.blockUser(
        userId: pair.tutorId,
        otherUserId: pair.studentId,
      );
      await _safety.unblockUser(
        userId: pair.studentId,
        otherUserId: pair.tutorId,
      );
      expect(await _conversationStatus(conversationId), 'blocked');
      await _safety.unblockUser(
        userId: pair.tutorId,
        otherUserId: pair.studentId,
      );
      expect(await _conversationStatus(conversationId), 'active');
    },
  );

  test(
    'blocked session actions allow decline and cancel but pause others',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      final proposed = await _sessions.create(
        userId: pair.studentId,
        body: _proposalBody(conversationId),
      );
      final proposedId = _sessionId(proposed);
      await _safety.blockUser(
        userId: pair.studentId,
        otherUserId: pair.tutorId,
      );
      expect(
        (await _sessions.update(
          userId: pair.tutorId,
          sessionId: proposedId,
          body: const {'action': 'accept'},
        )).statusCode,
        403,
      );
      expect(
        (await _sessions.update(
          userId: pair.tutorId,
          sessionId: proposedId,
          body: const {'action': 'decline'},
        )).statusCode,
        200,
      );

      await _safety.unblockUser(
        userId: pair.studentId,
        otherUserId: pair.tutorId,
      );
      final second = await _sessions.create(
        userId: pair.studentId,
        body: _proposalBody(conversationId),
      );
      await _safety.blockUser(
        userId: pair.studentId,
        otherUserId: pair.tutorId,
      );
      expect(
        (await _sessions.update(
          userId: pair.studentId,
          sessionId: _sessionId(second),
          body: const {'action': 'cancel'},
        )).statusCode,
        200,
      );
      expect(
        (await _sessions.create(
          userId: pair.studentId,
          body: _proposalBody(conversationId),
        )).statusCode,
        403,
      );
    },
  );

  test(
    'analytics whitelist, payload privacy, and admin summary are enforced',
    () async {
      _clock = DateTime.utc(2099, 1, 1, 12);
      _analytics = AnalyticsService(pool: _pool, clock: () => _clock);
      final studentId = await _createUser('student');
      final adminId = await _createUser('admin');
      final beforeSummary = await _analytics.summary(userId: adminId);
      final beforeEvents =
          (beforeSummary.body['analyticsEventsLast30Days']!
                  as Map<String, Object?>)['search_submitted']
              as int? ??
          0;
      expect(
        (await _analytics.trackEvent(
          userId: studentId,
          body: const {'name': 'unknown_event'},
        )).statusCode,
        400,
      );
      expect(
        (await _analytics.trackEvent(
          userId: studentId,
          body: const {
            'name': 'search_submitted',
            'payload': {
              'subjectId': 'sub_calculus',
              'email': 'private@example.test',
              'phone': '+1 555 123 4567',
              'message': 'private message',
            },
          },
        )).statusCode,
        204,
      );
      final largePayload = {
        for (var index = 0; index < 30; index++)
          'field$index': List.filled(200, 'x').join(),
      };
      expect(
        (await _analytics.trackEvent(
          userId: studentId,
          body: {'name': 'search_submitted', 'payload': largePayload},
        )).statusCode,
        400,
      );
      final payload = await _analyticsPayload(studentId, 'search_submitted');
      expect(payload, {'subjectId': 'sub_calculus'});
      expect((await _analytics.summary(userId: studentId)).statusCode, 403);
      final summary = await _analytics.summary(userId: adminId);
      expect(summary.statusCode, 200);
      final users = summary.body['users']! as Map<String, Object?>;
      expect(users['admin'], greaterThanOrEqualTo(1));
      expect(users['student'], greaterThanOrEqualTo(1));
      expect(users['tutor'], greaterThanOrEqualTo(1));
      final requestSummary = summary.body['requests']! as Map<String, Object?>;
      final requestCounts = requestSummary['byStatus']! as Map<String, Object?>;
      expect(requestSummary['total'], _sumCounts(requestCounts));
      final sessionSummary = summary.body['sessions']! as Map<String, Object?>;
      final sessionCounts = sessionSummary['byStatus']! as Map<String, Object?>;
      expect(sessionSummary['total'], _sumCounts(sessionCounts));
      final reportSummary = summary.body['reports']! as Map<String, Object?>;
      final reportCounts = reportSummary['byStatus']! as Map<String, Object?>;
      expect(reportSummary['total'], _sumCounts(reportCounts));
      expect(
        (summary.body['messages']! as Map<String, Object?>)['total'],
        isA<int>(),
      );
      expect(
        (summary.body['analyticsEventsLast30Days']!
            as Map<String, Object?>)['search_submitted'],
        beforeEvents + 1,
      );
      expect(summary.body, contains('requests'));
      expect(summary.body, contains('sessions'));
      expect(summary.body, contains('reports'));
      expect(summary.body, contains('messages'));
    },
  );
}

Map<String, Object?> _proposalBody(int conversationId) => {
  'conversationId': conversationId,
  'startsAt': '2026-01-03T12:00:00Z',
  'durationMins': 60,
  'format': 'online',
  'location': 'Cabadbaran',
  'note': 'Bring questions',
};

Map<String, Object?> _session(SessionResponse response) =>
    response.body['session']! as Map<String, Object?>;

int _sessionId(SessionResponse response) => _session(response)['id']! as int;

Future<_UserPair> _createPair() async => _UserPair(
  studentId: await _createUser('student'),
  tutorId: await _createUser('tutor'),
);

Future<int> _createUser(String role) async {
  final email = 'phase4b-${++_emailSequence}@example.test';
  _createdEmails.add(email);
  final users = await _pool.execute(
    'INSERT INTO users (role, name, email, password_hash, email_verified_at) '
    'VALUES (\$1, \$2, \$3, \'unused-test-hash\', \$4) RETURNING id',
    parameters: [role, 'Phase 4b ${role.toUpperCase()}', email, _clock],
  );
  final userId = users.first[0] as int;
  if (role == 'admin') return userId;
  final profileRows = await _pool.execute(
    'INSERT INTO profiles '
    '(user_id, bio, format, area_barangay, rate_centavos, '
    'budget_min_centavos, budget_max_centavos) '
    'VALUES (\$1, \'A complete Phase 4b testing profile biography.\', '
    '\'online\', \'Del Pilar\', \$2, \$3, \$4) RETURNING id',
    parameters: [
      userId,
      role == 'tutor' ? 35000 : null,
      role == 'student' ? 20000 : null,
      role == 'student' ? 50000 : null,
    ],
  );
  final profileId = profileRows.first[0] as int;
  await _pool.execute(
    'INSERT INTO profile_subjects (profile_id, subject_id, level, kind) '
    'VALUES (\$1, \'sub_calculus\', \'college\', \$2)',
    parameters: [profileId, role == 'tutor' ? 'teach' : 'need'],
  );
  await _pool.execute(
    'INSERT INTO availability_slots '
    '(profile_id, day_of_week, start_time, end_time) '
    'VALUES (\$1, 2, \'18:00\', \'20:00\')',
    parameters: [profileId],
  );
  return userId;
}

Future<InteractionResponse> _sendRequest(int fromId, int toId) =>
    _interactions.createRequest(
      userId: fromId,
      ipAddress: '127.0.0.1',
      body: {'toUserId': toId, 'subjectId': 'sub_calculus'},
    );

int _requestId(InteractionResponse response) =>
    (response.body['request']! as Map<String, Object?>)['id']! as int;

Future<int> _acceptedConversation(_UserPair pair) async {
  final request = await _sendRequest(pair.studentId, pair.tutorId);
  final accepted = await _interactions.updateRequest(
    userId: pair.tutorId,
    requestId: _requestId(request),
    ipAddress: '127.0.0.1',
    body: const {'action': 'accept'},
  );
  return accepted.body['conversationId']! as int;
}

Future<AuthPrincipal> _principal(int userId) async {
  final rows = await _pool.execute(
    'SELECT role, name, email, session_version FROM users WHERE id = \$1',
    parameters: [userId],
  );
  final row = rows.first;
  return AuthPrincipal(
    userId: userId,
    role: row[0] as String,
    name: row[1] as String,
    email: row[2] as String,
    sessionVersion: row[3] as int,
    refreshJti: null,
  );
}

Future<int> _conversationCount(int requestId) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM conversations WHERE request_id = \$1',
          parameters: [requestId],
        )).first[0]
        as int;

Future<int> _systemMessageCount(int conversationId) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM messages WHERE conversation_id = \$1 '
          'AND type = \'system\'',
          parameters: [conversationId],
        )).first[0]
        as int;

Future<int> _sessionNotificationCount(int userId) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM notifications WHERE user_id = \$1 '
          'AND type LIKE \'session_%\'',
          parameters: [userId],
        )).first[0]
        as int;

Future<String> _conversationStatus(int conversationId) async =>
    (await _pool.execute(
          'SELECT status FROM conversations WHERE id = \$1',
          parameters: [conversationId],
        )).first[0]
        as String;

Future<String> _requestStatus(int requestId) async =>
    (await _pool.execute(
          'SELECT status FROM match_requests WHERE id = \$1',
          parameters: [requestId],
        )).first[0]
        as String;

Future<int> _reportCount(int reporterId, int targetId) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM reports WHERE reporter_id = \$1 '
          'AND reported_user_id = \$2',
          parameters: [reporterId, targetId],
        )).first[0]
        as int;

Future<int> _blockCount(int blockerId, int blockedId) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM blocks WHERE blocker_id = \$1 AND blocked_id = \$2',
          parameters: [blockerId, blockedId],
        )).first[0]
        as int;

Future<int> _analyticsCount(int userId, String name) async =>
    (await _pool.execute(
          'SELECT COUNT(*) FROM analytics_events WHERE user_id = \$1 AND name = \$2',
          parameters: [userId, name],
        )).first[0]
        as int;

int _sumCounts(Map<String, Object?> values) => values.values
    .map((value) => value as int)
    .fold(0, (total, value) => total + value);

Future<Map<String, Object?>> _analyticsPayload(int userId, String name) async {
  final rows = await _pool.execute(
    'SELECT payload::text FROM analytics_events '
    'WHERE user_id = \$1 AND name = \$2',
    parameters: [userId, name],
  );
  final payload = jsonDecode(rows.first[0]! as String);
  if (payload is Map<String, Object?>) return payload;
  throw StateError('Expected JSON object analytics payload, got $payload.');
}

Future<int> _profileId(int userId) async =>
    (await _pool.execute(
          'SELECT id FROM profiles WHERE user_id = \$1',
          parameters: [userId],
        )).first[0]
        as int;

class _UserPair {
  const _UserPair({required this.studentId, required this.tutorId});

  final int studentId;
  final int tutorId;
}
