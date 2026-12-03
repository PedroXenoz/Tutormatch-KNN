class SearchSubject {
  const SearchSubject({
    required this.id,
    required this.name,
    required this.category,
    required this.level,
  });

  final String id;
  final String name;
  final String category;
  final String level;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'level': level};
}

class SearchSlot {
  const SearchSlot({required this.day, required this.start, required this.end});

  final String day;
  final String start;
  final String end;

  Map<String, Object?> toJson() => {'day': day, 'start': start, 'end': end};
}

class SearchProfile {
  const SearchProfile({
    required this.id,
    required this.userId,
    required this.role,
    required this.name,
    this.photoUrl,
    this.headline,
    this.bio,
    this.gender,
    this.school,
    this.gradeLevel,
    this.course,
    this.education,
    this.experienceYears,
    this.status,
    this.format,
    this.areaBarangay,
    this.areaCity,
    this.rateCentavos,
    this.budgetMinCentavos,
    this.budgetMaxCentavos,
    this.currency = 'PHP',
    this.completeness = 0,
    this.onboardingCompleted = false,
    this.accountActive = true,
    this.emailVerified = true,
    this.verified = false,
    this.responseTimeMins,
    this.lastActiveAt,
    this.subjects = const [],
    this.styleTags = const [],
    this.goalTags = const [],
    this.availability = const [],
  });

  final int? id;
  final int userId;
  final String role;
  final String name;
  final String? photoUrl;
  final String? headline;
  final String? bio;
  final String? gender;
  final String? school;
  final String? gradeLevel;
  final String? course;
  final String? education;
  final int? experienceYears;
  final String? status;
  final String? format;
  final String? areaBarangay;
  final String? areaCity;
  final int? rateCentavos;
  final int? budgetMinCentavos;
  final int? budgetMaxCentavos;
  final String currency;
  final int completeness;
  final bool onboardingCompleted;
  final bool accountActive;
  final bool emailVerified;
  final bool verified;
  final int? responseTimeMins;
  final DateTime? lastActiveAt;
  final List<SearchSubject> subjects;
  final List<String> styleTags;
  final List<String> goalTags;
  final List<SearchSlot> availability;

  Map<String, Object?> toPublicJson({required int? distanceMeters}) => {
    'id': id,
    'userId': userId,
    'role': role,
    'name': name,
    'photoUrl': photoUrl,
    'headline': headline,
    'bio': bio,
    'gender': gender,
    'school': school,
    'gradeLevel': gradeLevel,
    'course': course,
    'education': education,
    'experienceYears': experienceYears,
    'status': status,
    'format': format,
    'area': {'barangay': areaBarangay, 'city': areaCity ?? 'Cabadbaran City'},
    'distanceMeters': distanceMeters,
    'subjects': subjects.map((subject) => subject.toJson()).toList(),
    'styleTags': styleTags,
    'goalTags': goalTags,
    'availability': availability.map((slot) => slot.toJson()).toList(),
    'verified': verified,
    'responseTimeMins': responseTimeMins,
    'lastActiveAt': _dateTimeText(lastActiveAt),
    'reviews': {'count': 0, 'average': null},
    if (role == 'tutor') 'rateCentavos': rateCentavos,
    if (role == 'student') ...{
      'budgetMinCentavos': budgetMinCentavos,
      'budgetMaxCentavos': budgetMaxCentavos,
    },
  };

  static String? _dateTimeText(DateTime? value) {
    if (value == null) return null;
    return value.toUtc().toIso8601String().replaceFirst(
      RegExp(r'\.000Z$'),
      'Z',
    );
  }
}

class SearchCriteria {
  const SearchCriteria({
    this.q = '',
    this.subjectId,
    this.level,
    this.format,
    this.hardMaxRate,
    this.hardMinBudget,
    this.maxDistanceMeters,
    this.availabilityRaw = '',
    this.availability = const [],
    this.styleRaw = '',
    this.styleFilter = const [],
    this.goalRaw = '',
    this.goalFilter = const [],
    this.sort = 'score',
    this.page = 1,
    this.limit = 10,
  });

  final String q;
  final String? subjectId;
  final String? level;
  final String? format;
  final int? hardMaxRate;
  final int? hardMinBudget;
  final int? maxDistanceMeters;
  final String availabilityRaw;
  final List<SearchSlot> availability;
  final String styleRaw;
  final List<String> styleFilter;
  final String goalRaw;
  final List<String> goalFilter;
  final String sort;
  final int page;
  final int limit;

  Map<String, Object?> toQueryJson(String role) => {
    'q': q.isEmpty ? null : q,
    'subjectId': subjectId,
    'level': level,
    'format': format,
    'maxRateCentavos': role == 'student' ? hardMaxRate : null,
    'minBudgetCentavos': role == 'tutor' ? hardMinBudget : null,
    'availability': availabilityRaw.isEmpty ? null : availabilityRaw,
    'maxDistanceMeters': maxDistanceMeters,
    'style': styleRaw.isEmpty ? null : styleRaw,
    'goal': goalRaw.isEmpty ? null : goalRaw,
    'sort': sort,
    'page': page,
    'limit': limit,
  };
}

class SearchResultPage {
  const SearchResultPage({
    required this.total,
    required this.page,
    required this.limit,
    required this.results,
    required this.relaxedFilters,
    required this.suggestions,
  });

  final int total;
  final int page;
  final int limit;
  final List<Map<String, Object?>> results;
  final List<String> relaxedFilters;
  final List<String> suggestions;
}
