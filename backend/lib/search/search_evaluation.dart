import 'search_engine.dart';
import 'search_models.dart';

class SearchEvaluation {
  const SearchEvaluation._();

  static Map<String, Map<String, double>> run({
    required Map<String, Object?> seed,
    required Map<String, Object?> labels,
  }) {
    final users = (seed['users']! as List).cast<Map>();
    final demoProfiles = (seed['profiles']! as List).cast<Map>();
    final accountsByEmail = {
      for (var index = 0; index < users.length; index++)
        (users[index]['email'] as String): index + 1,
    };
    final accountsByFixtureId = {
      for (var index = 0; index < users.length; index++)
        users[index]['id'] as String: users[index],
    };
    final subjectData = {
      for (final subject in (seed['subjects']! as List).cast<Map>())
        _subjectId(subject['id'] as String): subject,
    };
    final availabilityByProfile = <String, List<SearchSlot>>{};
    for (final slot in (seed['availability']! as List).cast<Map>()) {
      availabilityByProfile
          .putIfAbsent(slot['profileId'] as String, () => [])
          .add(
            SearchSlot(
              day: (slot['day'] as String).toLowerCase(),
              start: slot['start'] as String,
              end: slot['end'] as String,
            ),
          );
    }

    final profiles = <String, SearchProfile>{};
    final completenessByUser = <int, int>{};
    for (var index = 0; index < demoProfiles.length; index++) {
      final data = demoProfiles[index];
      final fixtureUserId = data['userId'] as String;
      final account = accountsByFixtureId[fixtureUserId]!;
      final userId = accountsByEmail[account['email'] as String]!;
      final area = data['area'] as Map? ?? const {};
      final subjects = (data['subjects'] as List? ?? const []).map((value) {
        final item = value as Map;
        final id = _subjectId(item['id'] as String);
        final name =
            item['name'] as String? ?? subjectData[id]!['name'] as String;
        return SearchSubject(
          id: id,
          name: name,
          category: subjectData[id]!['category'] as String,
          level: item['level'] as String,
        );
      }).toList();
      final profile = SearchProfile(
        id: index + 1,
        userId: userId,
        role: data['role'] as String,
        name: data['name'] as String,
        photoUrl: data['photoUrl'] as String?,
        bio: data['bio'] as String?,
        headline: data['headline'] as String?,
        status: data['status'] as String?,
        format: data['format'] as String?,
        areaBarangay: area['barangay'] as String?,
        areaCity: area['city'] as String?,
        rateCentavos: data['rateCentavos'] as int?,
        budgetMinCentavos: data['budgetMinCentavos'] as int?,
        budgetMaxCentavos: data['budgetMaxCentavos'] as int?,
        currency: data['currency'] as String? ?? 'PHP',
        completeness: data['completeness'] as int? ?? 0,
        onboardingCompleted: true,
        accountActive: account['status'] == 'active',
        emailVerified: account['emailVerified'] == true,
        verified: data['verified'] == true,
        responseTimeMins: data['responseTimeMins'] as int?,
        lastActiveAt: _parseDate(data['lastActiveAt']),
        subjects: subjects,
        styleTags: _stringTags(data['styleTags'], {
          'hands_on': 'practice',
          'project_based': 'real_world',
        }),
        goalTags: _stringTags(data['goalTags'], {
          'portfolio': 'skill_building',
        }),
        availability: availabilityByProfile[data['id'] as String] ?? const [],
      );
      profiles[account['email'] as String] = profile;
      completenessByUser[userId] = profile.completeness;
    }

    final popularity = <int, int>{};
    for (final request in (seed['requests']! as List).cast<Map>()) {
      for (final key in ['fromUserId', 'toUserId']) {
        final account = accountsByFixtureId[request[key] as String];
        if (account == null) continue;
        final userId = accountsByEmail[account['email'] as String]!;
        popularity.update(userId, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    final aggregate = <String, Map<String, List<double>>>{
      for (final model in [
        'current_weighted',
        'subject_only',
        'popularity',
        'random',
      ])
        model: {'p@1': [], 'p@3': [], 'p@5': [], 'mrr': []},
    };
    for (final label in (labels['queries']! as List).cast<Map>()) {
      final viewer = profiles[label['viewer'] as String]!;
      final labelRole = label['role'] as String;
      if (viewer.role != labelRole) {
        throw FormatException('Label role mismatch for ${label['id']}');
      }
      final criteria = SearchCriteria(
        q: (label['q'] as String? ?? '').trim(),
        subjectId: label['subjectId'] as String?,
        level: label['level'] as String?,
        format: label['format'] as String?,
        hardMaxRate: labelRole == 'student'
            ? label['maxRateCentavos'] as int?
            : null,
        hardMinBudget: labelRole == 'tutor'
            ? label['minBudgetCentavos'] as int?
            : null,
        maxDistanceMeters: label['maxDistanceMeters'] as int?,
        sort: 'score',
        page: 1,
        limit: 50,
      );
      final result = SearchEngine.search(
        viewer: viewer,
        candidates: profiles.values.toList(),
        criteria: criteria,
        softSubject: true,
      );
      final pool = result.results
          .map((row) => row['profile']! as Map<String, Object?>)
          .toList();
      final relevantIds = (label['relevant'] as List)
          .map((email) => accountsByEmail[email as String]!)
          .toSet();
      final rankings = <String, List<int>>{
        'current_weighted': [
          for (final profile in pool) profile['userId']! as int,
        ],
        'subject_only': _subjectOnlyRanking(
          pool,
          label['subjectId'] as String?,
          label['level'] as String?,
        ),
        'popularity': _popularityRanking(pool, popularity, completenessByUser),
        'random': _randomRanking(pool),
      };

      for (final entry in rankings.entries) {
        final ranked = entry.value;
        for (final k in [1, 3, 5]) {
          final hits = ranked.take(k).where(relevantIds.contains).length;
          aggregate[entry.key]!['p@$k']!.add(_round4(hits / k));
        }
        final firstRelevant = ranked.indexWhere(relevantIds.contains);
        aggregate[entry.key]!['mrr']!.add(
          _round4(firstRelevant < 0 ? 0 : 1 / (firstRelevant + 1)),
        );
      }
    }

    return {
      for (final entry in aggregate.entries)
        entry.key: {
          for (final metric in entry.value.entries)
            metric.key: _round4(
              metric.value.isEmpty
                  ? 0
                  : metric.value.reduce((left, right) => left + right) /
                        metric.value.length,
            ),
        },
    };
  }

  static String _subjectId(String id) =>
      id == 'sub_math' ? 'sub_mathematics' : id;

  static DateTime? _parseDate(Object? value) =>
      value is String ? DateTime.parse(value).toUtc() : null;

  static List<String> _stringTags(Object? value, Map<String, String> aliases) {
    if (value is! List) return [];
    return [for (final tag in value.whereType<String>()) aliases[tag] ?? tag];
  }

  static List<int> _subjectOnlyRanking(
    List<Map<String, Object?>> pool,
    String? subjectId,
    String? level,
  ) {
    final profiles = pool.toList()
      ..sort((left, right) {
        int compare(String key) {
          final a = _subjectRank(left, subjectId, level, key);
          final b = _subjectRank(right, subjectId, level, key);
          return b.compareTo(a);
        }

        for (final key in ['matching', 'exactLevel', 'verified']) {
          final result = compare(key);
          if (result != 0) return result;
        }
        return (right['name'] as String? ?? '').compareTo(
          left['name'] as String? ?? '',
        );
      });
    return [for (final profile in profiles) profile['userId']! as int];
  }

  static int _subjectRank(
    Map<String, Object?> profile,
    String? subjectId,
    String? level,
    String key,
  ) {
    final subjects = profile['subjects'] as List? ?? const [];
    final matching = subjects.where((value) {
      final subject = value as Map;
      return subjectId == null || subject['id'] == subjectId;
    }).toList();
    return switch (key) {
      'matching' => matching.isEmpty ? 0 : 1,
      'exactLevel' =>
        matching.any((value) => (value as Map)['level'] == level) ? 1 : 0,
      _ => profile['verified'] == true ? 1 : 0,
    };
  }

  static List<int> _popularityRanking(
    List<Map<String, Object?>> pool,
    Map<int, int> counts,
    Map<int, int> completeness,
  ) {
    final profiles = pool.toList()
      ..sort((left, right) {
        final leftId = left['userId']! as int;
        final rightId = right['userId']! as int;
        final count = (counts[rightId] ?? 0).compareTo(counts[leftId] ?? 0);
        if (count != 0) return count;
        final complete = (completeness[rightId] ?? 0).compareTo(
          completeness[leftId] ?? 0,
        );
        if (complete != 0) return complete;
        return (right['name'] as String? ?? '').compareTo(
          left['name'] as String? ?? '',
        );
      });
    return [for (final profile in profiles) profile['userId']! as int];
  }

  static List<int> _randomRanking(List<Map<String, Object?>> pool) {
    final shuffled = pool.toList();
    _PythonRandom(42).shuffle(shuffled);
    return [for (final profile in shuffled) profile['userId']! as int];
  }

  static double _round4(double value) => (value * 10000).round() / 10000;
}

class _PythonRandom {
  _PythonRandom(int seed) {
    _seed([seed]);
  }

  static const _n = 624;
  static const _m = 397;
  static const _matrixA = 0x9908b0df;
  static const _upperMask = 0x80000000;
  static const _lowerMask = 0x7fffffff;
  final List<int> _state = List<int>.filled(_n, 0);
  var _index = _n;

  void _seed(List<int> key) {
    _initialize(19650218);
    var i = 1;
    var j = 0;
    var count = _n > key.length ? _n : key.length;
    while (count > 0) {
      _state[i] =
          (_state[i] ^ ((_state[i - 1] ^ (_state[i - 1] >> 30)) * 1664525)) +
          key[j] +
          j;
      _state[i] &= 0xffffffff;
      i++;
      j++;
      if (i >= _n) {
        _state[0] = _state[_n - 1];
        i = 1;
      }
      if (j >= key.length) j = 0;
      count--;
    }
    count = _n - 1;
    while (count > 0) {
      _state[i] =
          (_state[i] ^ ((_state[i - 1] ^ (_state[i - 1] >> 30)) * 1566083941)) -
          i;
      _state[i] &= 0xffffffff;
      i++;
      if (i >= _n) {
        _state[0] = _state[_n - 1];
        i = 1;
      }
      count--;
    }
    _state[0] = _upperMask;
    _index = _n;
  }

  void _initialize(int seed) {
    _state[0] = seed & 0xffffffff;
    for (var index = 1; index < _n; index++) {
      final previous = _state[index - 1];
      _state[index] =
          (1812433253 * (previous ^ (previous >> 30)) + index) & 0xffffffff;
    }
  }

  int _next32() {
    if (_index >= _n) _twist();
    var value = _state[_index++];
    value ^= value >> 11;
    value ^= (value << 7) & 0x9d2c5680;
    value ^= (value << 15) & 0xefc60000;
    value ^= value >> 18;
    return value & 0xffffffff;
  }

  void _twist() {
    for (var index = 0; index < _n; index++) {
      final combined =
          (_state[index] & _upperMask) |
          (_state[(index + 1) % _n] & _lowerMask);
      var value = _state[(index + _m) % _n] ^ (combined >> 1);
      if ((combined & 1) != 0) value ^= _matrixA;
      _state[index] = value & 0xffffffff;
    }
    _index = 0;
  }

  int _getrandbits(int bitCount) => _next32() >> (32 - bitCount);

  int _randbelow(int upper) {
    final bitCount = upper.bitLength;
    while (true) {
      final value = _getrandbits(bitCount);
      if (value < upper) return value;
    }
  }

  void shuffle<T>(List<T> values) {
    for (var index = values.length - 1; index > 0; index--) {
      final other = _randbelow(index + 1);
      final value = values[index];
      values[index] = values[other];
      values[other] = value;
    }
  }
}
