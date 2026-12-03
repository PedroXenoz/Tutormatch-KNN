import 'package:app/core/auth/auth_controller.dart';
import 'package:app/core/network/api_client.dart';
import 'package:app/core/network/token_storage.dart';
import 'package:app/core/providers.dart';
import 'package:app/features/search/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('submits match feedback without opening the profile', (
    tester,
  ) async {
    final api = _SearchApiClient();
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

    expect(find.textContaining('KNN ranked 1 database tutor'), findsOneWidget);
    expect(find.textContaining('KNN distance 0.125'), findsOneWidget);
    final goodMatchButton = find.widgetWithText(OutlinedButton, 'Good match');
    expect(goodMatchButton, findsOneWidget);
    await tester.tap(goodMatchButton);
    await tester.pumpAndSettle();

    expect(api.feedbackPath, '/api/search/impressions/55/feedback');
    expect(api.feedbackBody, {'isGoodMatch': true});
    expect(find.text('Thanks for helping improve matches.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(initialized: true);
}

class _SearchApiClient extends ApiClient {
  _SearchApiClient()
    : super(tokens: TokenStorage(), onSessionExpired: _ignoreSessionExpired);

  String? feedbackPath;
  Object? feedbackBody;

  static Future<void> _ignoreSessionExpired() async {}

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? queryParameters,
  }) async {
    if (path == '/api/subjects') return {'subjects': []};
    if (path == '/api/levels') return {'levels': []};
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
              'id': 12,
              'userId': 34,
              'role': 'tutor',
              'name': 'Test tutor',
              'headline': 'Math tutor',
              'subjects': [],
              'area': {'barangay': 'Del Pilar', 'city': 'Cabadbaran City'},
            },
            'match': {
              'score': 90,
              'band': 'excellent',
              'knnDistance': 0.125,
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
    return {};
  }

  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, Object?>? queryParameters,
  }) async {
    feedbackPath = path;
    feedbackBody = data;
    return {'impressionId': 55, 'isGoodMatch': true};
  }
}
