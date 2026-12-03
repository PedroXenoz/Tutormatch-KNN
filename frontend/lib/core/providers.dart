import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_controller.dart';
import 'network/api_client.dart';
import 'network/token_storage.dart';

final tokenStorageProvider = Provider<TokenStorage>((ref) {
  return TokenStorage();
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    tokens: ref.watch(tokenStorageProvider),
    onSessionExpired: () =>
        ref.read(authControllerProvider.notifier).handleSessionExpired(),
  );
  ref.onDispose(client.close);
  return client;
});

final unreadNotificationsProvider = FutureProvider<int>((ref) async {
  final response = await ref
      .read(apiClientProvider)
      .get('/api/notifications', queryParameters: {'limit': 1});
  final count = response['unreadCount'] ?? response['unread'];
  return count is int ? count : int.tryParse('$count') ?? 0;
});
