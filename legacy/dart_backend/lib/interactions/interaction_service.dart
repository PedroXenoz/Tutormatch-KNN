import 'dart:convert';

import 'package:postgres/postgres.dart';

import '../safety/block_helpers.dart' as block_helpers;

class InteractionResponse {
  const InteractionResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class InteractionService {
  InteractionService({required Pool<Object?> pool, DateTime Function()? clock})
    : _pool = pool,
      _clock = clock ?? (() => DateTime.now().toUtc());

  final Pool<Object?> _pool;
  final DateTime Function() _clock;

  static const requestStatuses = {
    'pending',
    'accepted',
    'declined',
    'cancelled',
    'expired',
  };
  static const _requestMessageLimit = 500;
  static const _requestDailyLimit = 5;
  static const _requestExpiry = Duration(days: 7);
  static const _messageLengthLimit = 2000;
  static const _messageRateLimit = 30;
  static const _messageRateWindow = Duration(minutes: 1);
  static const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  Future<InteractionResponse> createRequest({
    required int userId,
    required String ipAddress,
    String? userAgent,
    required Map<String, Object?> body,
  }) async {
    final fields = <String, String>{};
    final toUserId = _intValue(body['toUserId'] ?? body['to_user_id']);
    if (toUserId == null || toUserId <= 0) {
      fields['toUserId'] = 'Choose a valid person.';
      return _validation(fields);
    }
    if (toUserId == userId) {
      return _validation({'toUserId': 'You cannot request yourself.'});
    }

    final message = _string(body['message']).trim();
    if (_characterCount(message) > _requestMessageLimit) {
      fields['message'] =
          'Keep the introduction under $_requestMessageLimit characters.';
    }
    final rawFormat = _string(body['format']).trim();
    final requestedFormat = rawFormat.isEmpty ? null : rawFormat;
    if (requestedFormat != null &&
        !const {'online', 'in_person', 'both'}.contains(requestedFormat)) {
      fields['format'] = 'Choose a valid format.';
    }
    final slots = _parseRequestSlots(
      body['preferredSlots'] ?? body['preferred_slots'],
    );
    if (slots.error != null) fields['preferredSlots'] = slots.error!;
    if (fields.isNotEmpty) return _validation(fields);

    return _pool.runTx((session) async {
      final now = _now();
      await _expirePendingRequests(session, now);
      final users = await session.execute(
        'SELECT id, role, name, status FROM users '
        'WHERE id = \$1 OR id = \$2 ORDER BY id FOR UPDATE',
        parameters: [userId, toUserId],
      );
      final senderRows = users.where((row) => row[0] == userId);
      final recipientRows = users.where((row) => row[0] == toUserId);
      if (senderRows.isEmpty) {
        return _error(401, 'UNAUTHORIZED', 'Please log in again.');
      }
      if (recipientRows.isEmpty || recipientRows.first[3] != 'active') {
        return _error(404, 'NOT_FOUND', 'That account was not found.');
      }
      final sender = senderRows.first;
      final recipient = recipientRows.first;
      final senderRole = sender[1] as String;
      final recipientRole = recipient[1] as String;
      if ((senderRole != 'student' && senderRole != 'tutor') ||
          (recipientRole != 'student' && recipientRole != 'tutor') ||
          senderRole == recipientRole) {
        return _validation({
          'toUserId': 'Students request tutors, and tutors request students.',
        });
      }
      if (await isBlockedPair(userId, toUserId, session: session)) {
        return _error(
          403,
          'BLOCKED',
          'You cannot send a request while a block is active.',
        );
      }

      final senderProfile = await _requestProfileState(session, userId);
      if (senderProfile == null ||
          !_requiredProfileComplete(senderProfile, senderRole)) {
        return _error(
          400,
          'PROFILE_INCOMPLETE',
          'Complete your profile before sending requests.',
        );
      }
      final recipientProfile = await _requestProfileState(session, toUserId);
      if (recipientProfile == null ||
          !_requiredProfileComplete(recipientProfile, recipientRole)) {
        return _error(
          400,
          'PROFILE_INCOMPLETE',
          'This profile is not ready for requests yet.',
        );
      }

      final suppliedSubject = _string(body['subjectId']).trim();
      final subjectRows = suppliedSubject.isEmpty
          ? await session.execute(
              'SELECT ps.subject_id, s.name FROM profile_subjects ps '
              'JOIN subjects s ON s.id = ps.subject_id '
              'JOIN profiles p ON p.id = ps.profile_id '
              'WHERE p.user_id = \$1 ORDER BY s.category, s.name, ps.level '
              'LIMIT 1',
              parameters: [toUserId],
            )
          : await session.execute(
              'SELECT id, name FROM subjects WHERE id = \$1',
              parameters: [suppliedSubject],
            );
      if (subjectRows.isEmpty) {
        return _validation({'subjectId': 'Choose a valid subject.'});
      }
      final subjectId = subjectRows.first[0] as String;
      final subjectName = subjectRows.first[1] as String;
      final format = requestedFormat ?? recipientProfile.format;

      final pending = await session.execute(
        'SELECT id FROM match_requests WHERE status = \'pending\' AND '
        '((from_user_id = \$1 AND to_user_id = \$2) OR '
        '(from_user_id = \$2 AND to_user_id = \$1)) LIMIT 1',
        parameters: [userId, toUserId],
      );
      if (pending.isNotEmpty) {
        return _error(
          409,
          'CONFLICT',
          'You already have a pending request with this person.',
        );
      }

      final recentRequests = await session.execute(
        'SELECT COUNT(*) FROM security_events WHERE event_type = \$1 '
        'AND user_id = \$2 AND created_at >= \$3',
        parameters: [
          'request_sent',
          userId,
          now.subtract(const Duration(days: 1)),
        ],
      );
      if ((recentRequests.first[0] as int) >= _requestDailyLimit) {
        return _error(
          429,
          'RATE_LIMITED',
          'You have sent too many requests today. Try again tomorrow.',
        );
      }

      final inserted = await session.execute(
        'INSERT INTO match_requests '
        '(from_user_id, to_user_id, subject_id, message, preferred_slots, '
        'format, status, pending_key, created_at, expires_at) '
        'VALUES (\$1, \$2, \$3, \$4, \$5::jsonb, \$6, \'pending\', \$7, '
        '\$8, \$9) ON CONFLICT DO NOTHING RETURNING id',
        parameters: [
          userId,
          toUserId,
          subjectId,
          message.isEmpty ? null : message,
          slots.slots.isEmpty ? null : jsonEncode(slots.slots),
          format,
          '$userId-$toUserId',
          now,
          now.add(_requestExpiry),
        ],
      );
      if (inserted.isEmpty) {
        return _error(
          409,
          'CONFLICT',
          'You already have a pending request with this person.',
        );
      }
      final requestId = inserted.first[0] as int;
      await _insertNotification(
        session,
        userId: toUserId,
        type: 'request_received',
        payload: {
          'requestId': requestId,
          'fromUserId': userId,
          'fromName': sender[2],
          'subjectId': subjectId,
          'subjectName': subjectName,
        },
        createdAt: now,
      );
      await _insertSecurityEvent(
        session,
        eventType: 'request_sent',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: 'request $requestId',
        createdAt: now,
      );
      return InteractionResponse(201, {
        'request': {
          'id': requestId,
          'fromUserId': userId,
          'toUserId': toUserId,
          'subjectId': subjectId,
          'message': message.isEmpty ? null : message,
          'preferredSlots': slots.slots.isEmpty ? null : slots.slots,
          'format': format,
          'status': 'pending',
          'createdAt': _dateTimeText(now),
          'expiresAt': _dateTimeText(now.add(_requestExpiry)),
        },
      });
    });
  }

  Future<InteractionResponse> listRequests({
    required int userId,
    required Map<String, String> query,
  }) async {
    final box = (query['box'] ?? 'incoming').trim().toLowerCase();
    if (box != 'incoming' && box != 'outgoing') {
      return _validation({'box': 'Choose incoming or outgoing.'});
    }
    final status = (query['status'] ?? '').trim().toLowerCase();
    if (status.isNotEmpty && !requestStatuses.contains(status)) {
      return _validation({'status': 'Choose a valid request status.'});
    }
    final pagination = _pagination(query, defaultLimit: 10, maxLimit: 50);
    if (pagination.errors.isNotEmpty) return _validation(pagination.errors);

    return _pool.runTx((session) async {
      await _expirePendingRequests(session, _now());
      final ownerColumn = box == 'incoming' ? 'r.to_user_id' : 'r.from_user_id';
      final where = StringBuffer('$ownerColumn = \$1');
      final parameters = <Object?>[userId];
      if (status.isNotEmpty) {
        where.write(' AND r.status = \$2');
        parameters.add(status);
      }
      final count = await session.execute(
        'SELECT COUNT(*) FROM match_requests r WHERE $where',
        parameters: parameters,
      );
      final rows = await session.execute(
        '${_requestSelect()} WHERE $where '
        'ORDER BY r.created_at DESC, r.id DESC LIMIT \$${parameters.length + 1} '
        'OFFSET \$${parameters.length + 2}',
        parameters: [
          ...parameters,
          pagination.limit,
          (pagination.page - 1) * pagination.limit,
        ],
      );
      return InteractionResponse(200, {
        'total': count.first[0],
        'page': pagination.page,
        'limit': pagination.limit,
        'requests': [for (final row in rows) _requestPayload(row, userId)],
      });
    });
  }

  Future<InteractionResponse> updateRequest({
    required int userId,
    required int requestId,
    required String ipAddress,
    String? userAgent,
    required Map<String, Object?> body,
  }) async {
    final action = _string(body['action']).trim().toLowerCase();
    return _pool.runTx((session) async {
      final now = _now();
      await _expirePendingRequests(session, now);
      final rows = await session.execute(
        'SELECT id, from_user_id, to_user_id, status, subject_id '
        'FROM match_requests WHERE id = \$1 FOR UPDATE',
        parameters: [requestId],
      );
      if (rows.isEmpty) {
        return _error(404, 'NOT_FOUND', 'Request not found.');
      }
      final row = rows.first;
      final senderId = row[1] as int;
      final recipientId = row[2] as int;
      final isSender = senderId == userId;
      final isRecipient = recipientId == userId;
      if (!isSender && !isRecipient) {
        return _error(403, 'FORBIDDEN', 'You cannot change this request.');
      }
      if (!const {'accept', 'decline', 'cancel'}.contains(action)) {
        return _validation({'action': 'Choose accept, decline, or cancel.'});
      }
      if ((action == 'accept' || action == 'decline') && !isRecipient) {
        return _error(403, 'FORBIDDEN', 'Only the recipient can respond.');
      }
      if (action == 'cancel' && !isSender) {
        return _error(403, 'FORBIDDEN', 'Only the sender can cancel.');
      }
      if (row[3] != 'pending') {
        return _error(409, 'CONFLICT', 'This request is no longer pending.');
      }
      if (action == 'accept' &&
          await isBlockedPair(senderId, recipientId, session: session)) {
        return _error(
          403,
          'BLOCKED',
          'This request cannot be accepted while a block is active.',
        );
      }

      final requestUsers = await session.execute(
        'SELECT id, name FROM users WHERE id = \$1 OR id = \$2',
        parameters: [senderId, recipientId],
      );
      final senderName =
          requestUsers.firstWhere((value) => value[0] == senderId)[1] as String;
      final recipientName =
          requestUsers.firstWhere((value) => value[0] == recipientId)[1]
              as String;
      int? conversationId;
      final newStatus = switch (action) {
        'accept' => 'accepted',
        'decline' => 'declined',
        _ => 'cancelled',
      };
      final changed = await session.execute(
        'UPDATE match_requests SET status = \$1, responded_at = \$2, '
        'pending_key = NULL WHERE id = \$3 AND status = \'pending\' '
        'RETURNING id',
        parameters: [newStatus, now, requestId],
      );
      if (changed.isEmpty) {
        return _error(409, 'CONFLICT', 'This request is no longer pending.');
      }

      if (action == 'accept') {
        final conversations = await session.execute(
          'INSERT INTO conversations '
          '(request_id, user_a_id, user_b_id, status, last_message_at, created_at) '
          'VALUES (\$1, \$2, \$3, \'active\', \$4, \$4) '
          'ON CONFLICT (request_id) DO NOTHING RETURNING id',
          parameters: [requestId, senderId, recipientId, now],
        );
        if (conversations.isNotEmpty) {
          conversationId = conversations.first[0] as int;
          await session.execute(
            'INSERT INTO messages '
            '(conversation_id, sender_id, type, body, created_at) '
            'VALUES (\$1, NULL, \'system\', \$2, \$3)',
            parameters: [
              conversationId,
              'Request accepted. You can now chat.',
              now,
            ],
          );
        } else {
          final existing = await session.execute(
            'SELECT id FROM conversations WHERE request_id = \$1',
            parameters: [requestId],
          );
          conversationId = existing.first[0] as int;
        }
        await _insertNotification(
          session,
          userId: senderId,
          type: 'request_accepted',
          payload: {
            'requestId': requestId,
            'conversationId': conversationId,
            'acceptedBy': recipientName,
            'actorName': recipientName,
          },
          createdAt: now,
        );
      } else {
        final notifyUserId = action == 'decline' ? senderId : recipientId;
        await _insertNotification(
          session,
          userId: notifyUserId,
          type: action == 'decline' ? 'request_declined' : 'request_cancelled',
          payload: {
            'requestId': requestId,
            'status': newStatus,
            'actorName': action == 'decline' ? recipientName : senderName,
          },
          createdAt: now,
        );
      }

      await session.execute(
        'UPDATE notifications SET read_at = \$1 WHERE user_id = \$2 '
        'AND read_at IS NULL AND type = \'request_received\' '
        'AND payload ->> \'requestId\' = \$3',
        parameters: [now, userId, '$requestId'],
      );
      await _insertSecurityEvent(
        session,
        eventType: 'request_$newStatus',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: 'request $requestId',
        createdAt: now,
      );
      final fresh = await _loadRequest(session, requestId);
      return InteractionResponse(200, {
        'request': {'id': requestId, 'status': fresh![14]},
        'conversationId': conversationId,
      });
    });
  }

  Future<InteractionResponse> listConversations({
    required int userId,
    required Map<String, String> query,
  }) async {
    final pagination = _pagination(query, defaultLimit: 20, maxLimit: 50);
    if (pagination.errors.isNotEmpty) return _validation(pagination.errors);
    final totalRows = await _pool.execute(
      'SELECT COUNT(*) FROM conversations '
      'WHERE user_a_id = \$1 OR user_b_id = \$1',
      parameters: [userId],
    );
    final rows = await _pool.execute(
      'SELECT c.id, c.status, c.user_a_id, c.user_b_id, c.created_at, '
      'c.last_message_at, r.subject_id, s.name, '
      'other.id, other.name, other.role, otherProfile.photo_url, '
      'otherProfile.verified_at, '
      'last.id, last.type, last.body, last.sender_id, last.created_at, '
      '(SELECT COUNT(*) FROM messages unread WHERE '
      'unread.conversation_id = c.id AND unread.sender_id IS NOT NULL '
      'AND unread.sender_id <> \$1 AND unread.read_at IS NULL), '
      'EXISTS (SELECT 1 FROM blocks b WHERE b.blocker_id = \$1 '
      'AND b.blocked_id = other.id), '
      'EXISTS (SELECT 1 FROM blocks b WHERE b.blocker_id = other.id '
      'AND b.blocked_id = \$1) '
      'FROM conversations c JOIN match_requests r ON r.id = c.request_id '
      'LEFT JOIN subjects s ON s.id = r.subject_id '
      'LEFT JOIN users other ON other.id = CASE WHEN c.user_a_id = \$1 '
      'THEN c.user_b_id ELSE c.user_a_id END AND other.status = \'active\' '
      'LEFT JOIN profiles otherProfile ON otherProfile.user_id = other.id '
      'LEFT JOIN LATERAL (SELECT m.id, m.type, m.body, m.sender_id, m.created_at '
      'FROM messages m WHERE m.conversation_id = c.id '
      'ORDER BY m.id DESC LIMIT 1) last ON TRUE '
      'WHERE c.user_a_id = \$1 OR c.user_b_id = \$1 '
      'ORDER BY COALESCE(c.last_message_at, c.created_at) DESC, c.id DESC '
      'LIMIT \$2 OFFSET \$3',
      parameters: [
        userId,
        pagination.limit,
        (pagination.page - 1) * pagination.limit,
      ],
    );
    return InteractionResponse(200, {
      'total': totalRows.first[0],
      'page': pagination.page,
      'limit': pagination.limit,
      'conversations': [for (final row in rows) _conversationListPayload(row)],
    });
  }

  Future<InteractionResponse> getConversation({
    required int userId,
    required int conversationId,
  }) async {
    final rows = await _pool.execute(
      'SELECT c.id, c.status, c.user_a_id, c.user_b_id, c.last_message_at, '
      'c.created_at, r.id, r.status, r.subject_id, s.name '
      'FROM conversations c JOIN match_requests r ON r.id = c.request_id '
      'LEFT JOIN subjects s ON s.id = r.subject_id WHERE c.id = \$1',
      parameters: [conversationId],
    );
    if (rows.isEmpty)
      return _error(404, 'NOT_FOUND', 'Conversation not found.');
    final row = rows.first;
    final userAId = row[2] as int;
    final userBId = row[3] as int;
    if (userId != userAId && userId != userBId) {
      return _error(404, 'NOT_FOUND', 'Conversation not found.');
    }
    final otherId = userId == userAId ? userBId : userAId;
    final direction = await _blockDirection(userId, otherId);
    final participantRows = await _pool.execute(
      'SELECT u.id, u.name, u.role, p.photo_url, p.verified_at '
      'FROM users u LEFT JOIN profiles p ON p.user_id = u.id '
      'WHERE (u.id = \$1 OR u.id = \$2) AND u.status = \'active\' '
      'ORDER BY CASE WHEN u.id = \$1 THEN 0 ELSE 1 END',
      parameters: [userAId, userBId],
    );
    final latestSessionRows = await _pool.execute(
      'SELECT sp.id, sp.conversation_id, sp.proposed_by, u.name, '
      'sp.starts_at, sp.duration_mins, sp.format, sp.location_text, sp.note, '
      'sp.status, sp.created_at, sp.responded_at '
      'FROM session_proposals sp JOIN users u ON u.id = sp.proposed_by '
      'WHERE sp.conversation_id = \$1 ORDER BY sp.created_at DESC, sp.id DESC '
      'LIMIT 1',
      parameters: [conversationId],
    );
    return InteractionResponse(200, {
      'conversation': {
        'id': row[0],
        'status': row[1],
        'blockedByMe': direction.blockedByMe,
        'blockedByOther': direction.blockedByOther,
        'readOnly':
            row[1] != 'active' ||
            direction.blockedByMe ||
            direction.blockedByOther,
        'request': {
          'id': row[6],
          'status': row[7],
          'subject': row[8] == null
              ? null
              : {'id': row[8], 'name': row[9] ?? row[8]},
        },
        'participants': [
          for (final participant in participantRows)
            _accountSummary(participant),
        ],
        'latestSession': latestSessionRows.isEmpty
            ? null
            : _sessionPayload(latestSessionRows.first),
        'lastMessageAt': _dateTimeText(row[4]),
        'createdAt': _dateTimeText(row[5]),
      },
    });
  }

  Future<InteractionResponse> listMessages({
    required int userId,
    required int conversationId,
    required Map<String, String> query,
  }) async {
    final conversation = await _participantConversation(userId, conversationId);
    if (conversation == null) {
      return _error(404, 'NOT_FOUND', 'Conversation not found.');
    }
    final beforeRaw = (query['before'] ?? '').trim();
    final beforeId = beforeRaw.isEmpty ? null : int.tryParse(beforeRaw);
    if (beforeRaw.isNotEmpty && (beforeId == null || beforeId <= 0)) {
      return _validation({'before': 'Choose a valid message.'});
    }
    final limitValue = _parseInt(
      query['limit'],
      fallback: 30,
      min: 1,
      max: 100,
    );
    if (limitValue.error != null) {
      return _validation({'limit': limitValue.error!});
    }
    final rows = beforeId == null
        ? await _pool.execute(
            'SELECT id, conversation_id, sender_id, type, body, created_at, '
            'read_at FROM messages WHERE conversation_id = \$1 '
            'ORDER BY id DESC LIMIT \$2',
            parameters: [conversationId, limitValue.value + 1],
          )
        : await _pool.execute(
            'SELECT id, conversation_id, sender_id, type, body, created_at, '
            'read_at FROM messages WHERE conversation_id = \$1 AND id < \$2 '
            'ORDER BY id DESC LIMIT \$3',
            parameters: [conversationId, beforeId, limitValue.value + 1],
          );
    final hasMore = rows.length > limitValue.value;
    final pageRows = rows.take(limitValue.value).toList().reversed;
    return InteractionResponse(200, {
      'messages': [for (final row in pageRows) _messagePayload(row)],
      'hasMore': hasMore,
    });
  }

  Future<InteractionResponse> sendMessage({
    required int userId,
    required int conversationId,
    required String ipAddress,
    String? userAgent,
    required Map<String, Object?> body,
  }) async {
    final rawType = body['type']?.toString().trim().toLowerCase() ?? '';
    final type = rawType.isEmpty ? 'text' : rawType;
    final message = body['body']?.toString().trim() ?? '';

    return _pool.runTx((session) async {
      final conversations = await session.execute(
        'SELECT id, user_a_id, user_b_id, status FROM conversations '
        'WHERE id = \$1 FOR UPDATE',
        parameters: [conversationId],
      );
      if (conversations.isEmpty) {
        return _error(404, 'NOT_FOUND', 'Conversation not found.');
      }
      final conversation = conversations.first;
      final userAId = conversation[1] as int;
      final userBId = conversation[2] as int;
      if (userId != userAId && userId != userBId) {
        return _error(404, 'NOT_FOUND', 'Conversation not found.');
      }
      if (conversation[3] != 'active') {
        return _error(403, 'CHAT_LOCKED', 'This conversation is not open.');
      }
      final otherId = userId == userAId ? userBId : userAId;
      if (await isBlockedPair(userId, otherId, session: session)) {
        return _error(
          403,
          'BLOCKED',
          'This conversation is read-only while a block is active.',
        );
      }
      if (type != 'text') {
        return _validation({'type': 'Only text messages are supported in V1.'});
      }
      if (message.isEmpty) {
        return _validation({'body': 'Write a message first.'});
      }
      if (_characterCount(message) > _messageLengthLimit) {
        return _validation({
          'body': 'Keep messages under $_messageLengthLimit characters.',
        });
      }

      final senders = await session.execute(
        'SELECT id, name FROM users WHERE id = \$1 FOR UPDATE',
        parameters: [userId],
      );
      if (senders.isEmpty) {
        return _error(401, 'UNAUTHORIZED', 'Please log in again.');
      }
      final now = _now();
      final recentMessages = await session.execute(
        'SELECT COUNT(*) FROM security_events WHERE event_type = \$1 '
        'AND user_id = \$2 AND created_at >= \$3',
        parameters: ['message_sent', userId, now.subtract(_messageRateWindow)],
      );
      if ((recentMessages.first[0] as int) >= _messageRateLimit) {
        return _error(
          429,
          'RATE_LIMITED',
          'You are sending messages too quickly. Try again shortly.',
        );
      }

      final inserted = await session.execute(
        'INSERT INTO messages '
        '(conversation_id, sender_id, type, body, created_at) '
        'VALUES (\$1, \$2, \'text\', \$3, \$4) RETURNING id',
        parameters: [conversationId, userId, message, now],
      );
      final messageId = inserted.first[0] as int;
      await session.execute(
        'UPDATE conversations SET last_message_at = \$1 WHERE id = \$2',
        parameters: [now, conversationId],
      );
      final senderName = senders.first[1] as String;
      await _insertNotification(
        session,
        userId: otherId,
        type: 'message_received',
        payload: {
          'conversationId': conversationId,
          'messageId': messageId,
          'senderId': userId,
          'senderName': senderName,
          'actorName': senderName,
          'preview': String.fromCharCodes(message.runes.take(120)),
        },
        createdAt: now,
      );
      await _insertSecurityEvent(
        session,
        eventType: 'message_sent',
        userId: userId,
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: 'conversation $conversationId',
        createdAt: now,
      );
      final messageRows = await session.execute(
        'SELECT id, conversation_id, sender_id, type, body, created_at, read_at '
        'FROM messages WHERE id = \$1',
        parameters: [messageId],
      );
      return InteractionResponse(201, {
        'message': _messagePayload(messageRows.first),
      });
    });
  }

  Future<InteractionResponse> markConversationRead({
    required int userId,
    required int conversationId,
    required Map<String, Object?> body,
  }) async {
    final rawLastId = body['lastMessageId'];
    final lastId = rawLastId == null || rawLastId == ''
        ? null
        : _intValue(rawLastId);
    return _pool.runTx((session) async {
      final conversation = await _participantConversation(
        userId,
        conversationId,
        session: session,
      );
      if (conversation == null) {
        return _error(404, 'NOT_FOUND', 'Conversation not found.');
      }
      if (rawLastId != null &&
          rawLastId != '' &&
          (lastId == null || lastId <= 0)) {
        return _validation({'lastMessageId': 'Choose a valid message.'});
      }
      final now = _now();
      if (lastId == null) {
        await session.execute(
          'UPDATE messages SET read_at = \$1 WHERE conversation_id = \$2 '
          'AND sender_id IS NOT NULL AND sender_id <> \$3 AND read_at IS NULL',
          parameters: [now, conversationId, userId],
        );
      } else {
        await session.execute(
          'UPDATE messages SET read_at = \$1 WHERE conversation_id = \$2 '
          'AND sender_id IS NOT NULL AND sender_id <> \$3 AND read_at IS NULL '
          'AND id <= \$4',
          parameters: [now, conversationId, userId, lastId],
        );
      }
      await session.execute(
        'UPDATE notifications SET read_at = \$1 WHERE user_id = \$2 '
        'AND read_at IS NULL AND type IN (\'message_received\', \'request_accepted\') '
        'AND payload ->> \'conversationId\' = \$3',
        parameters: [now, userId, '$conversationId'],
      );
      return const InteractionResponse(204, {});
    });
  }

  Future<InteractionResponse> listNotifications({
    required int userId,
    required Map<String, String> query,
  }) async {
    final pagination = _pagination(query, defaultLimit: 20, maxLimit: 50);
    if (pagination.errors.isNotEmpty) return _validation(pagination.errors);
    final unreadRaw = (query['unread'] ?? '').trim().toLowerCase();
    final unreadOnly = const {'1', 'true', 'yes', 'on'}.contains(unreadRaw);
    final total = await _pool.execute(
      unreadOnly
          ? 'SELECT COUNT(*) FROM notifications WHERE user_id = \$1 '
                'AND read_at IS NULL'
          : 'SELECT COUNT(*) FROM notifications WHERE user_id = \$1',
      parameters: [userId],
    );
    final unread = await _pool.execute(
      'SELECT COUNT(*) FROM notifications WHERE user_id = \$1 '
      'AND read_at IS NULL',
      parameters: [userId],
    );
    final rows = await _pool.execute(
      'SELECT id, type, payload, read_at, created_at FROM notifications '
      'WHERE user_id = \$1${unreadOnly ? ' AND read_at IS NULL' : ''} '
      'ORDER BY created_at DESC, id DESC LIMIT \$2 OFFSET \$3',
      parameters: [
        userId,
        pagination.limit,
        (pagination.page - 1) * pagination.limit,
      ],
    );
    return InteractionResponse(200, {
      'total': total.first[0],
      'unread': unread.first[0],
      'unreadCount': unread.first[0],
      'page': pagination.page,
      'limit': pagination.limit,
      'notifications': [for (final row in rows) _notificationPayload(row)],
    });
  }

  Future<InteractionResponse> markNotificationRead({
    required int userId,
    required int notificationId,
  }) async {
    await _pool.execute(
      'UPDATE notifications SET read_at = \$1 '
      'WHERE id = \$2 AND user_id = \$3 AND read_at IS NULL',
      parameters: [_now(), notificationId, userId],
    );
    return const InteractionResponse(204, {});
  }

  Future<InteractionResponse> markAllNotificationsRead({
    required int userId,
  }) async {
    await _pool.execute(
      'UPDATE notifications SET read_at = \$1 '
      'WHERE user_id = \$2 AND read_at IS NULL',
      parameters: [_now(), userId],
    );
    return const InteractionResponse(204, {});
  }

  Future<bool> isBlockedPair(
    int firstUserId,
    int secondUserId, {
    Session? session,
  }) => block_helpers.isBlockedPair(
    _pool,
    firstUserId,
    secondUserId,
    session: session,
  );

  Future<_BlockDirection> _blockDirection(int userId, int otherId) async {
    final rows = await _pool.execute(
      'SELECT blocker_id, blocked_id FROM blocks WHERE '
      '(blocker_id = \$1 AND blocked_id = \$2) OR '
      '(blocker_id = \$2 AND blocked_id = \$1)',
      parameters: [userId, otherId],
    );
    return _BlockDirection(
      blockedByMe: rows.any((row) => row[0] == userId),
      blockedByOther: rows.any((row) => row[0] == otherId),
    );
  }

  Future<void> _expirePendingRequests(Session session, DateTime now) async {
    await session.execute(
      'UPDATE match_requests SET status = \'expired\', responded_at = \$1, '
      'pending_key = NULL WHERE status = \'pending\' AND expires_at < \$1',
      parameters: [now],
    );
  }

  Future<_RequestProfileState?> _requestProfileState(
    Session session,
    int userId,
  ) async {
    final rows = await session.execute(
      'SELECT p.bio, p.format, p.area_barangay, p.rate_centavos, '
      'p.budget_min_centavos, p.budget_max_centavos, '
      'EXISTS (SELECT 1 FROM profile_subjects ps WHERE ps.profile_id = p.id), '
      'EXISTS (SELECT 1 FROM availability_slots a WHERE a.profile_id = p.id) '
      'FROM profiles p WHERE p.user_id = \$1',
      parameters: [userId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return _RequestProfileState(
      bio: row[0] as String?,
      format: row[1] as String?,
      areaBarangay: row[2] as String?,
      rate: row[3] as int?,
      budgetMin: row[4] as int?,
      budgetMax: row[5] as int?,
      hasSubjects: row[6] as bool,
      hasAvailability: row[7] as bool,
    );
  }

  bool _requiredProfileComplete(_RequestProfileState profile, String role) =>
      (profile.bio ?? '').trim().runes.length >= 10 &&
      profile.format != null &&
      (profile.areaBarangay ?? '').trim().isNotEmpty &&
      profile.hasSubjects &&
      profile.hasAvailability &&
      (role == 'tutor'
          ? profile.rate != null
          : profile.budgetMin != null && profile.budgetMax != null);

  Future<ResultRow?> _loadRequest(Session session, int requestId) async {
    final rows = await session.execute(
      '${_requestSelect()} WHERE r.id = \$1',
      parameters: [requestId],
    );
    return rows.isEmpty ? null : rows.first;
  }

  String _requestSelect() =>
      'SELECT r.id, r.from_user_id, fu.name, '
      'fu.role, fp.photo_url, r.to_user_id, tu.name, tu.role, tp.photo_url, '
      'r.subject_id, s.name, r.message, r.preferred_slots, r.format, '
      'r.status, r.created_at, r.responded_at, r.expires_at, c.id '
      'FROM match_requests r JOIN users fu ON fu.id = r.from_user_id '
      'LEFT JOIN profiles fp ON fp.user_id = fu.id '
      'JOIN users tu ON tu.id = r.to_user_id '
      'LEFT JOIN profiles tp ON tp.user_id = tu.id '
      'LEFT JOIN subjects s ON s.id = r.subject_id '
      'LEFT JOIN conversations c ON c.request_id = r.id';

  Map<String, Object?> _requestPayload(ResultRow row, int viewerId) => {
    'id': row[0],
    'direction': row[1] == viewerId ? 'outgoing' : 'incoming',
    'from': {'id': row[1], 'name': row[2], 'photoUrl': row[4], 'role': row[3]},
    'to': {'id': row[5], 'name': row[6], 'photoUrl': row[8], 'role': row[7]},
    'subject': row[9] == null
        ? null
        : {'id': row[9], 'name': row[10] ?? row[9]},
    'message': row[11],
    'preferredSlots': _jsonList(row[12]),
    'format': row[13],
    'status': row[14],
    'createdAt': _dateTimeText(row[15]),
    'respondedAt': _dateTimeText(row[16]),
    'expiresAt': _dateTimeText(row[17]),
    'conversationId': row[18],
  };

  Map<String, Object?> _conversationListPayload(ResultRow row) {
    final body = (row[15] as String? ?? '').trim();
    final preview = body.length <= 90 ? body : '${body.substring(0, 87)}...';
    final blockedByMe = row[19] as bool;
    final blockedByOther = row[20] as bool;
    return {
      'id': row[0],
      'status': row[1],
      'otherUser': row[8] == null
          ? null
          : {
              'id': row[8],
              'name': row[9],
              'role': row[10],
              'photoUrl': row[11],
              'verified': row[12] != null,
            },
      'subject': row[6] == null
          ? null
          : {'id': row[6], 'name': row[7] ?? row[6]},
      'lastMessage': row[13] == null
          ? null
          : {
              'id': row[13],
              'type': row[14],
              'preview': preview,
              'senderId': row[16],
              'createdAt': _dateTimeText(row[17]),
            },
      'unreadCount': row[18],
      'blockedByMe': blockedByMe,
      'blockedByOther': blockedByOther,
      'readOnly': row[1] != 'active' || blockedByMe || blockedByOther,
      'lastMessageAt': _dateTimeText(row[5] ?? row[17] ?? row[4]),
    };
  }

  Map<String, Object?> _accountSummary(ResultRow row) => {
    'id': row[0],
    'name': row[1],
    'role': row[2],
    'photoUrl': row[3],
    'verified': row[4] != null,
  };

  Map<String, Object?> _sessionPayload(ResultRow row) => {
    'id': row[0],
    'conversationId': row[1],
    'proposedBy': row[2],
    'proposedByName': row[3],
    'startsAt': _dateTimeText(row[4]),
    'durationMins': row[5],
    'format': row[6],
    'location': row[7],
    'note': row[8],
    'status': row[9],
    'createdAt': _dateTimeText(row[10]),
    'respondedAt': _dateTimeText(row[11]),
  };

  Map<String, Object?> _messagePayload(ResultRow row) => {
    'id': row[0],
    'conversationId': row[1],
    'senderId': row[2],
    'type': row[3],
    'body': row[4],
    'createdAt': _dateTimeText(row[5]),
    'readAt': _dateTimeText(row[6]),
  };

  Map<String, Object?> _notificationPayload(ResultRow row) => {
    'id': row[0],
    'type': row[1],
    'payload': _jsonObject(row[2]),
    'readAt': _dateTimeText(row[3]),
    'createdAt': _dateTimeText(row[4]),
  };

  Future<ResultRow?> _participantConversation(
    int userId,
    int conversationId, {
    Session? session,
  }) async {
    final rows = session == null
        ? await _pool.execute(
            'SELECT id, user_a_id, user_b_id FROM conversations WHERE id = \$1 '
            'AND (user_a_id = \$2 OR user_b_id = \$2)',
            parameters: [conversationId, userId],
          )
        : await session.execute(
            'SELECT id, user_a_id, user_b_id FROM conversations WHERE id = \$1 '
            'AND (user_a_id = \$2 OR user_b_id = \$2)',
            parameters: [conversationId, userId],
          );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> _insertNotification(
    Session session, {
    required int userId,
    required String type,
    required Map<String, Object?> payload,
    required DateTime createdAt,
  }) async {
    await session.execute(
      'INSERT INTO notifications (user_id, type, payload, created_at) '
      'VALUES (\$1, \$2, \$3::jsonb, \$4)',
      parameters: [userId, type, jsonEncode(payload), createdAt],
    );
  }

  Future<void> _insertSecurityEvent(
    Session session, {
    required String eventType,
    required int userId,
    required String ipAddress,
    String? userAgent,
    String? details,
    required DateTime createdAt,
  }) async {
    await session.execute(
      'INSERT INTO security_events '
      '(event_type, user_id, ip_address, user_agent, details, created_at) '
      'VALUES (\$1, \$2, \$3, \$4, \$5, \$6)',
      parameters: [eventType, userId, ipAddress, userAgent, details, createdAt],
    );
  }

  static _ParsedSlots _parseRequestSlots(Object? value) {
    if (value == null || value == '') return const _ParsedSlots([]);
    if (value is! List) {
      return const _ParsedSlots([], error: 'Choose valid availability.');
    }
    final result = <Map<String, String>>[];
    for (final item in value.take(8)) {
      if (item is! Map) {
        return const _ParsedSlots([], error: 'Choose valid availability.');
      }
      final day = _string(item['day']).trim().toLowerCase();
      final start = _string(item['start']).trim();
      final end = _string(item['end']).trim();
      final startMinutes = _minutes(start);
      final endMinutes = _minutes(end);
      if (!_days.contains(day) ||
          startMinutes == null ||
          endMinutes == null ||
          startMinutes >= endMinutes) {
        return const _ParsedSlots([], error: 'Choose valid availability.');
      }
      result.add({'day': day, 'start': start, 'end': end});
    }
    return _ParsedSlots(result);
  }

  static int? _minutes(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 24 || minute > 59 || (hour == 24 && minute != 0)) return null;
    return hour * 60 + minute;
  }

  static int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String _string(Object? value) => value is String ? value : '';

  static int _characterCount(String value) => value.runes.length;

  DateTime _now() => _clock().toUtc();

  static String? _dateTimeText(Object? value) {
    if (value is! DateTime) return null;
    return value.toUtc().toIso8601String().replaceFirst(
      RegExp(r'\.000Z$'),
      'Z',
    );
  }

  static Object? _jsonList(Object? value) {
    if (value is List) return value;
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded;
      } on FormatException {
        return [];
      }
    }
    return [];
  }

  static Map<String, Object?> _jsonObject(Object? value) {
    if (value is Map) return Map<String, Object?>.from(value);
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return Map<String, Object?>.from(decoded);
      } on FormatException {
        return {};
      }
    }
    return {};
  }

  static _Pagination _pagination(
    Map<String, String> query, {
    required int defaultLimit,
    required int maxLimit,
  }) {
    final errors = <String, String>{};
    final page = _parseInt(query['page'], fallback: 1, min: 1);
    if (page.error != null) errors['page'] = page.error!;
    final limit = _parseInt(
      query['limit'],
      fallback: defaultLimit,
      min: 1,
      max: maxLimit,
    );
    if (limit.error != null) errors['limit'] = limit.error!;
    return _Pagination(page: page.value, limit: limit.value, errors: errors);
  }

  static _ParsedInt _parseInt(
    String? raw, {
    required int fallback,
    required int min,
    int? max,
  }) {
    if (raw == null || raw.trim().isEmpty) return _ParsedInt(fallback);
    final value = int.tryParse(raw.trim());
    if (value == null) {
      return _ParsedInt(fallback, error: 'Enter a whole number.');
    }
    if (value < min) {
      return _ParsedInt(fallback, error: 'Enter a value of at least $min.');
    }
    if (max != null && value > max) {
      return _ParsedInt(fallback, error: 'Enter a value no higher than $max.');
    }
    return _ParsedInt(value);
  }

  static InteractionResponse _validation(
    Map<String, String> fields, {
    String message = 'Please check the highlighted fields.',
  }) => InteractionResponse(400, {
    'error': {'code': 'VALIDATION_ERROR', 'message': message, 'fields': fields},
  });

  static InteractionResponse _error(int status, String code, String message) =>
      InteractionResponse(status, {
        'error': {'code': code, 'message': message},
      });
}

class _RequestProfileState {
  const _RequestProfileState({
    required this.bio,
    required this.format,
    required this.areaBarangay,
    required this.rate,
    required this.budgetMin,
    required this.budgetMax,
    required this.hasSubjects,
    required this.hasAvailability,
  });

  final String? bio;
  final String? format;
  final String? areaBarangay;
  final int? rate;
  final int? budgetMin;
  final int? budgetMax;
  final bool hasSubjects;
  final bool hasAvailability;
}

class _ParsedSlots {
  const _ParsedSlots(this.slots, {this.error});

  final List<Map<String, String>> slots;
  final String? error;
}

class _Pagination {
  const _Pagination({
    required this.page,
    required this.limit,
    required this.errors,
  });

  final int page;
  final int limit;
  final Map<String, String> errors;
}

class _ParsedInt {
  const _ParsedInt(this.value, {this.error});

  final int value;
  final String? error;
}

class _BlockDirection {
  const _BlockDirection({
    required this.blockedByMe,
    required this.blockedByOther,
  });

  final bool blockedByMe;
  final bool blockedByOther;
}
