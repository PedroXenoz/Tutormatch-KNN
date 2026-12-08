import 'package:app/core/auth/auth_controller.dart';
import 'package:app/core/network/api_client.dart';
import 'package:app/core/network/token_storage.dart';
import 'package:app/core/providers.dart';
import 'package:app/features/profile/profile_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('saving an edited profile navigates back to profile section', (
    tester,
  ) async {
    final api = _ProfileApiClient();
    addTearDown(api.close);

    final router = GoRouter(
      initialLocation: '/app/profile/edit',
      routes: [
        GoRoute(
          path: '/app/profile/edit',
          builder: (context, state) => const ProfileEditorScreen(),
        ),
        GoRoute(
          path: '/app/profile',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('Profile page'))),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final saveButton = find.widgetWithText(FilledButton, 'Save changes');
    await tester.scrollUntilVisible(
      saveButton,
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(api.patchPath, '/api/me/profile');
    expect(find.text('Profile page'), findsOneWidget);
    expect(find.text('Profile saved.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(initialized: true);
}

class _ProfileApiClient extends ApiClient {
  _ProfileApiClient()
    : super(tokens: TokenStorage(), onSessionExpired: _ignoreSessionExpired);

  String? patchPath;

  static Future<void> _ignoreSessionExpired() async {}

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? queryParameters,
  }) async {
    if (path == '/api/me/profile') {
      return {
        'profile': {
          'role': 'student',
          'firstName': 'Pedro',
          'middleName': '',
          'lastName': 'Deloso',
          'headline': 'Focused student',
          'bio': 'Looking for clear step-by-step math tutoring.',
          'gender': 'prefer_not_to_say',
          'phone': '',
          'addressLine': '',
          'province': 'Agusan del Norte',
          'postalCode': '8605',
          'school': 'CSUCC',
          'gradeLevel': 'College',
          'course': 'BSCS',
          'education': '',
          'showPhone': false,
          'showAddress': false,
          'format': 'both',
          'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
          'budgetMinCentavos': 20000,
          'budgetMaxCentavos': 40000,
          'subjects': [
            {'id': 'sub_math', 'level': 'college'},
          ],
          'styleTags': ['visual'],
          'goalTags': ['exam_prep'],
          'availability': [
            {'day': 'tue', 'start': '18:00', 'end': '20:00'},
          ],
        },
      };
    }
    if (path == '/api/subjects') {
      return {
        'subjects': [
          {'id': 'sub_math', 'name': 'Mathematics', 'category': 'Math'},
        ],
      };
    }
    if (path == '/api/levels') {
      return {
        'levels': [
          {'id': 'college', 'label': 'College'},
        ],
      };
    }
    return {};
  }

  @override
  Future<Map<String, dynamic>> patch(String path, {Object? data}) async {
    patchPath = path;
    return {'ok': true};
  }
}
