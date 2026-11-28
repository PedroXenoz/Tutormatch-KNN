import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class JwtClaims {
  const JwtClaims(this.values);

  final Map<String, Object?> values;

  int? get userId => values['sub'] is int ? values['sub']! as int : null;
  int? get sessionVersion => values['sv'] is int ? values['sv']! as int : null;
  String? get tokenType =>
      values['typ'] is String ? values['typ']! as String : null;
  String? get jti => values['jti'] is String ? values['jti']! as String : null;
  String? get familyId =>
      values['family'] is String ? values['family']! as String : null;
  String? get refreshJti =>
      values['rtj'] is String ? values['rtj']! as String : null;
}

class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.refreshJti,
    required this.familyId,
    required this.refreshDigest,
  });

  final String accessToken;
  final String refreshToken;
  final String refreshJti;
  final String familyId;
  final String refreshDigest;

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'tokenType': 'Bearer',
    'expiresIn': 900,
  };
}

class JwtTokens {
  JwtTokens({required String secret, required DateTime Function() clock})
    : _secret = utf8.encode(secret),
      _clock = clock {
    if (_secret.length < 32) {
      throw ArgumentError.value(
        secret,
        'secret',
        'JWT_SECRET must be at least 32 UTF-8 bytes.',
      );
    }
  }

  final List<int> _secret;
  final DateTime Function() _clock;

  TokenPair createPair({
    required int userId,
    required int sessionVersion,
    String? familyId,
  }) {
    final actualFamilyId = familyId ?? _uuidV4();
    final refreshJti = _uuidV4();
    final nowSeconds = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    final refreshToken = _sign({
      'sub': userId,
      'sv': sessionVersion,
      'typ': 'refresh',
      'jti': refreshJti,
      'family': actualFamilyId,
      'iat': nowSeconds,
      'exp': nowSeconds + 30 * 24 * 60 * 60,
    });
    final accessToken = _sign({
      'sub': userId,
      'sv': sessionVersion,
      'typ': 'access',
      'jti': _uuidV4(),
      'rtj': refreshJti,
      'iat': nowSeconds,
      'exp': nowSeconds + 15 * 60,
    });
    return TokenPair(
      accessToken: accessToken,
      refreshToken: refreshToken,
      refreshJti: refreshJti,
      familyId: actualFamilyId,
      refreshDigest: digest(refreshToken),
    );
  }

  JwtClaims? verify(String token, {required String expectedType}) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final header = _decodeJson(parts[0]);
      if (header['alg'] != 'HS256' || header['typ'] != 'JWT') return null;
      final signature = _base64UrlDecode(parts[2]);
      final expected = Hmac(
        sha256,
        _secret,
      ).convert(utf8.encode('${parts[0]}.${parts[1]}')).bytes;
      if (!_constantTimeEquals(signature, expected)) return null;

      final values = _decodeJson(parts[1]);
      if (values['typ'] != expectedType ||
          values['sub'] is! int ||
          values['sv'] is! int ||
          values['iat'] is! int ||
          values['exp'] is! int ||
          values['jti'] is! String) {
        return null;
      }
      final nowSeconds = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
      if ((values['exp']! as int) <= nowSeconds ||
          (values['iat']! as int) > nowSeconds + 60) {
        return null;
      }
      if (expectedType == 'refresh' &&
          (values['family'] is! String ||
              !_isUuid(values['family']! as String))) {
        return null;
      }
      return JwtClaims(values);
    } on FormatException {
      return null;
    }
  }

  String digest(String value) => sha256.convert(utf8.encode(value)).toString();

  String _sign(Map<String, Object?> payload) {
    const header = {'alg': 'HS256', 'typ': 'JWT'};
    final encodedHeader = _base64UrlEncode(utf8.encode(jsonEncode(header)));
    final encodedPayload = _base64UrlEncode(utf8.encode(jsonEncode(payload)));
    final content = '$encodedHeader.$encodedPayload';
    final signature = Hmac(sha256, _secret).convert(utf8.encode(content)).bytes;
    return '$content.${_base64UrlEncode(signature)}';
  }

  static Map<String, Object?> _decodeJson(String value) {
    final decoded = jsonDecode(utf8.decode(_base64UrlDecode(value)));
    if (decoded is! Map)
      throw const FormatException('JWT JSON is not an object.');
    return Map<String, Object?>.from(decoded);
  }

  static String _base64UrlEncode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static List<int> _base64UrlDecode(String value) =>
      base64Url.decode(base64Url.normalize(value));

  static bool _constantTimeEquals(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }

  static bool _isUuid(String value) => RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  ).hasMatch(value);

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
