import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/network/token_storage.dart';
import 'package:app/core/providers.dart';

class _UnavailableTokenStorage extends TokenStorage {
  @override
  Future<String?> readAccessToken() async {
    throw PlatformException(code: 'storage-unavailable');
  }
}

void main() {
  test('session restoration exits startup when token storage fails', () async {
    final container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(_UnavailableTokenStorage()),
      ],
    );
    addTearDown(container.dispose);

    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    final auth = container.read(authControllerProvider);
    expect(auth.initialized, isTrue);
    expect(auth.startupError, contains('sign in again'));
  });
}
