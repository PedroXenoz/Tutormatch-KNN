import 'package:flutter/foundation.dart';
import 'package:app/core/auth/auth_controller.dart';
import 'package:app/core/network/api_client.dart';
import 'package:app/core/network/token_storage.dart';
import 'package:app/core/providers.dart';
import 'package:app/features/auth/auth_screens.dart';
import 'package:app/features/auth/security_verification_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('captcha opens in its own scrollable section', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _TestApiClient(recaptchaEnabled: true);
    addTearDown(api.close);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(_TestAuthController.new),
            apiClientProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open security check'), findsOneWidget);
      expect(
        find.text('Google reCAPTCHA is available on Android and Web.'),
        findsNothing,
      );
      await tester.tap(find.text('Open security check'));
      await tester.pumpAndSettle();

      expect(
        find.text('Complete the reCAPTCHA challenge to continue signing in.'),
        findsOneWidget,
      );
      expect(find.byType(SecurityVerificationScreen), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('image quiz'), findsOneWidget);
      expect(
        find.text('Google reCAPTCHA is available on Android and Web.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('login form scrolls to its action on a short phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _TestApiClient();
    addTearDown(api.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(FilledButton, 'Log in');
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(tester.getRect(submit).bottom, greaterThan(520));

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -420),
    );
    await tester.pumpAndSettle();

    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(520));
    final exception = tester.takeException();
    expect(
      exception,
      isNull,
      reason: 'Unexpected layout exception: $exception',
    );
  });

  testWidgets('registration actions scroll into view on a short phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.getRect(submit).bottom, greaterThan(520));

    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();

    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(520));
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(initialized: true);
}

class _TestApiClient extends ApiClient {
  _TestApiClient({this.recaptchaEnabled = false})
    : super(tokens: TokenStorage(), onSessionExpired: _ignoreSessionExpired);

  final bool recaptchaEnabled;

  static Future<void> _ignoreSessionExpired() async {}

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? queryParameters,
  }) async => {
    'recaptchaEnabled': recaptchaEnabled,
    'recaptchaSiteKey': 'test-site-key',
  };
}
