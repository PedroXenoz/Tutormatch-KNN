import 'dart:convert';
import 'dart:io';

import 'package:backend/search/search_engine.dart';
import 'package:backend/search/search_evaluation.dart';
import 'package:backend/search/search_models.dart';
import 'package:test/test.dart';

void main() {
  test(
    'weighted scoring returns the contract match fields and exact breakdown',
    () {
      final viewer = _profile(id: 1, userId: 1, role: 'student');
      final candidate = _profile(id: 2, userId: 2, role: 'tutor');
      final match = SearchEngine.score(
        viewer: viewer,
        candidate: candidate,
        criteria: const SearchCriteria(),
        distanceMeters: 0,
      );

      expect(match['score'], 100);
      expect(match['scoreMode'], 'one-sided');
      expect(match['band'], 'excellent');
      expect(match['breakdown'], {
        'subject': 0.35,
        'availability': 0.2,
        'budget': 0.15,
        'distance': 0.15,
        'styleGoal': 0.15,
      });
      expect(match['availabilityOverlap'], [
        {'day': 'tue', 'start': '18:00', 'end': '20:00'},
      ]);
    },
  );

  test('match bands follow the source score thresholds', () {
    expect(SearchEngine.bandForScore(85), 'excellent');
    expect(SearchEngine.bandForScore(70), 'good');
    expect(SearchEngine.bandForScore(50), 'fair');
    expect(SearchEngine.bandForScore(49), 'low');
  });

  test('subject is a hard filter while level remains a score input', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final matching = _profile(id: 2, userId: 2, role: 'tutor');
    final otherSubject = _profile(
      id: 3,
      userId: 3,
      role: 'tutor',
      subjects: const [
        SearchSubject(
          id: 'sub_physics',
          name: 'Physics',
          category: 'Science',
          level: 'college',
        ),
      ],
    );
    final result = _search(viewer, [
      matching,
      otherSubject,
    ], const SearchCriteria(subjectId: 'sub_mathematics', level: 'college'));

    expect(_userIds(result), [2]);
    final score = (result.results.single['match']! as Map)['score'];
    expect(score, lessThan(100));
  });

  test('availability filter excludes candidates with no time overlap', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final matching = _profile(id: 2, userId: 2, role: 'tutor');
    final unavailable = _profile(
      id: 3,
      userId: 3,
      role: 'tutor',
      availability: const [
        SearchSlot(day: 'wed', start: '18:00', end: '20:00'),
      ],
    );
    final result = _search(
      viewer,
      [matching, unavailable],
      const SearchCriteria(
        availability: [SearchSlot(day: 'tue', start: '18:00', end: '20:00')],
      ),
    );

    expect(_userIds(result), [2]);
  });

  test(
    'format filter accepts compatible both profiles and rejects conflicts',
    () {
      final viewer = _profile(id: 1, userId: 1, role: 'student');
      final compatible = _profile(id: 2, userId: 2, role: 'tutor');
      final conflicting = _profile(
        id: 3,
        userId: 3,
        role: 'tutor',
        format: 'in_person',
      );
      final result = _search(viewer, [
        compatible,
        conflicting,
      ], const SearchCriteria(format: 'online'));

      expect(_userIds(result), [2]);
    },
  );

  test('maximum rate is a hard filter for student searches', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final within = _profile(id: 2, userId: 2, role: 'tutor', rate: 35000);
    final above = _profile(id: 3, userId: 3, role: 'tutor', rate: 40001);
    final result = _search(viewer, [
      within,
      above,
    ], const SearchCriteria(hardMaxRate: 40000));

    expect(_userIds(result), [2]);
  });

  test(
    'maximum distance excludes far in-person candidates when relaxation is not needed',
    () {
      final viewer = _profile(id: 1, userId: 1, role: 'student');
      final nearby = [
        _profile(id: 2, userId: 2, role: 'tutor'),
        _profile(id: 3, userId: 3, role: 'tutor'),
        _profile(id: 4, userId: 4, role: 'tutor'),
      ];
      final far = _profile(
        id: 5,
        userId: 5,
        role: 'tutor',
        barangay: 'Comagascas',
      );
      final result = _search(viewer, [
        ...nearby,
        far,
      ], const SearchCriteria(maxDistanceMeters: 100));

      expect(result.total, 3);
      expect(_userIds(result), isNot(contains(5)));
      expect(result.relaxedFilters, isEmpty);
    },
  );

  test('free-text search requires every term to match', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final matching = _profile(
      id: 2,
      userId: 2,
      role: 'tutor',
      name: 'Maria Santos',
      headline: 'Math and Calculus tutor',
    );
    final partial = _profile(
      id: 3,
      userId: 3,
      role: 'tutor',
      name: 'Maria Santos',
      headline: 'Physics tutor',
    );
    final result = _search(viewer, [
      matching,
      partial,
    ], const SearchCriteria(q: 'Maria Calculus'));

    expect(_userIds(result), [2]);
  });

  test(
    'distance relaxation expands a short result set and reports the notice',
    () {
      final viewer = _profile(id: 1, userId: 1, role: 'student');
      final nearby = _profile(id: 2, userId: 2, role: 'tutor');
      final far = _profile(
        id: 3,
        userId: 3,
        role: 'tutor',
        barangay: 'Comagascas',
      );
      final result = _search(viewer, [
        nearby,
        far,
      ], const SearchCriteria(maxDistanceMeters: 100));

      expect(result.total, 2);
      expect(result.relaxedFilters, ['distance']);
      expect(
        result.suggestions,
        contains('Distance was widened to show more matches'),
      );
    },
  );

  test('blocked pairs are excluded in either-direction user ID sets', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final visible = _profile(id: 2, userId: 2, role: 'tutor');
    final blocked = _profile(id: 3, userId: 3, role: 'tutor');
    final result = SearchEngine.search(
      viewer: viewer,
      candidates: [visible, blocked],
      criteria: const SearchCriteria(),
      blockedUserIds: {3},
    );

    expect(_userIds(result), [2]);
  });

  test('role isolation returns only the opposite role in either direction', () {
    final student = _profile(id: 1, userId: 1, role: 'student');
    final tutor = _profile(id: 2, userId: 2, role: 'tutor');
    final otherStudent = _profile(id: 3, userId: 3, role: 'student');
    expect(_userIds(_search(student, [tutor, otherStudent])), [2]);

    final otherTutor = _profile(id: 4, userId: 4, role: 'tutor');
    expect(_userIds(_search(tutor, [student, otherTutor])), [1]);
  });

  test('pagination preserves deterministic score and name ordering', () {
    final viewer = _profile(id: 1, userId: 1, role: 'student');
    final candidates = [
      _profile(id: 2, userId: 2, role: 'tutor', name: 'Ana'),
      _profile(id: 3, userId: 3, role: 'tutor', name: 'Bella'),
      _profile(id: 4, userId: 4, role: 'tutor', name: 'Cara'),
    ];
    final first = _search(
      viewer,
      candidates,
      const SearchCriteria(page: 1, limit: 1),
    );
    final second = _search(
      viewer,
      candidates,
      const SearchCriteria(page: 2, limit: 1),
    );

    expect(first.total, 3);
    expect(_userIds(first), [2]);
    expect(_userIds(second), [3]);
  });

  test('evaluation metrics match the fixture-backed reference regression', () {
    final root = Directory.current.parent.path;
    final mockPath = [
      root,
      'reference',
      'TutorMatch_Referrence-master',
      'mock',
    ].join(Platform.pathSeparator);
    final seed =
        jsonDecode(
              File(
                '$mockPath${Platform.pathSeparator}seed.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    final labels =
        jsonDecode(
              File(
                '$mockPath${Platform.pathSeparator}evaluation_labels.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;

    expect(SearchEvaluation.run(seed: seed, labels: labels), {
      'current_weighted': {
        'p@1': 1.0,
        'p@3': 0.3703,
        'p@5': 0.2222,
        'mrr': 1.0,
      },
      'subject_only': {'p@1': 1.0, 'p@3': 0.3703, 'p@5': 0.2222, 'mrr': 1.0},
      'popularity': {
        'p@1': 0.5556,
        'p@3': 0.3703,
        'p@5': 0.2222,
        'mrr': 0.7778,
      },
      'random': {'p@1': 0.3333, 'p@3': 0.3703, 'p@5': 0.2222, 'mrr': 0.6667},
    });
  });
}

SearchProfile _profile({
  required int id,
  required int userId,
  required String role,
  String name = 'Test User',
  String? format = 'both',
  String barangay = 'Del Pilar',
  int? rate = 35000,
  List<SearchSubject> subjects = const [
    SearchSubject(
      id: 'sub_mathematics',
      name: 'Mathematics',
      category: 'Mathematics',
      level: 'senior_high',
    ),
  ],
  List<SearchSlot> availability = const [
    SearchSlot(day: 'tue', start: '18:00', end: '20:00'),
  ],
  String headline = 'Math tutor',
}) {
  return SearchProfile(
    id: id,
    userId: userId,
    role: role,
    name: name,
    bio: 'A complete profile with enough biography text.',
    headline: headline,
    format: format,
    areaBarangay: barangay,
    areaCity: 'Cabadbaran City',
    rateCentavos: role == 'tutor' ? rate : null,
    budgetMinCentavos: role == 'student' ? 30000 : null,
    budgetMaxCentavos: role == 'student' ? 40000 : null,
    completeness: 90,
    onboardingCompleted: true,
    subjects: subjects,
    styleTags: const ['visual'],
    goalTags: const ['exam_prep'],
    availability: availability,
  );
}

SearchResultPage _search(
  SearchProfile viewer,
  List<SearchProfile> candidates, [
  SearchCriteria criteria = const SearchCriteria(),
]) => SearchEngine.search(
  viewer: viewer,
  candidates: candidates,
  criteria: criteria,
);

List<int> _userIds(SearchResultPage page) => [
  for (final result in page.results)
    ((result['profile']! as Map)['userId'] as int),
];
