import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_client.dart';
import '../providers.dart';

const _sessionTokenReadTimeout = Duration(seconds: 5);

class AuthUser {
  const AuthUser({
    required this.id,
    required this.role,
    required this.name,
    required this.email,
    this.photoUrl,
  });

  final int id;
  final String role;
  final String name;
  final String email;
  final String? photoUrl;

  AuthUser copyWith({String? photoUrl}) => AuthUser(
    id: id,
    role: role,
    name: name,
    email: email,
    photoUrl: photoUrl ?? this.photoUrl,
  );

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    return AuthUser(
      id: rawId is int ? rawId : int.tryParse(rawId.toString()) ?? 0,
      role: json['role']?.toString() ?? 'student',
      name: json['name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      photoUrl: json['photoUrl']?.toString(),
    );
  }
}

class AuthState {
  const AuthState({
    this.initialized = false,
    this.busy = false,
    this.user,
    this.onboardingRequired = false,
    this.startupError,
  });

  final bool initialized;
  final bool busy;
  final AuthUser? user;
  final bool onboardingRequired;
  final String? startupError;

  bool get isAuthenticated => user != null;
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    scheduleMicrotask(_restoreSession);
    return const AuthState();
  }

  Future<void> login({
    required String email,
    required String password,
    required bool remember,
    String? captchaToken,
  }) async {
    state = const AuthState(initialized: true, busy: true);
    try {
      final requestData = {
        'email': email.trim(),
        'password': password,
        'remember': remember,
      };
      if (captchaToken != null) {
        requestData['captchaToken'] = captchaToken;
      }
      final response = await ref
          .read(apiClientProvider)
          .post('/api/auth/login', data: requestData);
      await _acceptSession(response);
    } finally {
      if (state.busy) state = const AuthState(initialized: true);
    }
  }

  Future<void> verifyEmail({required String email, required String otp}) async {
    state = const AuthState(initialized: true, busy: true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .post(
            '/api/auth/verify-email',
            data: {'email': email.trim(), 'otp': otp.trim()},
          );
      await _acceptSession(response);
    } finally {
      if (state.busy) state = const AuthState(initialized: true);
    }
  }

  Future<bool> logout() async {
    state = AuthState(
      initialized: true,
      busy: true,
      user: state.user,
      onboardingRequired: state.onboardingRequired,
    );
    final storage = ref.read(tokenStorageProvider);
    var remotelyRevoked = false;
    try {
      final refreshToken = await storage.readRefreshToken();
      await ref.read(apiClientProvider).logout(refreshToken);
      remotelyRevoked = true;
    } on Object {
      // Local logout must complete even when the server cannot revoke the token.
    } finally {
      try {
        await storage.clear();
      } finally {
        ref.invalidate(unreadNotificationsProvider);
        state = const AuthState(initialized: true);
      }
    }
    return remotelyRevoked;
  }

  Future<void> handleSessionExpired() async {
    await ref.read(tokenStorageProvider).clear();
    state = const AuthState(initialized: true);
  }

  Future<void> completeOnboarding() async {
    final user = state.user;
    if (user == null) return;
    state = AuthState(initialized: true, user: user, onboardingRequired: false);
  }

  Future<void> reloadProfileState() async {
    final response = await ref
        .read(apiClientProvider)
        .get('/api/me/completeness');
    final user = state.user;
    if (user == null) return;
    state = AuthState(
      initialized: true,
      user: user,
      onboardingRequired: response['requiredComplete'] != true,
    );
  }

  void updateProfilePhoto(String photoUrl) {
    final user = state.user;
    if (user == null) return;
    state = AuthState(
      initialized: true,
      user: user.copyWith(photoUrl: photoUrl),
      onboardingRequired: state.onboardingRequired,
    );
  }

  Future<void> _restoreSession() async {
    try {
      final storage = ref.read(tokenStorageProvider);
      final tokens = await Future.wait<String?>([
        storage.readAccessToken(),
        storage.readRefreshToken(),
      ]).timeout(_sessionTokenReadTimeout);
      final access = tokens[0];
      final refresh = tokens[1];
      if ((access == null || access.isEmpty) &&
          (refresh == null || refresh.isEmpty)) {
        state = const AuthState(initialized: true);
        return;
      }

      try {
        final response = await ref.read(apiClientProvider).get('/api/auth/me');
        final userData = response['user'];
        if (userData is! Map) {
          throw const FormatException('The session response has no user.');
        }
        final user = AuthUser.fromJson(_map(userData));
        final onboardingRequired = response['onboardingRequired'] is bool
            ? response['onboardingRequired'] as bool
            : !(await _isProfileComplete());
        state = AuthState(
          initialized: true,
          user: user,
          onboardingRequired: onboardingRequired,
        );
      } on ApiFailure catch (error) {
        if (error.statusCode == 401) {
          await storage.clear().timeout(_sessionTokenReadTimeout);
          state = const AuthState(initialized: true);
        } else {
          state = AuthState(initialized: true, startupError: error.message);
        }
      } on FormatException catch (error) {
        await storage.clear().timeout(_sessionTokenReadTimeout);
        state = AuthState(initialized: true, startupError: error.message);
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Could not restore saved session: $error\n$stackTrace');
      state = const AuthState(
        initialized: true,
        startupError:
            "We couldn't restore your saved session. Please sign in again.",
      );
    }
  }

  Future<bool> _isProfileComplete() async {
    final response = await ref
        .read(apiClientProvider)
        .get('/api/me/completeness');
    return response['requiredComplete'] == true;
  }

  Future<void> _acceptSession(Map<String, dynamic> response) async {
    final access = response['accessToken']?.toString() ?? '';
    final refresh = response['refreshToken']?.toString() ?? '';
    final userData = response['user'];
    if (access.isEmpty || refresh.isEmpty || userData is! Map) {
      throw const FormatException('The sign-in response is incomplete.');
    }
    await ref
        .read(tokenStorageProvider)
        .saveTokens(accessToken: access, refreshToken: refresh);
    final user = AuthUser.fromJson(_map(userData));
    final onboardingRequired = response['onboardingRequired'] == true;
    state = AuthState(
      initialized: true,
      user: user,
      onboardingRequired: onboardingRequired,
    );
  }

  static Map<String, dynamic> _map(Map value) => {
    for (final entry in value.entries) entry.key.toString(): entry.value,
  };
}
