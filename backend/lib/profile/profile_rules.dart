class CompletenessResult {
  const CompletenessResult({
    required this.percent,
    required this.requiredComplete,
    required this.missing,
  });

  final int percent;
  final bool requiredComplete;
  final List<Map<String, Object?>> missing;
}

class ProfileRules {
  static const levels = <String>[
    'elementary',
    'high_school',
    'senior_high',
    'college',
    'adult',
  ];

  static const days = <String>['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  static const styleTags = <String>{
    'visual',
    'step_by_step',
    'discussion',
    'practice',
    'real_world',
    'structured',
  };

  static const goalTags = <String>{
    'exam_prep',
    'conceptual',
    'confidence',
    'homework',
    'skill_building',
    'grades',
  };

  static const formats = <String>{'online', 'in_person', 'both'};
  static const statuses = <String>{
    'active',
    'away',
    'accepting',
    'not_accepting',
  };
  static const genders = <String>{
    'male',
    'female',
    'other',
    'prefer_not_to_say',
  };

  static CompletenessResult completeness({
    required Map<String, Object?> profile,
    required List<Map<String, Object?>> subjects,
    required List<Map<String, Object?>> availability,
  }) {
    final missing = <Map<String, Object?>>[];
    var percent = 0;
    final bio = (profile['bio'] as String? ?? '').trim();
    final hasBio = bio.length >= 10;

    void add(bool complete, int weight, String field, String label) {
      if (complete) {
        percent += weight;
      } else {
        missing.add({'field': field, 'label': label, 'weight': weight});
      }
    }

    add(hasBio, 10, 'bio', 'Write a short bio (at least 10 characters)');
    add(
      profile['photo_url'] != null,
      5,
      'photoUrl',
      'Add a profile photo (optional)',
    );
    add(subjects.isNotEmpty, 20, 'subjects', 'Add at least one subject');
    add(
      (profile['goal_tags'] as List<Object?>? ?? const []).isNotEmpty,
      10,
      'goalTags',
      'Choose a learning goal',
    );
    add(
      (profile['style_tags'] as List<Object?>? ?? const []).isNotEmpty,
      5,
      'styleTags',
      'Choose a teaching or learning style',
    );
    add(
      availability.isNotEmpty,
      20,
      'availability',
      'Add at least one availability slot',
    );

    final hasPrice = profile['role'] == 'tutor'
        ? profile['rate_centavos'] != null
        : profile['budget_min_centavos'] != null &&
              profile['budget_max_centavos'] != null;
    add(
      hasPrice,
      10,
      profile['role'] == 'tutor' ? 'rate' : 'budget',
      profile['role'] == 'tutor'
          ? 'Add your hourly rate'
          : 'Add your budget range',
    );
    add(profile['format'] != null, 5, 'format', 'Choose a session format');
    final hasBarangay = (profile['area_barangay'] as String? ?? '')
        .trim()
        .isNotEmpty;
    add(hasBarangay, 10, 'area', 'Add your barangay');
    add(
      profile['verified_at'] != null,
      5,
      'verification',
      'Verify your tutor profile (optional)',
    );

    return CompletenessResult(
      percent: percent.clamp(0, 100).toInt(),
      requiredComplete:
          hasBio &&
          subjects.isNotEmpty &&
          availability.isNotEmpty &&
          hasPrice &&
          profile['format'] != null &&
          hasBarangay,
      missing: missing,
    );
  }

  static List<String>? parseTags(
    Object? value, {
    required Set<String> allowed,
    required String field,
    required Map<String, String> errors,
  }) {
    if (value == null) return [];
    if (value is! List) {
      errors[field] = 'Choose valid options.';
      return null;
    }
    final result = <String>[];
    for (final item in value) {
      if (item is! String || !allowed.contains(item.trim())) {
        errors[field] = 'Choose valid options.';
        return null;
      }
      final tag = item.trim();
      if (!result.contains(tag)) result.add(tag);
    }
    if (result.length > 6) {
      errors[field] = 'Choose up to 6 options.';
      return null;
    }
    return result;
  }

  static List<Map<String, Object?>>? parseSubjects(
    Object? value, {
    required Set<String> subjectIds,
    required String role,
    required Map<String, String> errors,
  }) {
    if (value is! List) {
      errors['subjects'] = 'Choose at least one subject.';
      return null;
    }
    if (value.length > 8) {
      errors['subjects'] = 'Choose up to 8 subjects.';
      return null;
    }
    final result = <Map<String, Object?>>[];
    final seen = <String>{};
    final kind = role == 'tutor' ? 'teach' : 'need';
    for (final item in value) {
      if (item is! Map) {
        errors['subjects'] = 'Choose valid subjects.';
        return null;
      }
      final id = item['id'];
      final level = item['level'];
      if (id is! String || !subjectIds.contains(id.trim())) {
        errors['subjects'] = 'Choose a valid subject.';
        return null;
      }
      if (level is! String || !levels.contains(level.trim())) {
        errors['subjects'] = 'Choose a level for each subject.';
        return null;
      }
      final normalizedId = id.trim();
      final normalizedLevel = level.trim();
      final key = '$normalizedId|$normalizedLevel';
      if (seen.add(key)) {
        result.add({
          'id': normalizedId,
          'level': normalizedLevel,
          'kind': kind,
        });
      }
    }
    return result;
  }

  static List<Map<String, Object?>>? parseAvailability(
    Object? value, {
    required Map<String, String> errors,
  }) {
    if (value is! List) {
      errors['availability'] = 'Add at least one availability slot.';
      return null;
    }
    if (value.length > 21) {
      errors['availability'] = 'Choose up to 21 slots.';
      return null;
    }
    final result = <Map<String, Object?>>[];
    final seen = <String>{};
    for (final item in value) {
      if (item is! Map) {
        errors['availability'] = 'Choose valid availability slots.';
        return null;
      }
      final dayValue = item['day'];
      final startValue = item['start'];
      final endValue = item['end'];
      if (dayValue is! String ||
          !days.contains(dayValue.trim().toLowerCase())) {
        errors['availability'] = 'Choose a valid day.';
        return null;
      }
      final day = dayValue.trim().toLowerCase();
      if (startValue is! String ||
          endValue is! String ||
          !_validTime(startValue) ||
          !_validTime(endValue)) {
        errors['availability'] = 'Choose valid start and end times.';
        return null;
      }
      final startText = startValue.trim();
      final endText = endValue.trim();
      final start = _minutes(startText);
      final end = _minutes(endText);
      if (start >= end) {
        errors['availability'] = 'End time must be after start time.';
        return null;
      }
      final key = '$day|$startText|$endText';
      if (!seen.add(key)) continue;
      for (final existing in result) {
        if (existing['day'] == day &&
            start < (existing['endMinutes']! as int) &&
            (existing['startMinutes']! as int) < end) {
          errors['availability'] = 'Availability slots cannot overlap.';
          return null;
        }
      }
      result.add({
        'day': day,
        'start': startText,
        'end': endText,
        'startMinutes': start,
        'endMinutes': end,
      });
    }
    return result;
  }

  static int? parseMoney(
    Object? value, {
    required String field,
    required Map<String, String> errors,
  }) {
    if (value == null || value == '') return null;
    final amount = value is int ? value : int.tryParse(value.toString());
    if (amount == null) {
      errors[field] = 'Enter a whole number.';
      return null;
    }
    if (amount < 0 || amount > 1000000) {
      errors[field] = 'Enter an amount between 0 and 10,000 PHP.';
      return null;
    }
    return amount;
  }

  static String? timeText(Object? value) {
    if (value is! String) return null;
    return value;
  }

  static bool _validTime(String value) =>
      RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value.trim());

  static int _minutes(String value) {
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }
}
