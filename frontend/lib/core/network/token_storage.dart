import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'token_storage_platform.dart';

/// Stores bearer tokens in per-tab `sessionStorage` on web and
/// `FlutterSecureStorage` on native platforms (or when a custom
/// `FlutterSecureStorage` instance is injected).
class TokenStorage {
  TokenStorage({FlutterSecureStorage? storage})
    : _customStorage = storage,
      _storage = storage ?? const FlutterSecureStorage();

  static const _accessKey = 'tutormatch.access_token';
  static const _refreshKey = 'tutormatch.refresh_token';

  final FlutterSecureStorage? _customStorage;
  final FlutterSecureStorage _storage;

  bool get _usesWebSession => _customStorage == null && useWebSessionStorage;

  Future<String?> readAccessToken() => _usesWebSession
      ? readWebSessionToken(_accessKey)
      : _storage.read(key: _accessKey);

  Future<String?> readRefreshToken() => _usesWebSession
      ? readWebSessionToken(_refreshKey)
      : _storage.read(key: _refreshKey);

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    if (_usesWebSession) {
      await Future.wait([
        writeWebSessionToken(_accessKey, accessToken),
        writeWebSessionToken(_refreshKey, refreshToken),
      ]);
      return;
    }
    await Future.wait([
      _storage.write(key: _accessKey, value: accessToken),
      _storage.write(key: _refreshKey, value: refreshToken),
    ]);
  }

  Future<void> clear() async {
    if (_usesWebSession) {
      await Future.wait([
        deleteWebSessionToken(_accessKey),
        deleteWebSessionToken(_refreshKey),
      ]);
      return;
    }
    await Future.wait([
      _storage.delete(key: _accessKey),
      _storage.delete(key: _refreshKey),
    ]);
  }
}
