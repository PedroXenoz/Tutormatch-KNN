import 'package:app/core/auth/auth_controller.dart';
import 'package:app/core/providers.dart';
import 'package:app/core/router/app_router.dart';
import 'package:app/core/widgets/app_widgets.dart';
import 'package:app/features/home/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('mobile navigation adapts and animates feature changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = GoRouter(
      initialLocation: '/app/search',
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            for (final path in [
              'search',
              'requests',
              'chats',
              'notifications',
              'profile',
            ])
              GoRoute(
                path: '/app/$path',
                pageBuilder: (context, state) => mobileFeatureTransitionPage(
                  context: context,
                  state: state,
                  child: AppPage(
                    title: path,
                    child: const Center(child: Text('Page content')),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          unreadNotificationsProvider.overrideWith((ref) async => 0),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(tester.takeException(), isNull);

    router.go('/app/requests');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    const transitionKey = ValueKey('mobile-feature-page-transition');
    final transitionFinder = find.byKey(transitionKey);
    final fades = tester
        .widgetList<FadeTransition>(transitionFinder)
        .map((fade) => fade.opacity.value);
    expect(fades.any((opacity) => opacity > 0 && opacity < 1), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('requests'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(
    initialized: true,
    user: AuthUser(id: 1, role: 'student', name: 'Test Student', email: ''),
  );
}
