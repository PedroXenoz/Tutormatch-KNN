import 'package:app/core/auth/auth_controller.dart';
import 'package:app/core/network/api_client.dart';
import 'package:app/core/network/token_storage.dart';
import 'package:app/core/providers.dart';
import 'package:app/features/profile/profile_editor_screen.dart';
import 'package:app/features/profile/profile_screens.dart';
import 'package:app/features/search/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tutor profile editor displays Proof of legitimacy section', (
    tester,
  ) async {
    final api = _ProofApiClient();
    addTearDown(api.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(home: ProfileEditorScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Proof of legitimacy'), findsOneWidget);
    expect(find.text('Dean\'s Lister'), findsOneWidget);
    expect(find.text('Add proof picture (max 5 MB)'), findsOneWidget);

    final removeButton = find.byTooltip('Remove proof');
    await tester.ensureVisible(removeButton);
    await tester.pumpAndSettle();
    await tester.tap(removeButton);
    await tester.pumpAndSettle();

    expect(api.deletedProofId, 9);
    expect(find.text('Dean\'s Lister'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('students see tutor proof of legitimacy in search and profile', (
    tester,
  ) async {
    final api = _ProofApiClient();
    addTearDown(api.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(find.text('1 proof of legitimacy photo'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_TestAuthController.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(home: PublicProfileScreen(profileId: '22')),
      ),
    );
    await tester.pumpAndSettle();

    final proofTitle = find.text('Proof of legitimacy');
    await tester.scrollUntilVisible(
      proofTitle,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(proofTitle, findsOneWidget);
    expect(find.text("Dean's Lister"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(initialized: true);
}

class _ProofApiClient extends ApiClient {
  _ProofApiClient()
    : super(tokens: TokenStorage(), onSessionExpired: _ignoreSessionExpired);

  int? deletedProofId;

  static Future<void> _ignoreSessionExpired() async {}

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? queryParameters,
  }) async {
    if (path == '/api/me/profile') {
      return {
        'profile': {
          'role': 'tutor',
          'firstName': 'Ana',
          'lastName': 'Reyes',
          'headline': 'Math tutor',
          'bio': 'Experienced math tutor for high school and college.',
          'format': 'both',
          'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
          'rateCentavos': 35000,
          'subjects': [
            {'id': 'sub_math', 'level': 'college'},
          ],
          'styleTags': ['visual'],
          'goalTags': ['exam_prep'],
          'availability': [
            {'day': 'tue', 'start': '18:00', 'end': '20:00'},
          ],
          'legitimacyProofs': [
            {
              'id': 9,
              'imageUrl': '/uploads/legitimacy/sample.png',
              'caption': "Dean's Lister",
            },
          ],
        },
      };
    }
    if (path == '/api/me/verification') {
      return {'verified': true, 'request': null};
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
    if (path == '/api/search/tutors') {
      return {
        'page': 1,
        'limit': 10,
        'total': 1,
        'ranking': {
          'algorithm': 'scikit-learn NearestNeighbors',
          'fittedTutorCount': 1,
          'featureCount': 12,
        },
        'relaxedFilters': [],
        'suggestions': [],
        'results': [
          {
            'impressionId': 55,
            'profile': {
              'id': 22,
              'userId': 34,
              'role': 'tutor',
              'name': 'Ana Reyes',
              'verified': true,
              'headline': 'Math tutor',
              'subjects': [],
              'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
              'legitimacyProofs': [
                {
                  'id': 9,
                  'imageUrl': '/uploads/legitimacy/sample.png',
                  'caption': "Dean's Lister",
                },
              ],
            },
            'match': {
              'score': 94,
              'band': 'excellent',
              'knnDistance': 0.102,
              'knnRank': 1,
              'availabilityOverlap': [],
              'reasons': [],
              'warnings': [],
              'breakdown': {},
            },
          },
        ],
      };
    }
    if (path == '/api/profiles/22') {
      return {
        'profile': {
          'id': 22,
          'userId': 34,
          'role': 'tutor',
          'name': 'Ana Reyes',
          'verified': true,
          'headline': 'Math tutor',
          'bio': 'Experienced math tutor.',
          'format': 'both',
          'rateCentavos': 35000,
          'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
          'subjects': [],
          'availability': [],
          'legitimacyProofs': [
            {
              'id': 9,
              'imageUrl': '/uploads/legitimacy/sample.png',
              'caption': "Dean's Lister",
            },
          ],
        },
      };
    }
    return {};
  }

  @override
  Future<void> delete(String path, {Object? data}) async {
    if (path == '/api/me/legitimacy-proofs/9') {
      deletedProofId = 9;
    }
  }
}
