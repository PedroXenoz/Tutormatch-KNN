import 'dart:convert';

import 'package:postgres/postgres.dart';

import '../analytics/analytics_rules.dart';
import '../safety/block_helpers.dart';

class SessionResponse {
  const SessionResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class SessionService {
  SessionService({required Pool<Object?> pool, DateTime Function()? clock})
    : _pool = pool,
      _clock = clock ?? (() => DateTime.now().toUtc());

  final Pool<Object?> _pool;
  final DateTime Function() _clock;

  static const _durations = {30, 60, 90, 120};
  static const _formats = {'online', 'in_person', 'both'};
  static const _activeProposalStatuses = {'proposed', 'rescheduled'};
  static const _actions = {
    'accept',
    'decline',
    'reschedule',
    'cancel',
    'complete',
  };
  static const _sessionFields =
      'sp.id, sp.conversation_id, sp.proposed_by, proposer.name, '
      'sp.starts_at, sp.duration_mins, sp.format, sp.location_text, sp.note, '
      'sp.status, sp.created_at, sp.responded_at';

  Future<SessionResponse> create({
    required int userId,
    required Map<String, Object?> body,
  }) async {
    final conversationId = _intValue(
      body['conversationId'] ?? body['conversation_id'],
    );
    if (conversationId == null || conversationId <= 0) {
      return _validation({'conversationId': 'Choose a valid conversation.'});
    }

    final startsAt = _parseDateTime(body['startsAt'] ?? body['starts_at']);
    final duration = _intValue(body['durationMins'] ?? body['duration_mins']);
    final format = _string(body['format']).trim().toLowerCase();
    final location = _string(body['location']).trim();
    final note = _string(body['note']).trim();
    final fields = <String, String>{};
    final now = _now();
    if (startsAt == null) {
      fields['startsAt'] = 'Choose a valid date and time.';
    } else if (!startsAt.isAfter(now)) {
      fields['startsAt'] = 'Choose a future date and time.';
    }
    if (!_durations.contains(duration)) {
      fields['durationMins'] = 'Choose 30, 60, 90, or 120 minutes.';
    }
    if (!_formats.contains(format)) {
      fields['format'] = 'Choose a valid session format.';
    }
    if (_length(location) > 200) {
      fields['location'] = 'Keep the location under 200 characters.';
    }
    if (_length(note) > 500) {
      fields['note'] = 'Keep the note under 500 characters.';
    }
    if (fields.isNotEmpty) return _validation(fields);

    final proposedStartsAt = startsAt!;
    final proposedDuration = duration!;
    return _pool.runTx((session) async {
      final conversations = await session.execute(
        'SELECT c.id, c.user_a_id, c.user_b_id, c.status, r.subject_id, '
        's.name, actor.name FROM conversations c '
        'JOIN match_requests r ON r.id = c.request_id '
        'LEFT JOIN subjects s ON s.id = r.subject_id '
        'JOIN users actor ON actor.id = \$1 '
        'WHERE c.id = \$2 AND (c.user_a_id = \$1 OR c.user_b_id = \$1) '
        'FOR UPDATE OF c',
        parameters: [userId, conversationId],
      );
      if (conversations.isEmpty) {
        return _error(404, 'NOT_FOUND', 'Conversation not found.');
      }
      final conversation = conversations.first;
      if (conversation[3] != 'active') {
        return _error(
          403,
          'CHAT_LOCKED',
          'Session proposals require an open conversation.',
        );
      }
      final otherId = conversation[1] == userId
          ? conversation[2] as int
          : conversation[1] as int;
      if (await _isBlockedPair(session, userId, otherId)) {
        return _error(
          403,
          'BLOCKED',
          'This conversation is read-only while a block is active.',
        );
      }
      final pending = await session.execute(
        'SELECT id FROM session_proposals WHERE conversation_id = \$1 '
        'AND status IN (\'proposed\', \'rescheduled\') LIMIT 1',
        parameters: [conversationId],
      );
      if (pending.isNotEmpty) {
        return _error(
          409,
          'CONFLICT',
          'There is already a session waiting for a response.',
        );
      }

      final inserted = await session.execute(
        'INSERT INTO session_proposals '
        '(conversation_id, proposed_by, starts_at, duration_mins, format, '
        'location_text, note, status, created_at) '
        'VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7, \'proposed\', \$8) '
        'RETURNING id',
        parameters: [
          conversationId,
          userId,
          proposedStartsAt,
          proposedDuration,
          format,
          location.isEmpty ? null : location,
          note.isEmpty ? null : note,
          now,
        ],
      );
      final sessionId = inserted.first[0] as int;
      final actorName = conversation[6] as String;
      await _insertNotification(
        session,
        userId: otherId,
        type: 'session_proposed',
        payload: {
          'sessionId': sessionId,
          'conversationId': conversationId,
          'startsAt': _dateTimeText(proposedStartsAt),
          'actorName': actorName,
          'subjectName': conversation[5],
        },
        createdAt: now,
      );
      await _insertSystemMessage(
        session,
        conversationId: conversationId,
        body:
            '$actorName proposed a session for '
            '${_sessionTimeText(proposedStartsAt)}.',
        createdAt: now,
      );
      await insertAnalyticsEvent(
        session: session,
        userId: userId,
        name: 'session_proposed',
        payload: {
          'sessionId': sessionId,
          'conversationId': conversationId,
          'durationMins': proposedDuration,
          'format': format,
        },
        createdAt: now,
      );
      final rows = await _loadSession(session, sessionId);
      return SessionResponse(201, {'session': _sessionPayload(rows!.first)});
    });
  }

  Future<SessionResponse> list({
    required int userId,
    required Map<String, String> query,
  }) async {
    final fromText = (query['from'] ?? '').trim();
    final toText = (query['to'] ?? '').trim();
    final fromDate = _parseDate(fromText);
    final toDate = _parseDate(toText);
    final fields = <String, String>{};
    if (fromText.isNotEmpty && fromDate == null) {
      fields['from'] = 'Use YYYY-MM-DD.';
    }
    if (toText.isNotEmpty && toDate == null) {
      fields['to'] = 'Use YYYY-MM-DD.';
    }
    if (fromDate != null && toDate != null && fromDate.isAfter(toDate)) {
      fields['to'] = 'The end date must be after the start date.';
    }
    if (fields.isNotEmpty) return _validation(fields);

    final where = StringBuffer('(c.user_a_id = \$1 OR c.user_b_id = \$1)');
    final parameters = <Object?>[userId];
    if (fromDate != null) {
      parameters.add(fromDate);
      where.write(' AND sp.starts_at >= \$${parameters.length}');
    }
    if (toDate != null) {
      parameters.add(toDate.add(const Duration(days: 1)));
      where.write(' AND sp.starts_at < \$${parameters.length}');
    }
    final rows = await _pool.execute(
      'SELECT $_sessionFields, c.user_a_id, c.user_b_id, other.id, '
      'other.role, other.name, otherProfile.photo_url, otherProfile.verified_at '
      'FROM session_proposals sp '
      'JOIN conversations c ON c.id = sp.conversation_id '
      'JOIN users proposer ON proposer.id = sp.proposed_by '
      'LEFT JOIN users other ON other.id = CASE WHEN c.user_a_id = \$1 '
      'THEN c.user_b_id ELSE c.user_a_id END AND other.status = \'active\' '
      'LEFT JOIN profiles otherProfile ON otherProfile.user_id = other.id '
      'WHERE $where ORDER BY sp.starts_at ASC, sp.id DESC LIMIT 100',
      parameters: parameters,
    );
    return SessionResponse(200, {
      'sessions': [
        for (final row in rows)
          {
            ..._sessionPayload(row),
            'otherUser': row[14] == null
                ? null
                : {
                    'id': row[14],
                    'role': row[15],
                    'name': row[16],
                    'photoUrl': row[17],
                    'verified': row[18] != null,
                  },
          },
      ],
    });
  }

  Future<SessionResponse> update({
    required int userId,
    required int sessionId,
    required Map<String, Object?> body,
  }) async {
    final action = _string(body['action']).trim().toLowerCase();
    return _pool.runTx((session) async {
      final rows = await session.execute(
        'SELECT $_sessionFields, c.user_a_id, c.user_b_id, c.status '
        'FROM session_proposals sp '
        'JOIN conversations c ON c.id = sp.conversation_id '
        'JOIN users proposer ON proposer.id = sp.proposed_by '
        'WHERE sp.id = \$1 FOR UPDATE OF c, sp',
        parameters: [sessionId],
      );
      if (rows.isEmpty) return _error(404, 'NOT_FOUND', 'Session not found.');
      final row = rows.first;
      final userAId = row[12] as int;
      final userBId = row[13] as int;
      if (userId != userAId && userId != userBId) {
        return _error(404, 'NOT_FOUND', 'Session not found.');
      }
      if (!_actions.contains(action)) {
        return _validation({'action': 'Choose a valid session action.'});
      }
      final otherId = userId == userAId ? userBId : userAId;
      if (await _isBlockedPair(session, userId, otherId) &&
          action != 'decline' &&
          action != 'cancel') {
        return _error(
          403,
          'BLOCKED',
          'This conversation is read-only while a block is active.',
        );
      }
      final status = row[9] as String;
      final proposerId = row[2] as int;
      if (action == 'accept' || action == 'decline') {
        if (proposerId == userId) {
          return _error(
            403,
            'FORBIDDEN',
            'Only the other participant can accept or decline.',
          );
        }
        if (!_activeProposalStatuses.contains(status)) {
          return _error(
            409,
            'CONFLICT',
            'This session is no longer waiting for a response.',
          );
        }
      } else if (action == 'reschedule' &&
          !{..._activeProposalStatuses, 'accepted'}.contains(status)) {
        return _error(409, 'CONFLICT', 'This session cannot be rescheduled.');
      } else if (action == 'cancel' &&
          {'cancelled', 'completed', 'declined'}.contains(status)) {
        return _error(409, 'CONFLICT', 'This session cannot be cancelled.');
      } else if (action == 'complete' && status != 'accepted') {
        return _error(
          409,
          'CONFLICT',
          'Only an accepted session can be completed.',
        );
      }

      final now = _now();
      var startsAt = row[4] as DateTime;
      var duration = row[5] as int;
      if (action == 'reschedule') {
        final parsed = _parseDateTime(body['startsAt'] ?? body['starts_at']);
        final fields = <String, String>{};
        if (parsed == null) {
          fields['startsAt'] = 'Choose a valid date and time.';
        } else if (!parsed.isAfter(now)) {
          fields['startsAt'] = 'Choose a future date and time.';
        }
        final rawDuration = body['durationMins'] ?? body['duration_mins'];
        if (rawDuration != null && rawDuration != '') {
          duration = _intValue(rawDuration) ?? -1;
        }
        if (!_durations.contains(duration)) {
          fields['durationMins'] = 'Choose 30, 60, 90, or 120 minutes.';
        }
        if (fields.isNotEmpty) return _validation(fields);
        startsAt = parsed!;
      }

      final newStatus = switch (action) {
        'accept' => 'accepted',
        'decline' => 'declined',
        'reschedule' => 'rescheduled',
        'cancel' => 'cancelled',
        _ => 'completed',
      };
      final actor = await session.execute(
        'SELECT name FROM users WHERE id = \$1',
        parameters: [userId],
      );
      final actorName = actor.first[0] as String;
      final conversationId = row[1] as int;
      final statusUpdate = await session.execute(
        'UPDATE session_proposals SET starts_at = \$1, duration_mins = \$2, '
        'status = \$3, responded_at = \$4 WHERE id = \$5 AND status = \$6 '
        'RETURNING id',
        parameters: [startsAt, duration, newStatus, now, sessionId, status],
      );
      if (statusUpdate.isEmpty) {
        return _error(
          409,
          'CONFLICT',
          'This session changed. Refresh and try again.',
        );
      }

      final notificationType =
          'session_${newStatus == 'completed' ? 'completed' : newStatus}';
      await _insertNotification(
        session,
        userId: otherId,
        type: notificationType,
        payload: {
          'sessionId': sessionId,
          'conversationId': conversationId,
          'startsAt': _dateTimeText(startsAt),
          'actorName': actorName,
          'status': newStatus,
        },
        createdAt: now,
      );
      await _insertSystemMessage(
        session,
        conversationId: conversationId,
        body: _systemMessage(action, actorName, startsAt),
        createdAt: now,
      );
      await session.execute(
        'UPDATE notifications SET read_at = \$1 WHERE user_id = \$2 '
        'AND read_at IS NULL AND payload ->> \'sessionId\' = \$3',
        parameters: [now, userId, '$sessionId'],
      );
      await insertAnalyticsEvent(
        session: session,
        userId: userId,
        name: notificationType,
        payload: {
          'sessionId': sessionId,
          'conversationId': conversationId,
          'status': newStatus,
        },
        createdAt: now,
      );
      final updated = await _loadSession(session, sessionId);
      return SessionResponse(200, {'session': _sessionPayload(updated!.first)});
    });
  }

  Future<Result?> _loadSession(Session session, int sessionId) async {
    final rows = await session.execute(
      'SELECT $_sessionFields FROM session_proposals sp '
      'JOIN users proposer ON proposer.id = sp.proposed_by WHERE sp.id = \$1',
      parameters: [sessionId],
    );
    return rows;
  }

  Future<bool> _isBlockedPair(Session session, int userId, int otherId) =>
      isBlockedPair(_pool, userId, otherId, session: session);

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

  Future<void> _insertSystemMessage(
    Session session, {
    required int conversationId,
    required String body,
    required DateTime createdAt,
  }) async {
    await session.execute(
      'INSERT INTO messages '
      '(conversation_id, sender_id, type, body, created_at) '
      'VALUES (\$1, NULL, \'system\', \$2, \$3)',
      parameters: [conversationId, body, createdAt],
    );
    await session.execute(
      'UPDATE conversations SET last_message_at = \$1 WHERE id = \$2',
      parameters: [createdAt, conversationId],
    );
  }

  DateTime _now() => _clock().toUtc();

  static String _systemMessage(
    String action,
    String actorName,
    DateTime startsAt,
  ) => switch (action) {
    'accept' => '$actorName accepted the session.',
    'decline' => '$actorName declined the session.',
    'reschedule' =>
      '$actorName rescheduled the session to ${_sessionTimeText(startsAt)}.',
    'cancel' => '$actorName cancelled the session.',
    _ => '$actorName marked the session complete.',
  };

  static String _sessionTimeText(DateTime value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final utc = value.toUtc();
    final hour12 = utc.hour % 12 == 0 ? 12 : utc.hour % 12;
    final minute = utc.minute.toString().padLeft(2, '0');
    final period = utc.hour < 12 ? 'AM' : 'PM';
    return '${months[utc.month - 1]} ${utc.day}, ${utc.year} '
        '$hour12:$minute $period UTC';
  }

  static Map<String, Object?> _sessionPayload(ResultRow row) => {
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

  static DateTime? _parseDateTime(Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    try {
      final includesZone = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$').hasMatch(text);
      return DateTime.parse(includesZone ? text : '${text}Z').toUtc();
    } on FormatException {
      return null;
    }
  }

  static DateTime? _parseDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final parsed = DateTime.tryParse('${value}T00:00:00Z');
    if (parsed == null || _dateText(parsed) != value) return null;
    return parsed;
  }

  static int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static int _length(String value) => value.runes.length;

  static String? _dateTimeText(Object? value) {
    if (value is! DateTime) return null;
    return value.toUtc().toIso8601String().replaceFirst(
      RegExp(r'\.000Z$'),
      'Z',
    );
  }

  static String _dateText(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static SessionResponse _validation(Map<String, String> fields) =>
      SessionResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });

  static SessionResponse _error(int status, String code, String message) =>
      SessionResponse(status, {
        'error': {'code': code, 'message': message},
      });
}
