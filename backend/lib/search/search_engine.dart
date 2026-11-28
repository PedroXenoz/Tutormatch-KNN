import 'dart:math' as math;

import '../profile/profile_rules.dart';
import 'search_models.dart';

class SearchEngine {
  static const weights = <String, double>{
    'subject': 0.35,
    'availability': 0.20,
    'budget': 0.15,
    'distance': 0.15,
    'styleGoal': 0.15,
  };

  static const _days = <String>[
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];

  static const _dayLabels = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const _barangayCentroids = <String, (double, double)>{
    'del pilar': (9.1202, 125.5361),
    'calibunan': (9.1020, 125.5210),
    'comagascas': (9.1390, 125.5480),
    'katugasan': (9.1080, 125.5010),
    'concepcion': (9.1320, 125.5400),
    'san agustin': (9.1450, 125.5300),
    'san jose': (9.1180, 125.5280),
    'mabini': (9.1100, 125.5450),
    'la union': (9.1350, 125.5150),
    'sanghan': (9.1000, 125.5400),
    'marang': (9.1500, 125.5600),
    'tagmamarkay': (9.0900, 125.5100),
    'tagongtong': (9.1600, 125.5200),
    'tubo-tubo': (9.0800, 125.5500),
  };

  static const _center = (9.1236, 125.5345);

  static const availabilityFilters = <String, List<SearchSlot>>{
    'weekday-am': [
      SearchSlot(day: 'mon', start: '06:00', end: '12:00'),
      SearchSlot(day: 'tue', start: '06:00', end: '12:00'),
      SearchSlot(day: 'wed', start: '06:00', end: '12:00'),
      SearchSlot(day: 'thu', start: '06:00', end: '12:00'),
      SearchSlot(day: 'fri', start: '06:00', end: '12:00'),
    ],
    'weekday-pm': [
      SearchSlot(day: 'mon', start: '12:00', end: '18:00'),
      SearchSlot(day: 'tue', start: '12:00', end: '18:00'),
      SearchSlot(day: 'wed', start: '12:00', end: '18:00'),
      SearchSlot(day: 'thu', start: '12:00', end: '18:00'),
      SearchSlot(day: 'fri', start: '12:00', end: '18:00'),
    ],
    'weekday-eve': [
      SearchSlot(day: 'mon', start: '18:00', end: '24:00'),
      SearchSlot(day: 'tue', start: '18:00', end: '24:00'),
      SearchSlot(day: 'wed', start: '18:00', end: '24:00'),
      SearchSlot(day: 'thu', start: '18:00', end: '24:00'),
      SearchSlot(day: 'fri', start: '18:00', end: '24:00'),
    ],
    'weekend': [
      SearchSlot(day: 'sat', start: '00:00', end: '24:00'),
      SearchSlot(day: 'sun', start: '00:00', end: '24:00'),
    ],
  };

  static SearchResultPage search({
    required SearchProfile viewer,
    required List<SearchProfile> candidates,
    required SearchCriteria criteria,
    Set<int> blockedUserIds = const {},
    bool softSubject = false,
  }) {
    final filtered = candidates
        .where(
          (candidate) =>
              !blockedUserIds.contains(candidate.userId) &&
              _candidateMatches(
                viewer,
                candidate,
                criteria,
                criteria.maxDistanceMeters,
                softSubject: softSubject,
              ),
        )
        .toList();
    final relaxedFilters = <String>[];
    if (criteria.maxDistanceMeters != null && filtered.length < 3) {
      final wider = candidates
          .where(
            (candidate) =>
                !blockedUserIds.contains(candidate.userId) &&
                _candidateMatches(
                  viewer,
                  candidate,
                  criteria,
                  null,
                  softSubject: softSubject,
                ),
          )
          .toList();
      if (wider.length > filtered.length) {
        filtered
          ..clear()
          ..addAll(wider);
        relaxedFilters.add('distance');
      }
    }

    final scored = <_ScoredResult>[];
    for (final candidate in filtered) {
      final distance = distanceMeters(viewer, candidate);
      scored.add(
        _ScoredResult(
          profile: candidate,
          distanceMeters: distance,
          match: score(
            viewer: viewer,
            candidate: candidate,
            criteria: criteria,
            distanceMeters: distance,
          ),
        ),
      );
    }

    var visible = scored.where((item) => item.score >= 50).toList();
    if (visible.isEmpty && scored.isNotEmpty) {
      visible = scored;
      for (final item in visible) {
        const warning = 'Low match score. Try widening your search.';
        if (!item.warnings.contains(warning)) item.warnings.add(warning);
      }
    }

    _sort(visible, criteria.sort);
    final total = visible.length;
    final start = (criteria.page - 1) * criteria.limit;
    final pageResults = visible.skip(start).take(criteria.limit).map((item) {
      return <String, Object?>{
        'profile': item.profile.toPublicJson(
          distanceMeters: item.distanceMeters,
        ),
        'match': item.toJson(),
      };
    }).toList();
    return SearchResultPage(
      total: total,
      page: criteria.page,
      limit: criteria.limit,
      results: pageResults,
      relaxedFilters: relaxedFilters,
      suggestions: _suggestions(viewer, criteria, total, relaxedFilters),
    );
  }

  static Map<String, Object?> score({
    required SearchProfile viewer,
    required SearchProfile candidate,
    required SearchCriteria criteria,
    required int? distanceMeters,
  }) {
    final subject = _subjectScore(
      viewer.subjects,
      candidate.subjects,
      subjectId: criteria.subjectId,
      level: criteria.level,
    );
    final targetSlots = criteria.availability.isNotEmpty
        ? criteria.availability
        : viewer.availability;
    final availability = _availabilityScore(
      targetSlots,
      candidate.availability,
    );
    final budget = _budgetScore(viewer, candidate, criteria);
    final distance = _distanceScore(
      candidate,
      distanceMeters,
      criteria.maxDistanceMeters,
    );
    final styleGoal = _styleGoalScore(viewer, candidate, criteria);
    final features = <String, double>{
      'subject': subject.score,
      'availability': availability.score,
      'budget': budget.score,
      'distance': distance,
      'styleGoal': styleGoal.score,
    };
    final weighted = weights.entries.fold<double>(
      0,
      (sum, entry) => sum + entry.value * features[entry.key]!,
    );
    final numericScore = _roundHalfEven(
      weighted * 100,
    ).toInt().clamp(0, 100).toInt();
    final warnings = <String>[
      if (budget.warning != null) budget.warning!,
      if (distanceMeters == null &&
          (candidate.format == 'in_person' || candidate.format == 'both'))
        'Distance is unavailable for this barangay.',
    ];
    final reasons = _buildReasons(
      viewer: viewer,
      candidate: candidate,
      criteria: criteria,
      features: features,
      subject: subject,
      availability: availability,
      distanceMeters: distanceMeters,
      styleGoal: styleGoal,
    );
    return {
      'score': numericScore,
      'scoreMode': 'one-sided',
      'band': bandForScore(numericScore),
      'reasons': reasons,
      'availabilityOverlap': availability.overlap
          .map((slot) => slot.toJson())
          .toList(),
      'warnings': warnings,
      'breakdown': {
        for (final entry in weights.entries)
          entry.key: _roundHalfEven(entry.value * features[entry.key]!, 4),
      },
    };
  }

  static String bandForScore(int score) {
    if (score >= 85) return 'excellent';
    if (score >= 70) return 'good';
    if (score >= 50) return 'fair';
    return 'low';
  }

  static int? distanceMeters(SearchProfile viewer, SearchProfile candidate) {
    final from = _barangayCoordinates(viewer.areaBarangay, viewer.areaCity);
    final to = _barangayCoordinates(candidate.areaBarangay, candidate.areaCity);
    if (from == null || to == null) return null;
    const radius = 6371000.0;
    final lat1 = _radians(from.$1);
    final lat2 = _radians(to.$1);
    final deltaLat = _radians(to.$1 - from.$1);
    final deltaLon = _radians(to.$2 - from.$2);
    final haversine =
        math.pow(math.sin(deltaLat / 2), 2) +
        math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(deltaLon / 2), 2);
    final meters = 2 * radius * math.asin(math.sqrt(haversine));
    return (_roundHalfEven(meters / 100) * 100).toInt();
  }

  static bool _candidateMatches(
    SearchProfile viewer,
    SearchProfile candidate,
    SearchCriteria criteria,
    int? maxDistanceMeters, {
    required bool softSubject,
  }) {
    if (!candidate.accountActive ||
        !candidate.emailVerified ||
        !candidate.onboardingCompleted ||
        (candidate.bio ?? '').trim().length < 10 ||
        (candidate.areaBarangay ?? '').trim().isEmpty ||
        candidate.format == null ||
        candidate.subjects.isEmpty ||
        candidate.availability.isEmpty) {
      return false;
    }
    if (candidate.role == 'tutor' && candidate.rateCentavos == null) {
      return false;
    }
    if (candidate.role == 'student' &&
        (candidate.budgetMinCentavos == null ||
            candidate.budgetMaxCentavos == null)) {
      return false;
    }
    if (candidate.role == viewer.role ||
        !_formatCompatible(viewer.format, candidate.format) ||
        !_formatMatchesFilter(criteria.format, candidate.format)) {
      return false;
    }

    if (viewer.role == 'student' &&
        criteria.hardMaxRate != null &&
        candidate.rateCentavos != null &&
        candidate.rateCentavos! > criteria.hardMaxRate!) {
      return false;
    }
    if (viewer.role == 'tutor' &&
        criteria.hardMinBudget != null &&
        candidate.budgetMaxCentavos != null &&
        candidate.budgetMaxCentavos! < criteria.hardMinBudget!) {
      return false;
    }
    if (!softSubject &&
        criteria.subjectId != null &&
        !candidate.subjects.any(
          (subject) => subject.id == criteria.subjectId,
        )) {
      return false;
    }
    if (criteria.availability.isNotEmpty &&
        _overlapIntervals(
          criteria.availability,
          candidate.availability,
        ).isEmpty) {
      return false;
    }
    if (maxDistanceMeters != null &&
        (candidate.format == 'in_person' || candidate.format == 'both')) {
      final distance = distanceMeters(viewer, candidate);
      if (distance != null && distance > maxDistanceMeters) return false;
    }
    if (criteria.q.isNotEmpty) {
      final haystack = [
        candidate.headline ?? '',
        candidate.bio ?? '',
        candidate.areaBarangay ?? '',
        candidate.areaCity ?? '',
        candidate.name,
        for (final subject in candidate.subjects) subject.name,
        for (final subject in candidate.subjects) subject.category,
      ].join(' ').toLowerCase();
      final terms = criteria.q.toLowerCase().split(RegExp(r'\s+'));
      if (!terms.every(haystack.contains)) return false;
    }
    return true;
  }

  static bool _formatCompatible(String? left, String? right) {
    if (left == null || left.isEmpty || right == null || right.isEmpty) {
      return true;
    }
    if (left == 'both' || right == 'both') return true;
    return left == right;
  }

  static bool _formatMatchesFilter(String? requested, String? candidate) {
    if (requested == null || requested.isEmpty || requested == 'any') {
      return true;
    }
    if (requested == 'online') {
      return candidate == 'online' || candidate == 'both';
    }
    if (requested == 'in_person') {
      return candidate == 'in_person' || candidate == 'both';
    }
    if (requested == 'both') return candidate == 'both';
    return true;
  }

  static _SubjectScore _subjectScore(
    List<SearchSubject> viewer,
    List<SearchSubject> candidate, {
    required String? subjectId,
    required String? level,
  }) {
    final candidateMatches = candidate
        .where((subject) => subject.id == subjectId)
        .toList();
    if (subjectId != null) {
      if (candidateMatches.isEmpty) return const _SubjectScore(0, null);
      if (level == null) {
        return _SubjectScore(1, candidateMatches.first);
      }
      var best = candidateMatches.first;
      var bestScore = _levelCloseness(best.level, level);
      for (final match in candidateMatches.skip(1)) {
        final score = _levelCloseness(match.level, level);
        if (score > bestScore) {
          best = match;
          bestScore = score;
        }
      }
      return _SubjectScore(bestScore, best);
    }

    final viewerIds = viewer.map((subject) => subject.id).toSet();
    if (viewerIds.isEmpty) return const _SubjectScore(0.5, null);
    final candidateIds = candidate.map((subject) => subject.id).toSet();
    final common = viewerIds.intersection(candidateIds);
    if (common.isEmpty) return const _SubjectScore(0, null);
    final jaccard = common.length / viewerIds.union(candidateIds).length;
    final levelScores = <double>[];
    for (final id in common) {
      final viewerLevels = viewer
          .where((subject) => subject.id == id)
          .map((subject) => subject.level);
      final candidateLevels = candidate
          .where((subject) => subject.id == id)
          .map((subject) => subject.level);
      levelScores.add(
        candidateLevels
            .expand(
              (candidateLevel) => viewerLevels.map(
                (viewerLevel) => _levelCloseness(candidateLevel, viewerLevel),
              ),
            )
            .reduce(math.max),
      );
    }
    final levelAverage =
        levelScores.reduce((left, right) => left + right) / levelScores.length;
    final score = 0.6 * jaccard + 0.4 * levelAverage;
    SearchSubject? bestSubject;
    var bestLevelScore = -1.0;
    for (final subject in candidate) {
      if (!common.contains(subject.id)) continue;
      final closeness = viewer
          .where((viewerSubject) => viewerSubject.id == subject.id)
          .map(
            (viewerSubject) =>
                _levelCloseness(subject.level, viewerSubject.level),
          )
          .reduce(math.max);
      if (closeness > bestLevelScore) {
        bestLevelScore = closeness;
        bestSubject = subject;
      }
    }
    return _SubjectScore(score, bestSubject);
  }

  static double _levelCloseness(String left, String right) {
    final leftIndex = ProfileRules.levels.indexOf(left);
    final rightIndex = ProfileRules.levels.indexOf(right);
    if (leftIndex < 0 || rightIndex < 0) return 0.5;
    final difference = (leftIndex - rightIndex).abs();
    if (difference == 0) return 1;
    if (difference == 1) return 0.75;
    if (difference == 2) return 0.5;
    return 0.25;
  }

  static _AvailabilityScore _availabilityScore(
    List<SearchSlot> target,
    List<SearchSlot> candidate,
  ) {
    final mergedTarget = _overlapIntervals(target, target);
    final targetMinutes = _overlapMinutes(mergedTarget);
    if (targetMinutes == 0) {
      return const _AvailabilityScore(0.5, []);
    }
    final overlap = _overlapIntervals(target, candidate);
    final score = math
        .min(1.0, _overlapMinutes(overlap) / targetMinutes)
        .toDouble();
    return _AvailabilityScore(score, overlap);
  }

  static List<SearchSlot> _overlapIntervals(
    List<SearchSlot> leftSlots,
    List<SearchSlot> rightSlots,
  ) {
    final grouped = <String, List<(int, int)>>{};
    for (final left in leftSlots) {
      final leftStart = _toMinutes(left.start);
      final leftEnd = _toMinutes(left.end);
      if (leftStart == null || leftEnd == null || leftStart >= leftEnd) {
        continue;
      }
      for (final right in rightSlots) {
        if (left.day != right.day) continue;
        final rightStart = _toMinutes(right.start);
        final rightEnd = _toMinutes(right.end);
        if (rightStart == null || rightEnd == null) continue;
        final start = math.max(leftStart, rightStart);
        final end = math.min(leftEnd, rightEnd);
        if (start < end)
          grouped.putIfAbsent(left.day, () => []).add((start, end));
      }
    }

    final merged = <SearchSlot>[];
    for (final day in _days) {
      final intervals = (grouped[day] ?? const <(int, int)>[]).toList();
      intervals.sort((left, right) {
        final startOrder = left.$1.compareTo(right.$1);
        return startOrder != 0 ? startOrder : left.$2.compareTo(right.$2);
      });
      for (final interval in intervals) {
        if (merged.isNotEmpty &&
            merged.last.day == day &&
            interval.$1 <= _toMinutes(merged.last.end)!) {
          final previous = merged.removeLast();
          merged.add(
            SearchSlot(
              day: day,
              start: previous.start,
              end: _minutesText(
                math.max(_toMinutes(previous.end)!, interval.$2),
              ),
            ),
          );
        } else {
          merged.add(
            SearchSlot(
              day: day,
              start: _minutesText(interval.$1),
              end: _minutesText(interval.$2),
            ),
          );
        }
      }
    }
    return merged;
  }

  static int _overlapMinutes(List<SearchSlot> intervals) =>
      intervals.fold<int>(0, (total, slot) {
        final start = _toMinutes(slot.start);
        final end = _toMinutes(slot.end);
        if (start == null || end == null || end <= start) return total;
        return total + end - start;
      });

  static _BudgetScore _budgetScore(
    SearchProfile viewer,
    SearchProfile candidate,
    SearchCriteria criteria,
  ) {
    if (viewer.role == 'student') {
      final rate = candidate.rateCentavos;
      final budget = criteria.hardMaxRate ?? viewer.budgetMaxCentavos;
      if (rate == null || budget == null || budget <= 0) {
        return const _BudgetScore(0.5, null);
      }
      if (rate <= budget) return const _BudgetScore(1, null);
      final over = rate - budget;
      final score = math.max(0.0, 1 - over / math.max(budget, 1));
      return _BudgetScore(
        score,
        '${_moneyText(over)} above your '
        '${_moneyText(budget)} budget',
      );
    }

    final studentBudget = candidate.budgetMaxCentavos;
    final rate = criteria.hardMinBudget ?? viewer.rateCentavos;
    if (studentBudget == null || rate == null || rate <= 0) {
      return const _BudgetScore(0.5, null);
    }
    if (studentBudget >= rate) return const _BudgetScore(1, null);
    final short = rate - studentBudget;
    final score = math.max(0.0, 1 - short / math.max(rate, 1));
    return _BudgetScore(
      score,
      'Budget is ${_moneyText(short)} below your ${_moneyText(rate)} rate',
    );
  }

  static double _distanceScore(
    SearchProfile candidate,
    int? distanceMeters,
    int? maxDistanceMeters,
  ) {
    if (candidate.format == 'online') return 1;
    if (distanceMeters == null) return 0.5;
    final radius = maxDistanceMeters != null && maxDistanceMeters > 0
        ? maxDistanceMeters
        : 20000;
    return (1 - distanceMeters / radius).clamp(0.0, 1.0).toDouble();
  }

  static _StyleGoalScore _styleGoalScore(
    SearchProfile viewer,
    SearchProfile candidate,
    SearchCriteria criteria,
  ) {
    final styleTarget = criteria.styleFilter.isNotEmpty
        ? criteria.styleFilter
        : viewer.styleTags;
    final goalTarget = criteria.goalFilter.isNotEmpty
        ? criteria.goalFilter
        : viewer.goalTags;
    final style = _jaccard(styleTarget, candidate.styleTags);
    final goal = _jaccard(goalTarget, candidate.goalTags);
    final parts = [if (style != null) style, if (goal != null) goal];
    if (parts.isEmpty) return const _StyleGoalScore(0.5, [], []);
    final styleCommon =
        styleTarget.where(candidate.styleTags.contains).toSet().toList()
          ..sort();
    final goalCommon =
        goalTarget.where(candidate.goalTags.contains).toSet().toList()..sort();
    return _StyleGoalScore(
      parts.reduce((left, right) => left + right) / parts.length,
      styleCommon,
      goalCommon,
    );
  }

  static double? _jaccard(List<String> left, List<String> right) {
    final leftSet = left.toSet();
    final rightSet = right.toSet();
    if (leftSet.isEmpty || rightSet.isEmpty) return null;
    return leftSet.intersection(rightSet).length /
        leftSet.union(rightSet).length;
  }

  static List<Map<String, Object?>> _buildReasons({
    required SearchProfile viewer,
    required SearchProfile candidate,
    required SearchCriteria criteria,
    required Map<String, double> features,
    required _SubjectScore subject,
    required _AvailabilityScore availability,
    required int? distanceMeters,
    required _StyleGoalScore styleGoal,
  }) {
    final reasons = <_Reason>[];
    void add(String type, String label, double contribution) {
      reasons.add(_Reason(type, label, contribution, reasons.length));
    }

    if (features['subject']! >= 0.55 && subject.subject != null) {
      final label = viewer.role == 'student'
          ? 'Teaches ${subject.subject!.name}'
          : 'Needs help with ${subject.subject!.name}';
      add('subject', label, weights['subject']! * features['subject']!);
    }
    if (features['availability']! >= 0.25 && availability.overlap.isNotEmpty) {
      add(
        'availability',
        'Free ${_availabilitySummary(availability.overlap)}',
        weights['availability']! * features['availability']!,
      );
    }
    if (features['budget']! >= 0.85) {
      if (viewer.role == 'student') {
        final budget = criteria.hardMaxRate ?? viewer.budgetMaxCentavos;
        if (budget != null) {
          add(
            'budget',
            'Within your ${_moneyText(budget)} budget',
            weights['budget']! * features['budget']!,
          );
        }
      } else {
        final rate = criteria.hardMinBudget ?? viewer.rateCentavos;
        if (rate != null) {
          add(
            'budget',
            'Budget covers your ${_moneyText(rate)} rate',
            weights['budget']! * features['budget']!,
          );
        }
      }
    }
    if (features['distance']! >= 0.55 &&
        distanceMeters != null &&
        candidate.format != 'online') {
      final label = switch (distanceMeters) {
        0 => 'Same barangay',
        < 1000 => 'Only $distanceMeters m away',
        _ => 'Only ${(distanceMeters / 1000).toStringAsFixed(1)} km away',
      };
      add('distance', label, weights['distance']! * features['distance']!);
    }
    if (styleGoal.styleCommon.isNotEmpty) {
      final tags = styleGoal.styleCommon
          .take(2)
          .map((tag) => tag.replaceAll('_', ' '))
          .join(', ');
      final label = viewer.role == 'student'
          ? 'Uses a $tags style'
          : 'Prefers $tags learning';
      add('style', label, weights['styleGoal']! * features['styleGoal']!);
    }
    if (styleGoal.goalCommon.isNotEmpty) {
      final tags = styleGoal.goalCommon
          .take(2)
          .map((tag) => tag.replaceAll('_', ' '))
          .join(', ');
      add(
        'goal',
        'Shares your $tags goal',
        weights['styleGoal']! * features['styleGoal']!,
      );
    }
    if (candidate.verified) {
      add('verification', 'Verified profile', 0.02);
    }
    if (candidate.responseTimeMins != null && candidate.responseTimeMins! > 0) {
      add(
        'response',
        'Usually replies in ${candidate.responseTimeMins} min',
        0.01,
      );
    }
    reasons.sort((left, right) {
      final byContribution = right.contribution.compareTo(left.contribution);
      return byContribution != 0
          ? byContribution
          : left.order.compareTo(right.order);
    });
    return [
      for (final reason in reasons.take(3))
        {'type': reason.type, 'label': reason.label},
    ];
  }

  static String _availabilitySummary(List<SearchSlot> overlap) {
    final dayNames = <String>[];
    for (final slot in overlap) {
      final index = _days.indexOf(slot.day);
      if (index >= 0 && !dayNames.contains(_dayLabels[index])) {
        dayNames.add(_dayLabels[index]);
      }
    }
    final ranges = <String>[];
    for (final slot in overlap) {
      final label = _rangeLabel(slot.start, slot.end);
      if (!ranges.contains(label)) ranges.add(label);
    }
    var days = dayNames.take(2).join(' & ');
    if (dayNames.length > 2) days += ' + ${dayNames.length - 2} more';
    if (ranges.isEmpty) return days;
    return '$days, ${ranges.first}';
  }

  static String _rangeLabel(String start, String end) {
    final startMinutes = _toMinutes(start);
    final endMinutes = _toMinutes(end);
    if (startMinutes == null || endMinutes == null) return '$start–$end';
    final startHour = (startMinutes ~/ 60) % 24;
    final endHour = (endMinutes ~/ 60) % 24;
    final startSuffix = startHour < 12 ? 'AM' : 'PM';
    final endSuffix = endHour < 12 ? 'AM' : 'PM';
    final startDisplay = startHour % 12 == 0 ? 12 : startHour % 12;
    final endDisplay = endHour % 12 == 0 ? 12 : endHour % 12;
    if (startMinutes % 60 == 0 && endMinutes % 60 == 0) {
      if (startSuffix == endSuffix)
        return '$startDisplay–$endDisplay $endSuffix';
      return '$startDisplay $startSuffix–$endDisplay $endSuffix';
    }
    return '${_timeLabel(start)}–${_timeLabel(end)}';
  }

  static String _timeLabel(String value) {
    final minutes = _toMinutes(value);
    if (minutes == null) return value;
    final hour = (minutes ~/ 60) % 24;
    final minute = minutes % 60;
    final suffix = hour < 12 ? 'AM' : 'PM';
    final display = hour % 12 == 0 ? 12 : hour % 12;
    return minute > 0
        ? '$display:${minute.toString().padLeft(2, '0')} $suffix'
        : '$display $suffix';
  }

  static String _moneyText(int centavos) {
    final pesos = centavos / 100;
    final amount = pesos == pesos.truncateToDouble()
        ? pesos.toInt().toString()
        : pesos.toStringAsFixed(2);
    final groups = amount.split('.');
    final whole = groups.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '₱$whole${groups.length > 1 ? '.${groups[1]}' : ''}';
  }

  static int? _toMinutes(String value) {
    final text = value.trim();
    if (text == '24:00') return 24 * 60;
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
    if (match == null) return null;
    final hours = int.parse(match.group(1)!);
    final minutes = int.parse(match.group(2)!);
    if (hours > 24 || minutes > 59 || (hours == 24 && minutes != 0)) {
      return null;
    }
    return hours * 60 + minutes;
  }

  static String _minutesText(int value) {
    final minutes = value.clamp(0, 24 * 60);
    if (minutes == 24 * 60) return '24:00';
    return '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
        '${(minutes % 60).toString().padLeft(2, '0')}';
  }

  static (double, double)? _barangayCoordinates(
    String? barangay,
    String? city,
  ) {
    if (barangay == null || barangay.isEmpty) return null;
    if (city != null &&
        city.isNotEmpty &&
        !city.toLowerCase().contains('cabadbaran')) {
      return null;
    }
    var text = barangay.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
    text = text
        .replaceAll(RegExp(r'\b(brgy|barangay|poblacion|pob)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;
    final known = _barangayCentroids[text];
    if (known != null) return known;
    final digits = RegExp(r'\d+').firstMatch(text);
    if (digits == null) return null;
    final number = int.parse(digits.group(0)!);
    final angle = (number % 12) * (2 * math.pi / 12);
    const radius = 0.012;
    return (
      _center.$1 + radius * math.cos(angle),
      _center.$2 + radius * math.sin(angle),
    );
  }

  static double _radians(double value) => value * math.pi / 180;

  static double _roundHalfEven(double value, [int decimals = 0]) {
    final factor = math.pow(10, decimals).toDouble();
    final scaled = value * factor;
    final lower = scaled.floor();
    final fraction = scaled - lower;
    final rounded = fraction == 0.5
        ? (lower.isEven ? lower : lower + 1)
        : scaled.round();
    return rounded / factor;
  }

  static void _sort(List<_ScoredResult> results, String sort) {
    int compareNullableInt(int? left, int? right) {
      if (left == null) return right == null ? 0 : 1;
      if (right == null) return -1;
      return left.compareTo(right);
    }

    results.sort((left, right) {
      switch (sort) {
        case 'distance':
          final distance = compareNullableInt(
            left.distanceMeters,
            right.distanceMeters,
          );
          if (distance != 0) return distance;
          final score = right.score.compareTo(left.score);
          if (score != 0) return score;
          break;
        case 'rate':
          final rate = compareNullableInt(
            left.profile.rateCentavos,
            right.profile.rateCentavos,
          );
          if (rate != 0) return rate;
          final score = right.score.compareTo(left.score);
          if (score != 0) return score;
          break;
        case 'budget':
          final budget = compareNullableInt(
            right.profile.budgetMaxCentavos,
            left.profile.budgetMaxCentavos,
          );
          if (budget != 0) return budget;
          final score = right.score.compareTo(left.score);
          if (score != 0) return score;
          break;
        default:
          final score = right.score.compareTo(left.score);
          if (score != 0) return score;
          final distance = compareNullableInt(
            left.distanceMeters,
            right.distanceMeters,
          );
          if (distance != 0) return distance;
          final name = left.profile.name.compareTo(right.profile.name);
          if (name != 0) return name;
      }
      return (left.profile.id ?? 0).compareTo(right.profile.id ?? 0);
    });
  }

  static List<String> _suggestions(
    SearchProfile viewer,
    SearchCriteria criteria,
    int total,
    List<String> relaxed,
  ) {
    final tips = <String>[];
    final roleWord = viewer.role == 'student' ? 'tutors' : 'students';
    if (total == 0) {
      if (criteria.format != null) {
        tips.add('Try any format to see more $roleWord');
      }
      if (criteria.maxDistanceMeters != null) {
        tips.add('Widen your distance or choose Any distance');
      }
      if (criteria.availability.isNotEmpty) {
        tips.add('Clear the availability filter');
      }
      if (criteria.subjectId != null) tips.add('Try a broader subject');
      if (criteria.q.isNotEmpty) tips.add('Try a shorter keyword');
      if (criteria.hardMaxRate != null || criteria.hardMinBudget != null) {
        tips.add(
          viewer.role == 'student' ? 'Raise your budget' : 'Lower your rate',
        );
      }
      tips.add('Clear a filter and search again');
    } else if (total < 3) {
      tips.add('Add more subjects or availability to improve matches');
    }
    if (relaxed.isNotEmpty)
      tips.add('Distance was widened to show more matches');
    return tips.toSet().take(4).toList();
  }
}

class _SubjectScore {
  const _SubjectScore(this.score, this.subject);

  final double score;
  final SearchSubject? subject;
}

class _AvailabilityScore {
  const _AvailabilityScore(this.score, this.overlap);

  final double score;
  final List<SearchSlot> overlap;
}

class _BudgetScore {
  const _BudgetScore(this.score, this.warning);

  final double score;
  final String? warning;
}

class _StyleGoalScore {
  const _StyleGoalScore(this.score, this.styleCommon, this.goalCommon);

  final double score;
  final List<String> styleCommon;
  final List<String> goalCommon;
}

class _Reason {
  const _Reason(this.type, this.label, this.contribution, this.order);

  final String type;
  final String label;
  final double contribution;
  final int order;
}

class _ScoredResult {
  _ScoredResult({
    required this.profile,
    required this.distanceMeters,
    required this.match,
  });

  final SearchProfile profile;
  final int? distanceMeters;
  final Map<String, Object?> match;
  int get score => match['score']! as int;
  List<String> get warnings => match['warnings']! as List<String>;

  Map<String, Object?> toJson() => match;
}
