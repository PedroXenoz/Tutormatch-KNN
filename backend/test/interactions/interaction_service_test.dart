import 'dart:io';

import 'package:backend/db.dart';
import 'package:backend/interactions/interaction_service.dart';
import 'package:dotenv/dotenv.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

late Pool<Object?> _pool;
late InteractionService _service;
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
      throw StateError(
        'Interaction tests require TEST_DB_NAME=tutormatch_test.',
      );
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
    _service = InteractionService(pool: _pool, clock: () => _clock);
  });

  tearDown(() async {
    final testEmails = _createdEmails.skip(_testEmailStart).toList();
    for (final email in testEmails) {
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
    'request can only be accepted by recipient and creates one chat',
    () async {
      final pair = await _createPair();
      final created = await _sendRequest(pair.studentId, pair.tutorId);
      expect(created.statusCode, 201);
      final requestId = _requestId(created);

      expect(await _conversationCountForRequest(requestId), 0);
      final senderAccept = await _service.updateRequest(
        userId: pair.studentId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      );
      expect(senderAccept.statusCode, 403);

      final accepted = await _service.updateRequest(
        userId: pair.tutorId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      );
      expect(accepted.statusCode, 200);
      expect(accepted.body['conversationId'], isA<int>());
      final conversationId = accepted.body['conversationId']! as int;
      expect(await _conversationCountForRequest(requestId), 1);
      expect(await _messageCount(conversationId), 1);
      final systemMessages = await _pool.execute(
        'SELECT type, sender_id FROM messages WHERE conversation_id = \$1',
        parameters: [conversationId],
      );
      expect(systemMessages.first[0], 'system');
      expect(systemMessages.first[1], isNull);
    },
  );

  test('concurrent accept creates exactly one conversation', () async {
    final pair = await _createPair();
    final created = await _sendRequest(pair.studentId, pair.tutorId);
    final requestId = _requestId(created);
    final outcomes = await Future.wait([
      _service.updateRequest(
        userId: pair.tutorId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      ),
      _service.updateRequest(
        userId: pair.tutorId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      ),
    ]);
    expect(outcomes.map((item) => item.statusCode).toList()..sort(), [
      200,
      409,
    ]);
    expect(await _conversationCountForRequest(requestId), 1);
  });

  test('pending request uniqueness applies in both directions', () async {
    final pair = await _createPair();
    expect((await _sendRequest(pair.studentId, pair.tutorId)).statusCode, 201);
    final reverse = await _sendRequest(pair.tutorId, pair.studentId);
    expect(reverse.statusCode, 409);
    expect(await _requestCountForPair(pair.studentId, pair.tutorId), 1);
  });

  test('request boxes filter status and paginate', () async {
    final studentId = await _createUser('student');
    final tutors = [await _createUser('tutor'), await _createUser('tutor')];
    for (final tutorId in tutors) {
      expect((await _sendRequest(studentId, tutorId)).statusCode, 201);
    }
    final incoming = await _service.listRequests(
      userId: tutors.first,
      query: const {'box': 'incoming', 'status': 'pending'},
    );
    expect(incoming.body['total'], 1);
    expect(incoming.body['requests'], hasLength(1));
    final outgoing = await _service.listRequests(
      userId: studentId,
      query: const {'box': 'outgoing', 'status': 'pending', 'limit': '1'},
    );
    expect(outgoing.body['total'], 2);
    expect(outgoing.body['page'], 1);
    expect(outgoing.body['limit'], 1);
    expect(outgoing.body['requests'], hasLength(1));
    expect(
      ((outgoing.body['requests']! as List<Object?>).single!
          as Map<String, Object?>)['direction'],
      'outgoing',
    );
  });

  test(
    'decline and cancel enforce actor roles and notify the other user',
    () async {
      final declinedPair = await _createPair();
      final declined = await _sendRequest(
        declinedPair.studentId,
        declinedPair.tutorId,
      );
      final declinedId = _requestId(declined);
      expect(
        (await _service.updateRequest(
          userId: declinedPair.studentId,
          requestId: declinedId,
          ipAddress: '127.0.0.1',
          body: {'action': 'decline'},
        )).statusCode,
        403,
      );
      expect(
        (await _service.updateRequest(
          userId: declinedPair.tutorId,
          requestId: declinedId,
          ipAddress: '127.0.0.1',
          body: {'action': 'decline'},
        )).statusCode,
        200,
      );
      expect(
        await _notificationCount(declinedPair.studentId, 'request_declined'),
        1,
      );

      final cancelledPair = await _createPair();
      final cancelled = await _sendRequest(
        cancelledPair.studentId,
        cancelledPair.tutorId,
      );
      final cancelledId = _requestId(cancelled);
      expect(
        (await _service.updateRequest(
          userId: cancelledPair.tutorId,
          requestId: cancelledId,
          ipAddress: '127.0.0.1',
          body: {'action': 'cancel'},
        )).statusCode,
        403,
      );
      expect(
        (await _service.updateRequest(
          userId: cancelledPair.studentId,
          requestId: cancelledId,
          ipAddress: '127.0.0.1',
          body: {'action': 'cancel'},
        )).statusCode,
        200,
      );
      expect(
        await _notificationCount(cancelledPair.tutorId, 'request_cancelled'),
        1,
      );
    },
  );

  test(
    'request expires after seven days and releases the pending pair',
    () async {
      final pair = await _createPair();
      final created = await _sendRequest(pair.studentId, pair.tutorId);
      final requestId = _requestId(created);
      _clock = _clock.add(const Duration(days: 7, seconds: 1));
      final expired = await _service.listRequests(
        userId: pair.studentId,
        query: const {'box': 'outgoing'},
      );
      final requests = expired.body['requests']! as List<Object?>;
      expect((requests.single! as Map<String, Object?>)['status'], 'expired');
      expect(
        (await _sendRequest(pair.studentId, pair.tutorId)).statusCode,
        201,
      );
      expect(await _requestCountForPair(pair.studentId, pair.tutorId), 2);
      expect(requestId, greaterThan(0));
    },
  );

  test(
    'pending and declined requests have no conversation to message',
    () async {
      final pair = await _createPair();
      final pending = await _sendRequest(pair.studentId, pair.tutorId);
      final pendingRequestId = _requestId(pending);
      expect(await _conversationCountForRequest(pendingRequestId), 0);
      final beforeAccept = await _service.sendMessage(
        userId: pair.studentId,
        conversationId: 9223372036854775807,
        ipAddress: '127.0.0.1',
        body: {'body': 'This cannot be sent before acceptance.'},
      );
      expect(beforeAccept.statusCode, 404);

      final declinedPair = await _createPair();
      final declined = await _sendRequest(
        declinedPair.studentId,
        declinedPair.tutorId,
      );
      final declinedRequestId = _requestId(declined);
      await _service.updateRequest(
        userId: declinedPair.tutorId,
        requestId: declinedRequestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'decline'},
      );
      expect(await _conversationCountForRequest(declinedRequestId), 0);
      final afterDecline = await _service.sendMessage(
        userId: declinedPair.studentId,
        conversationId: 9223372036854775807,
        ipAddress: '127.0.0.1',
        body: {'body': 'This cannot be sent after decline.'},
      );
      expect(afterDecline.statusCode, 404);
    },
  );

  test('five requests per rolling day are allowed, then limited', () async {
    final studentId = await _createUser('student');
    final tutorIds = <int>[
      for (var index = 0; index < 6; index++) await _createUser('tutor'),
    ];
    for (final tutorId in tutorIds.take(5)) {
      expect((await _sendRequest(studentId, tutorId)).statusCode, 201);
    }
    final limited = await _sendRequest(studentId, tutorIds.last);
    expect(limited.statusCode, 429);
    expect(await _requestCountForSender(studentId), 5);
  });

  test(
    'chat is locked before acceptance and only participants can access it',
    () async {
      final pair = await _createPair();
      final pending = await _sendRequest(pair.studentId, pair.tutorId);
      final requestId = _requestId(pending);
      final beforeAccept = await _service.listConversations(
        userId: pair.studentId,
        query: const {},
      );
      expect(beforeAccept.body['conversations'], isEmpty);
      expect(await _conversationCountForRequest(requestId), 0);
      final conversation = await _service.updateRequest(
        userId: pair.tutorId,
        requestId: requestId,
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      );
      final conversationId = conversation.body['conversationId']! as int;
      final outsiderId = await _createUser('student');
      final outsider = await _service.listMessages(
        userId: outsiderId,
        conversationId: conversationId,
        query: const {},
      );
      expect(outsider.statusCode, 404);
      expect(
        (await _service.sendMessage(
          userId: outsiderId,
          conversationId: conversationId,
          ipAddress: '127.0.0.1',
          body: {'body': 'Not a participant.'},
        )).statusCode,
        404,
      );
      final messages = await _service.listMessages(
        userId: pair.studentId,
        conversationId: conversationId,
        query: const {},
      );
      expect(messages.statusCode, 200);
      expect(messages.body['messages'], hasLength(1));
      expect(
        (await _service.getConversation(
          userId: outsiderId,
          conversationId: conversationId,
        )).statusCode,
        404,
      );
    },
  );

  test('blocked pairs cannot create, accept, or send messages', () async {
    final pair = await _createPair();
    await _pool.execute(
      'INSERT INTO blocks (blocker_id, blocked_id) VALUES (\$1, \$2)',
      parameters: [pair.studentId, pair.tutorId],
    );
    expect((await _sendRequest(pair.studentId, pair.tutorId)).statusCode, 403);
    await _pool.execute(
      'DELETE FROM blocks WHERE blocker_id = \$1 AND blocked_id = \$2',
      parameters: [pair.studentId, pair.tutorId],
    );
    final request = await _sendRequest(pair.studentId, pair.tutorId);
    await _pool.execute(
      'INSERT INTO blocks (blocker_id, blocked_id) VALUES (\$1, \$2)',
      parameters: [pair.tutorId, pair.studentId],
    );
    expect(
      (await _service.updateRequest(
        userId: pair.tutorId,
        requestId: _requestId(request),
        ipAddress: '127.0.0.1',
        body: {'action': 'accept'},
      )).statusCode,
      403,
    );
    expect(
      (await _service.updateRequest(
        userId: pair.tutorId,
        requestId: _requestId(request),
        ipAddress: '127.0.0.1',
        body: {'action': 'decline'},
      )).statusCode,
      200,
    );

    final chatPair = await _createPair();
    final conversationId = await _acceptedConversation(chatPair);
    await _pool.execute(
      'INSERT INTO blocks (blocker_id, blocked_id) VALUES (\$1, \$2)',
      parameters: [chatPair.studentId, chatPair.tutorId],
    );
    expect(
      (await _service.sendMessage(
        userId: chatPair.studentId,
        conversationId: conversationId,
        ipAddress: '127.0.0.1',
        body: {'body': 'This message must be blocked.'},
      )).statusCode,
      403,
    );
  });

  test('messages enforce length and 30 per minute limit', () async {
    final pair = await _createPair();
    final conversationId = await _acceptedConversation(pair);
    final tooLong = await _service.sendMessage(
      userId: pair.studentId,
      conversationId: conversationId,
      ipAddress: '127.0.0.1',
      body: {'body': List<String>.filled(2001, 'x').join()},
    );
    expect(tooLong.statusCode, 400);
    for (var index = 0; index < 30; index++) {
      final sent = await _service.sendMessage(
        userId: pair.studentId,
        conversationId: conversationId,
        ipAddress: '127.0.0.1',
        body: {'body': 'message $index'},
      );
      expect(sent.statusCode, 201);
    }
    final limited = await _service.sendMessage(
      userId: pair.studentId,
      conversationId: conversationId,
      ipAddress: '127.0.0.1',
      body: {'body': 'too soon'},
    );
    expect(limited.statusCode, 429);
  });

  test(
    'read markers update unread counts and received notifications',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      final sent = await _service.sendMessage(
        userId: pair.studentId,
        conversationId: conversationId,
        ipAddress: '127.0.0.1',
        body: {'body': 'Hello tutor'},
      );
      expect(sent.statusCode, 201);
      expect(await _notificationCount(pair.tutorId, 'message_received'), 1);
      final before = await _service.listConversations(
        userId: pair.tutorId,
        query: const {},
      );
      final listed =
          (before.body['conversations']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(listed['unreadCount'], 1);

      final read = await _service.markConversationRead(
        userId: pair.tutorId,
        conversationId: conversationId,
        body: const {},
      );
      expect(read.statusCode, 204);
      final after = await _service.listConversations(
        userId: pair.tutorId,
        query: const {},
      );
      final updated =
          (after.body['conversations']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(updated['unreadCount'], 0);
      expect(await _readMessageCount(conversationId), 1);
      expect(await _readNotificationCount(pair.tutorId, 'message_received'), 1);
    },
  );

  test(
    'notification reads are owner-scoped and mark-all touches own rows',
    () async {
      final pair = await _createPair();
      final created = await _sendRequest(pair.studentId, pair.tutorId);
      final recipientNotification = await _notificationId(
        pair.tutorId,
        'request_received',
      );
      final otherUser = await _createUser('student');

      expect(
        (await _service.markNotificationRead(
          userId: otherUser,
          notificationId: recipientNotification,
        )).statusCode,
        204,
      );
      expect(await _readNotificationCount(pair.tutorId, 'request_received'), 0);

      final list = await _service.listNotifications(
        userId: pair.tutorId,
        query: const {'unread': 'true'},
      );
      expect(list.body['total'], 1);
      expect(list.body['unreadCount'], 1);
      await _service.markAllNotificationsRead(userId: pair.tutorId);
      expect(await _readNotificationCount(pair.tutorId, 'request_received'), 1);
      expect(_requestId(created), greaterThan(0));
    },
  );

  test(
    'message cursor pagination returns older IDs in chronological order',
    () async {
      final pair = await _createPair();
      final conversationId = await _acceptedConversation(pair);
      for (var index = 1; index <= 3; index++) {
        await _service.sendMessage(
          userId: pair.studentId,
          conversationId: conversationId,
          ipAddress: '127.0.0.1',
          body: {'body': 'message $index'},
        );
        _clock = _clock.add(const Duration(seconds: 1));
      }
      final latest = await _service.listMessages(
        userId: pair.studentId,
        conversationId: conversationId,
        query: const {'limit': '2'},
      );
      final latestMessages = latest.body['messages']! as List<Object?>;
      final latestIds = latestMessages
          .map((item) => (item! as Map<String, Object?>)['id']! as int)
          .toList();
      expect(latestIds, orderedEquals([...latestIds]..sort()));
      expect(latest.body['hasMore'], isTrue);
      final older = await _service.listMessages(
        userId: pair.studentId,
        conversationId: conversationId,
        query: {'before': '${latestIds.first}', 'limit': '2'},
      );
      final olderMessages = older.body['messages']! as List<Object?>;
      expect(olderMessages, hasLength(2));
      expect(
        olderMessages.every(
          (item) =>
              ((item! as Map<String, Object?>)['id']! as int) < latestIds.first,
        ),
        isTrue,
      );
    },
  );
}

Future<_UserPair> _createPair() async => _UserPair(
  studentId: await _createUser('student'),
  tutorId: await _createUser('tutor'),
);

Future<int> _createUser(String role) async {
  final email = 'interaction-${++_emailSequence}@example.test';
  _createdEmails.add(email);
  return _pool.runTx((session) async {
    final users = await session.execute(
      'INSERT INTO users (role, name, email, password_hash, email_verified_at) '
      'VALUES (\$1, \$2, \$3, \'unused-test-hash\', \$4) RETURNING id',
      parameters: [
        role,
        role == 'tutor' ? 'Interaction Tutor' : 'Interaction Student',
        email,
        _clock,
      ],
    );
    final userId = users.first[0] as int;
    final profiles = await session.execute(
      'INSERT INTO profiles '
      '(user_id, bio, format, area_barangay, rate_centavos, '
      'budget_min_centavos, budget_max_centavos) '
      'VALUES (\$1, \'A complete interaction testing profile bio.\', '
      '\'online\', \'Del Pilar\', \$2, \$3, \$4) RETURNING id',
      parameters: [
        userId,
        role == 'tutor' ? 35000 : null,
        role == 'student' ? 20000 : null,
        role == 'student' ? 50000 : null,
      ],
    );
    final profileId = profiles.first[0] as int;
    await session.execute(
      'INSERT INTO profile_subjects (profile_id, subject_id, level, kind) '
      'VALUES (\$1, \'sub_calculus\', \'college\', \$2)',
      parameters: [profileId, role == 'tutor' ? 'teach' : 'need'],
    );
    await session.execute(
      'INSERT INTO availability_slots '
      '(profile_id, day_of_week, start_time, end_time) '
      'VALUES (\$1, 2, \'18:00\', \'20:00\')',
      parameters: [profileId],
    );
    return userId;
  });
}

Future<InteractionResponse> _sendRequest(int fromId, int toId) =>
    _service.createRequest(
      userId: fromId,
      ipAddress: '127.0.0.1',
      body: {'toUserId': toId, 'subjectId': 'sub_calculus'},
    );

int _requestId(InteractionResponse result) =>
    (result.body['request']! as Map<String, Object?>)['id']! as int;

Future<int> _acceptedConversation(_UserPair pair) async {
  final request = await _sendRequest(pair.studentId, pair.tutorId);
  final accepted = await _service.updateRequest(
    userId: pair.tutorId,
    requestId: _requestId(request),
    ipAddress: '127.0.0.1',
    body: {'action': 'accept'},
  );
  return accepted.body['conversationId']! as int;
}

Future<int> _conversationCountForRequest(int requestId) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM conversations WHERE request_id = \$1',
    parameters: [requestId],
  );
  return rows.first[0] as int;
}

Future<int> _messageCount(int conversationId) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM messages WHERE conversation_id = \$1',
    parameters: [conversationId],
  );
  return rows.first[0] as int;
}

Future<int> _requestCountForPair(int firstId, int secondId) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM match_requests WHERE '
    '(from_user_id = \$1 AND to_user_id = \$2) OR '
    '(from_user_id = \$2 AND to_user_id = \$1)',
    parameters: [firstId, secondId],
  );
  return rows.first[0] as int;
}

Future<int> _requestCountForSender(int userId) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM match_requests WHERE from_user_id = \$1',
    parameters: [userId],
  );
  return rows.first[0] as int;
}

Future<int> _notificationCount(int userId, String type) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM notifications WHERE user_id = \$1 AND type = \$2',
    parameters: [userId, type],
  );
  return rows.first[0] as int;
}

Future<int> _notificationId(int userId, String type) async {
  final rows = await _pool.execute(
    'SELECT id FROM notifications WHERE user_id = \$1 AND type = \$2',
    parameters: [userId, type],
  );
  return rows.first[0] as int;
}

Future<int> _readMessageCount(int conversationId) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM messages WHERE conversation_id = \$1 '
    'AND sender_id IS NOT NULL AND read_at IS NOT NULL',
    parameters: [conversationId],
  );
  return rows.first[0] as int;
}

Future<int> _readNotificationCount(int userId, String type) async {
  final rows = await _pool.execute(
    'SELECT COUNT(*) FROM notifications WHERE user_id = \$1 AND type = \$2 '
    'AND read_at IS NOT NULL',
    parameters: [userId, type],
  );
  return rows.first[0] as int;
}

class _UserPair {
  const _UserPair({required this.studentId, required this.tutorId});

  final int studentId;
  final int tutorId;
}
