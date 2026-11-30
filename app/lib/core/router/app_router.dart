import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_screens.dart';
import '../../features/auth/landing_screen.dart';
import '../../features/home/app_shell.dart';
import '../../features/messages/conversations_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/profile/profile_editor_screen.dart';
import '../../features/profile/profile_screens.dart';
import '../../features/requests/requests_screen.dart';
import '../../features/safety/safety_widgets.dart';
import '../../features/search/search_screen.dart';
import '../providers.dart';

final routerRefreshProvider = Provider<_RouterRefresh>((ref) {
  final refresh = _RouterRefresh();
  ref.listen(authControllerProvider, (previous, next) => refresh.refresh());
  ref.onDispose(refresh.dispose);
  return refresh;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ref.watch(routerRefreshProvider);
  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, routeState) {
      final auth = ref.read(authControllerProvider);
      final location = routeState.matchedLocation;
      final isAppRoute = location.startsWith('/app');
      final isAuthRoute = {
        '/',
        '/login',
        '/signup',
        '/verify-email',
        '/forgot-password',
        '/reset-password',
        '/splash',
      }.contains(location);

      if (!auth.initialized) {
        return location == '/splash' ? null : '/splash';
      }
      if (location == '/splash') {
        if (!auth.isAuthenticated) return '/';
        return auth.onboardingRequired ? '/onboarding' : '/app';
      }
      if (!auth.isAuthenticated && (isAppRoute || location == '/onboarding')) {
        return '/login';
      }
      if (auth.isAuthenticated &&
          auth.onboardingRequired &&
          location != '/onboarding') {
        return '/onboarding';
      }
      if (auth.isAuthenticated &&
          !auth.onboardingRequired &&
          (isAuthRoute || location == '/onboarding')) {
        return '/app';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) =>
            _authTransitionPage(state: state, child: const LandingScreen()),
      ),
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) =>
            _authTransitionPage(state: state, child: const LoginScreen()),
      ),
      GoRoute(
        path: '/signup',
        pageBuilder: (context, state) => _authTransitionPage(
          state: state,
          child: SignupScreen(
            initialRole: state.uri.queryParameters['role'] ?? 'student',
          ),
        ),
      ),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) =>
            VerifyEmailScreen(email: state.uri.queryParameters['email'] ?? ''),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) => ResetPasswordScreen(
          initialToken: state.uri.queryParameters['token'] ?? '',
        ),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) =>
            const ProfileEditorScreen(onboarding: true),
      ),
      GoRoute(path: '/app', redirect: (context, state) => '/app/search'),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/app/search',
            builder: (context, state) => const SearchScreen(),
          ),
          GoRoute(
            path: '/app/requests',
            builder: (context, state) => const RequestsScreen(),
          ),
          GoRoute(
            path: '/app/chats',
            builder: (context, state) => const ConversationsScreen(),
          ),
          GoRoute(
            path: '/app/chats/:id',
            builder: (context, state) =>
                ChatScreen(conversationId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/app/notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/app/profile',
            builder: (context, state) => const MyProfileScreen(),
          ),
          GoRoute(
            path: '/app/profile/edit',
            builder: (context, state) => const ProfileEditorScreen(),
          ),
          GoRoute(
            path: '/app/profile/:id',
            builder: (context, state) =>
                PublicProfileScreen(profileId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/app/blocked',
            builder: (context, state) => const BlockedUsersScreen(),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

CustomTransitionPage<void> _authTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final transition = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: transition,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.025, 0),
            end: Offset.zero,
          ).animate(transition),
          child: child,
        ),
      );
    },
  );
}

class _RouterRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 44),
            SizedBox(height: 16),
            CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
