import 'dart:convert';
import 'dart:math' as math;

import 'package:postgres/postgres.dart';

const analyticsEventNames = <String>{
  'search_submitted',
  'result_clicked',
  'profile_viewed',
  'request_sent',
  'request_accepted',
  'request_declined',
  'request_cancelled',
  'message_sent',
  'session_proposed',
  'session_accepted',
  'session_declined',
  'session_rescheduled',
  'session_completed',
  'session_cancelled',
  'report_submitted',
  'block_created',
  'block_removed',
};

const _forbiddenPayloadKeys = <String>{
  'email',
  'password',
  'password_hash',
  'passwordhash',
  'birthdate',
  'body',
  'message',
  'token',
  'address',
  'exact_location',
  'exactlocation',
  'latitude',
  'longitude',
  'coarse_geohash',
  'coarsegeohash',
  'verification_document',
  'verificationdocument',
  'name',
  'first_name',
  'firstname',
  'last_name',
  'lastname',
  'phone',
  'phone_number',
  'phonenumber',
  'ip_address',
  'ipaddress',
  'user_agent',
  'useragent',
};

const analyticsPayloadMaxBytes = 4000;

Object? cleanAnalyticsPayload(Object? value, {int depth = 0}) {
  if (depth > 3) return null;
  if (value is Map) {
    final cleaned = <String, Object?>{};
    for (final entry in value.entries.take(30)) {
      final key = entry.key.toString().trim();
      if (key.isEmpty) continue;
      final boundedKey = key.substring(0, math.min(60, key.length));
      if (_forbiddenPayloadKeys.contains(boundedKey.toLowerCase())) continue;
      final item = cleanAnalyticsPayload(entry.value, depth: depth + 1);
      if (item != null) cleaned[boundedKey] = item;
    }
    return cleaned;
  }
  if (value is List) {
    return [
      for (final entry in value.take(20))
        if (cleanAnalyticsPayload(entry, depth: depth + 1) case final item?)
          item,
    ];
  }
  if (value is bool || value is int) return value;
  if (value is double) return value.isFinite ? value : null;
  if (value is String)
    return _hasPersonalContactText(value)
        ? null
        : value.substring(0, math.min(200, value.length));
  return null;
}

bool analyticsPayloadFits(Object? payload) =>
    utf8.encode(jsonEncode(payload)).length <= analyticsPayloadMaxBytes;

Future<void> insertAnalyticsEvent({
  required Session session,
  required int userId,
  required String name,
  required Object? payload,
  required DateTime createdAt,
}) async {
  final cleaned = cleanAnalyticsPayload(payload) ?? <String, Object?>{};
  final encoded = jsonEncode(cleaned);
  if (utf8.encode(encoded).length > analyticsPayloadMaxBytes) {
    throw ArgumentError.value(
      payload,
      'payload',
      'Analytics payload is too large.',
    );
  }
  await session.execute(
    'INSERT INTO analytics_events (user_id, name, payload, created_at) '
    'VALUES (\$1, \$2, \$3::jsonb, \$4)',
    parameters: [userId, name, encoded, createdAt.toUtc()],
  );
}

bool _hasPersonalContactText(String value) {
  final lower = value.toLowerCase();
  return RegExp(r'\b[^\s@]+@[^\s@]+\.[^\s@]+\b').hasMatch(lower) ||
      RegExp(r'(?:\+?\d[\d\s().-]{7,}\d)').hasMatch(value);
}
