import 'package:postgres/postgres.dart';

import '../analytics/analytics_rules.dart';
import 'block_helpers.dart' as block_helpers;

class SafetyResponse {
  const SafetyResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}

class SafetyService {
  SafetyService({
    required Pool<Object?> pool,
    DateTime Function()? clock,
    Future<void> Function(Session session)? afterReportInserted,
  }) : _pool = pool,
       _clock = clock ?? (() => DateTime.now().toUtc()),
       _afterReportInserted = afterReportInserted;

  final Pool<Object?> _pool;
  final DateTime Function() _clock;
  final Future<void> Function(Session session)? _afterReportInserted;

  static const _reportReasons = {
    'harassment',
    'spam',
    'impersonation',
    'inappropriate',
    'no_show',
    'other',
  };

  Future<SafetyResponse> createReport({
    required int userId,
    required Map<String, Object?> body,
  }) async {
    final reportedUserId = _intValue(
      body['reportedUserId'] ?? body['reported_user_id'],
    );
    if (reportedUserId == null || reportedUserId <= 0) {
      return _validation({'reportedUserId': 'Choose a valid person.'});
    }
    final conversationId = _optionalId(
      body['conversationId'] ?? body['conversation_id'],
      'conversationId',
    );
    if (conversationId.error != null) {
      return _validation({'conversationId': conversationId.error!});
    }
    return _pool.runTx((session) async {
      final targetError = await _validateReportTarget(
        session,
        userId: userId,
        reportedUserId: reportedUserId,
      );
      if (targetError != null) return targetError;
      if (conversationId.value != null) {
        final conversationError = await _validateReportConversation(
          session,
          userId: userId,
          reportedUserId: reportedUserId,
          conversationId: conversationId.value!,
        );
        if (conversationError != null) return conversationError;
      }
      final request = _parseReportBody(body);
      if (request.error != null) return _validation(request.error!);
      return _saveReport(
        session,
        userId: userId,
        reportedUserId: reportedUserId,
        conversationId: conversationId.value,
        request: request,
      );
    });
  }

  Future<SafetyResponse> reportConversation({
    required int userId,
    required int conversationId,
    required Map<String, Object?> body,
  }) async {
    return _pool.runTx((session) async {
      final conversations = await session.execute(
        'SELECT user_a_id, user_b_id FROM conversations WHERE id = \$1 '
        'AND (user_a_id = \$2 OR user_b_id = \$2)',
        parameters: [conversationId, userId],
      );
      if (conversations.isEmpty) {
        return _error(404, 'NOT_FOUND', 'Conversation not found.');
      }
      final row = conversations.first;
      final reportedUserId = row[0] == userId ? row[1] as int : row[0] as int;
      final targetError = await _validateReportTarget(
        session,
        userId: userId,
        reportedUserId: reportedUserId,
      );
      if (targetError != null) return targetError;
      final request = _parseReportBody(body);
      if (request.error != null) return _validation(request.error!);
      return _saveReport(
        session,
        userId: userId,
        reportedUserId: reportedUserId,
        conversationId: conversationId,
        request: request,
      );
    });
  }

  Future<SafetyResponse> blockUser({
    required int userId,
    required int otherUserId,
  }) async {
    if (userId == otherUserId) {
      return _validation({'userId': 'You cannot block yourself.'});
    }
    return _pool.runTx((session) async {
      final targetError = await _lockAndValidatePair(
        session,
        userId: userId,
        otherUserId: otherUserId,
      );
      if (targetError != null) return targetError;
      await _applyBlock(
        session,
        userId: userId,
        otherUserId: otherUserId,
        createdAt: _now(),
      );
      return const SafetyResponse(204, {});
    });
  }

  Future<SafetyResponse> blockConversation({
    required int userId,
    required int conversationId,
  }) async {
    final rows = await _pool.execute(
      'SELECT user_a_id, user_b_id FROM conversations WHERE id = \$1 '
      'AND (user_a_id = \$2 OR user_b_id = \$2)',
      parameters: [conversationId, userId],
    );
    if (rows.isEmpty)
      return _error(404, 'NOT_FOUND', 'Conversation not found.');
    final row = rows.first;
    final otherUserId = row[0] == userId ? row[1] as int : row[0] as int;
    return blockUser(userId: userId, otherUserId: otherUserId);
  }

  Future<SafetyResponse> unblockUser({
    required int userId,
    required int otherUserId,
  }) async {
    if (userId == otherUserId) {
      return _validation({'userId': 'You cannot unblock yourself.'});
    }
    return _pool.runTx((session) async {
      final now = _now();
      await session.execute(
        'DELETE FROM blocks WHERE blocker_id = \$1 AND blocked_id = \$2',
        parameters: [userId, otherUserId],
      );
      final reverse = await session.execute(
        'SELECT 1 FROM blocks WHERE blocker_id = \$1 AND blocked_id = \$2',
        parameters: [otherUserId, userId],
      );
      if (reverse.isEmpty) {
        await session.execute(
          'UPDATE conversations SET status = \'active\' WHERE status = \'blocked\' '
          'AND ((user_a_id = \$1 AND user_b_id = \$2) OR '
          '(user_a_id = \$2 AND user_b_id = \$1))',
          parameters: [userId, otherUserId],
        );
      }
      await insertAnalyticsEvent(
        session: session,
        userId: userId,
        name: 'block_removed',
        payload: {'blockedUserId': otherUserId},
        createdAt: now,
      );
      return const SafetyResponse(204, {});
    });
  }

  Future<SafetyResponse> listBlocks({required int userId}) async {
    final rows = await _pool.execute(
      'SELECT b.blocked_id, u.name, u.role, p.photo_url, b.created_at '
      'FROM blocks b JOIN users u ON u.id = b.blocked_id '
      'LEFT JOIN profiles p ON p.user_id = u.id '
      'WHERE b.blocker_id = \$1 AND u.status = \'active\' '
      'ORDER BY b.created_at DESC, b.blocked_id DESC',
      parameters: [userId],
    );
    return SafetyResponse(200, {
      'blocks': [
        for (final row in rows)
          {
            'userId': row[0],
            'name': row[1],
            'role': row[2],
            'photoUrl': row[3],
            'blockedAt': _dateTimeText(row[4]),
          },
      ],
    });
  }

  Future<bool> isBlockedPair(int userId, int otherUserId, {Session? session}) =>
      block_helpers.isBlockedPair(_pool, userId, otherUserId, session: session);

  Future<SafetyResponse?> _validateReportTarget(
    Session session, {
    required int userId,
    required int reportedUserId,
  }) async {
    if (reportedUserId == userId) {
      return _validation({'reportedUserId': 'You cannot report yourself.'});
    }
    final targetError = await _lockAndValidatePair(
      session,
      userId: userId,
      otherUserId: reportedUserId,
    );
    if (targetError != null) return targetError;
    if (await isBlockedPair(userId, reportedUserId, session: session)) {
      return _error(
        403,
        'BLOCKED',
        'You cannot report this person while a block is active.',
      );
    }
    return null;
  }

  Future<SafetyResponse?> _validateReportConversation(
    Session session, {
    required int userId,
    required int reportedUserId,
    required int conversationId,
  }) async {
    final rows = await session.execute(
      'SELECT user_a_id, user_b_id FROM conversations WHERE id = \$1 '
      'AND (user_a_id = \$2 OR user_b_id = \$2) FOR UPDATE',
      parameters: [conversationId, userId],
    );
    if (rows.isEmpty) {
      return _error(404, 'NOT_FOUND', 'Conversation not found.');
    }
    final row = rows.first;
    final other = row[0] == userId ? row[1] : row[0];
    if (other != reportedUserId) {
      return _validation({
        'reportedUserId': 'Choose the other participant in this conversation.',
      });
    }
    return null;
  }

  Future<SafetyResponse> _saveReport(
    Session session, {
    required int userId,
    required int reportedUserId,
    required int? conversationId,
    required _ReportBody request,
  }) async {
    final now = _now();
    final inserted = await session.execute(
      'INSERT INTO reports '
      '(reporter_id, reported_user_id, reason, details, conversation_id, '
      'status, created_at) '
      'VALUES (\$1, \$2, \$3, \$4, \$5, \'open\', \$6) RETURNING id',
      parameters: [
        userId,
        reportedUserId,
        request.reason,
        request.details.isEmpty ? null : request.details,
        conversationId,
        now,
      ],
    );
    final reportId = inserted.first[0] as int;
    if (request.blockReportedUser) {
      final hook = _afterReportInserted;
      if (hook != null) await hook(session);
      await _applyBlock(
        session,
        userId: userId,
        otherUserId: reportedUserId,
        createdAt: now,
      );
    }
    await insertAnalyticsEvent(
      session: session,
      userId: userId,
      name: 'report_submitted',
      payload: {
        'reportId': reportId,
        'reason': request.reason,
        'conversationId': conversationId,
      },
      createdAt: now,
    );
    return SafetyResponse(201, {'reportId': reportId, 'status': 'open'});
  }

  Future<SafetyResponse?> _lockAndValidatePair(
    Session session, {
    required int userId,
    required int otherUserId,
  }) async {
    final rows = await session.execute(
      'SELECT id, status FROM users WHERE id IN (\$1, \$2) ORDER BY id FOR UPDATE',
      parameters: [userId, otherUserId],
    );
    final target = rows.where((row) => row[0] == otherUserId);
    if (target.isEmpty || target.first[1] != 'active') {
      return _error(404, 'NOT_FOUND', 'That account was not found.');
    }
    return null;
  }

  Future<void> _applyBlock(
    Session session, {
    required int userId,
    required int otherUserId,
    required DateTime createdAt,
  }) async {
    await session.execute(
      'INSERT INTO blocks (blocker_id, blocked_id, created_at) '
      'VALUES (\$1, \$2, \$3) ON CONFLICT (blocker_id, blocked_id) DO NOTHING',
      parameters: [userId, otherUserId, createdAt],
    );
    await session.execute(
      'UPDATE conversations SET status = \'blocked\' WHERE status = \'active\' '
      'AND ((user_a_id = \$1 AND user_b_id = \$2) OR '
      '(user_a_id = \$2 AND user_b_id = \$1))',
      parameters: [userId, otherUserId],
    );
    await session.execute(
      'UPDATE match_requests SET status = \'cancelled\', responded_at = \$1, '
      'pending_key = NULL WHERE status = \'pending\' AND '
      '((from_user_id = \$2 AND to_user_id = \$3) OR '
      '(from_user_id = \$3 AND to_user_id = \$2))',
      parameters: [createdAt, userId, otherUserId],
    );
    await insertAnalyticsEvent(
      session: session,
      userId: userId,
      name: 'block_created',
      payload: {'blockedUserId': otherUserId},
      createdAt: createdAt,
    );
  }

  static _ReportBody _parseReportBody(Map<String, Object?> body) {
    final reason = _string(body['reason']).trim().toLowerCase();
    final details = _string(body['details']).trim();
    final block = body['block'];
    final errors = <String, String>{};
    if (!_reportReasons.contains(reason)) {
      errors['reason'] = 'Choose a valid report reason.';
    }
    if (_length(details) > 1000) {
      errors['details'] = 'Keep the details under 1000 characters.';
    }
    if (block != null && block is! bool) {
      errors['block'] = 'Choose true or false.';
    }
    return _ReportBody(
      reason: reason,
      details: details,
      blockReportedUser: block == true,
      error: errors.isEmpty ? null : errors,
    );
  }

  static _OptionalId _optionalId(Object? value, String field) {
    if (value == null || value == '') return const _OptionalId(null);
    final id = _intValue(value);
    if (id == null || id <= 0) {
      return _OptionalId(null, error: 'Choose a valid conversation.');
    }
    return _OptionalId(id);
  }

  DateTime _now() => _clock().toUtc();

  static String _string(Object? value) => value?.toString() ?? '';

  static int _length(String value) => value.runes.length;

  static int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String? _dateTimeText(Object? value) {
    if (value is! DateTime) return null;
    return value.toUtc().toIso8601String().replaceFirst(
      RegExp(r'\.000Z$'),
      'Z',
    );
  }

  static SafetyResponse _validation(Map<String, String> fields) =>
      SafetyResponse(400, {
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Please check the highlighted fields.',
          'fields': fields,
        },
      });

  static SafetyResponse _error(int status, String code, String message) =>
      SafetyResponse(status, {
        'error': {'code': code, 'message': message},
      });
}

class _ReportBody {
  const _ReportBody({
    required this.reason,
    required this.details,
    required this.blockReportedUser,
    this.error,
  });

  final String reason;
  final String details;
  final bool blockReportedUser;
  final Map<String, String>? error;
}

class _OptionalId {
  const _OptionalId(this.value, {this.error});

  final int? value;
  final String? error;
}
