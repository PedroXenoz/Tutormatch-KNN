import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../profile/legitimacy_proof_widgets.dart';

const _weekdays = <String, String>{
  'mon': 'Mon',
  'tue': 'Tue',
  'wed': 'Wed',
  'thu': 'Thu',
  'fri': 'Fri',
  'sat': 'Sat',
  'sun': 'Sun',
};

const _styles = <String, String>{
  'visual': 'Visual',
  'step_by_step': 'Step by step',
  'discussion': 'Discussion',
  'practice': 'Practice',
  'real_world': 'Real world',
  'structured': 'Structured',
};

const _goals = <String, String>{
  'exam_prep': 'Exam prep',
  'conceptual': 'Understanding',
  'confidence': 'Confidence',
  'homework': 'Homework',
  'skill_building': 'Skills',
  'grades': 'Grades',
};

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _query = TextEditingController();
  final _price = TextEditingController();
  final _distance = TextEditingController(text: '10');
  final _selectedDays = <String>{};
  final _selectedStyles = <String>{};
  final _selectedGoals = <String>{};
  final _pendingFeedback = <int>{};

  List<Map<String, dynamic>> _subjects = const [];
  List<Map<String, dynamic>> _levels = const [];
  List<Map<String, dynamic>> _results = const [];
  List<dynamic> _relaxedFilters = const [];
  List<dynamic> _suggestions = const [];
  Map<String, dynamic>? _rankingInfo;
  String? _subjectId;
  String? _level;
  String _format = 'both';
  String _sort = 'score';
  bool _filtersExpanded = false;
  bool _submitted = false;
  bool _loadingReference = true;
  bool _searching = false;
  String? _error;
  int _page = 1;
  int _total = 0;
  int _limit = 10;

  @override
  void initState() {
    super.initState();
    _loadFilters();
  }

  @override
  void dispose() {
    _query.dispose();
    _price.dispose();
    _distance.dispose();
    super.dispose();
  }

  Future<void> _loadFilters() async {
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get('/api/subjects'),
        api.get('/api/levels'),
      ]);
      if (!mounted) return;
      setState(() {
        _subjects = _mapList(responses[0]['subjects']);
        _levels = _mapList(responses[1]['levels']);
        _loadingReference = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loadingReference = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _search({bool append = false}) async {
    if (_searching) return;

    final role = ref.read(authControllerProvider).user?.role ?? 'student';
    final isStudent = role == 'student';
    final path = isStudent ? '/api/search/tutors' : '/api/search/students';
    final query = <String, Object?>{
      'page': append ? _page + 1 : 1,
      'limit': _limit,
      'sort': _sort,
    };
    if (_query.text.trim().isNotEmpty) query['q'] = _query.text.trim();
    if (_subjectId != null) query['subjectId'] = _subjectId;
    if (_level != null) query['level'] = _level;
    if (_format.isNotEmpty) query['format'] = _format;
    final amount = num.tryParse(_price.text.trim());
    if (amount != null && amount > 0) {
      query[isStudent ? 'maxRateCentavos' : 'minBudgetCentavos'] =
          (amount * 100).round();
    }
    final maxDistance = num.tryParse(_distance.text.trim());
    if (maxDistance != null && maxDistance > 0) {
      query['maxDistanceMeters'] = (maxDistance * 1000).round();
    }
    if (_selectedDays.isNotEmpty) {
      query['availability'] = _selectedDays
          .map((day) => '$day:18:00-20:00')
          .join(',');
    }
    if (_selectedStyles.isNotEmpty) {
      query['style'] = _selectedStyles.join(',');
    }
    if (_selectedGoals.isNotEmpty) query['goal'] = _selectedGoals.join(',');

    setState(() {
      _submitted = true;
      _searching = true;
      _error = null;
      if (!append) {
        _page = 1;
        _results = const [];
        _relaxedFilters = const [];
        _rankingInfo = null;
      }
    });
    final searchTimer = Stopwatch()..start();
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(path, queryParameters: query);
      final found = _mapList(response['results']);
      if (!mounted) return;
      setState(() {
        _results = append ? [..._results, ...found] : found;
        _page = _intValue(response['page'], append ? _page + 1 : 1);
        _limit = _intValue(response['limit'], _limit);
        _total = _intValue(response['total'], found.length);
        _relaxedFilters = response['relaxedFilters'] is List
            ? response['relaxedFilters'] as List<dynamic>
            : const [];
        _suggestions = response['suggestions'] is List
            ? response['suggestions'] as List<dynamic>
            : const [];
        _rankingInfo = response['ranking'] is Map
            ? _map(response['ranking'])
            : null;
      });
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      final remaining = const Duration(milliseconds: 700) - searchTimer.elapsed;
      if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _submitMatchFeedback(int impressionId, bool isGoodMatch) async {
    if (_pendingFeedback.contains(impressionId)) return;
    setState(() => _pendingFeedback.add(impressionId));
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/search/impressions/$impressionId/feedback',
            data: {'isGoodMatch': isGoodMatch},
          );
      if (!mounted) return;
      setState(() {
        _results = [
          for (final result in _results)
            if (_intValue(result['impressionId'], -1) == impressionId)
              {...result, 'isGoodMatch': isGoodMatch}
            else
              result,
        ];
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _pendingFeedback.remove(impressionId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).user?.role ?? 'student';
    final isStudent = role == 'student';
    final rankedTutorCount = _rankingInfo == null
        ? 0
        : _intValue(_rankingInfo!['fittedTutorCount'], 0);
    return AppPage(
      title: isStudent ? 'Find a tutor' : 'Find a student',
      subtitle:
          'Search when you are ready. Results are never shown automatically.',
      child: ListView(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 620;
              final searchField = TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Subject or keyword',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onSubmitted: (_) => _search(),
              );
              final searchButton = BusyButton(
                label: 'Search',
                busy: _searching,
                onPressed: () => _search(),
              );
              final filterButton = OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _filtersExpanded = !_filtersExpanded),
                icon: Icon(
                  _filtersExpanded
                      ? Icons.tune_rounded
                      : Icons.filter_list_rounded,
                ),
                label: const Text('Filters'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              );
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: searchButton),
                        const SizedBox(width: 10),
                        Expanded(child: filterButton),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 12),
                  SizedBox(width: 148, child: searchButton),
                  const SizedBox(width: 10),
                  SizedBox(width: 140, child: filterButton),
                ],
              );
            },
          ),
          if (_filtersExpanded) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Refine your match',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 14),
                    _filterControls(isStudent),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (_error != null) ...[
            const SizedBox(height: 12),
            AppError(
              _error!,
              onRetry: _submitted ? () => _search() : _loadFilters,
            ),
          ],
          if (_loadingReference)
            const Padding(
              padding: EdgeInsets.all(14),
              child: LinearProgressIndicator(),
            ),
          if (_submitted) ...[
            const SizedBox(height: 18),
            if (_relaxedFilters.isNotEmpty) _relaxedNotice(),
            if (_searching)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _SearchScanner(
                  label: isStudent
                      ? 'Searching for tutors...'
                      : 'Searching for students...',
                ),
              ),
            if (!_searching && _error == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$_total matches'),
                    if (_rankingInfo != null) ...[
                      Text(
                        'KNN ranked $rankedTutorCount database '
                        '${rankedTutorCount == 1 ? 'tutor' : 'tutors'} '
                        'using nearest-neighbor distance.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            if (_results.isEmpty && !_searching && _error == null)
              const AppEmpty(
                title: 'No matches yet',
                message: 'Try a broader subject, format, budget, or distance.',
              ),
            for (final item in _results) _resultCard(item),
            if (_results.length < _total)
              OutlinedButton(
                onPressed: _searching ? null : () => _search(append: true),
                child: const Text('Load more'),
              ),
          ] else ...[
            const SizedBox(height: 22),
            const AppEmpty(
              title: 'Your next match starts here',
              message: 'Add a subject or keyword, choose filters if you like, and tap Search.',
              icon: Icons.auto_awesome_outlined,
            ),
          ],
          if (_suggestions.isNotEmpty && _submitted)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Try: ${_suggestions.join(' · ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 22),
        ],
      ),
    );
  }

  Widget _filterControls(bool isStudent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingReference) const LinearProgressIndicator(),
        DropdownButtonFormField<String>(
          initialValue: _subjectId,
          decoration: const InputDecoration(labelText: 'Subject'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Any subject')),
            for (final subject in _subjects)
              DropdownMenuItem(
                value: subject['id']?.toString(),
                child: Text(subject['name']?.toString() ?? ''),
              ),
          ],
          onChanged: (value) => setState(() => _subjectId = value),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _level,
          decoration: const InputDecoration(labelText: 'Level'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Any level')),
            for (final level in _levels)
              DropdownMenuItem(
                value: level['id']?.toString(),
                child: Text(level['label']?.toString() ?? ''),
              ),
          ],
          onChanged: (value) => setState(() => _level = value),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _format,
          decoration: const InputDecoration(labelText: 'Format'),
          items: const [
            DropdownMenuItem(value: 'both', child: Text('Any format')),
            DropdownMenuItem(value: 'online', child: Text('Online')),
            DropdownMenuItem(value: 'in_person', child: Text('In person')),
          ],
          onChanged: (value) => setState(() => _format = value ?? 'both'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _price,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: isStudent
                ? 'Maximum hourly budget (PHP)'
                : 'Minimum hourly budget (PHP)',
            prefixText: '₱ ',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _distance,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Maximum distance (km)',
            suffixText: 'km',
          ),
        ),
        const SizedBox(height: 14),
        Text('Available days', style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 6,
          children: [
            for (final day in _weekdays.entries)
              FilterChip(
                label: Text(day.value),
                selected: _selectedDays.contains(day.key),
                onSelected: (selected) => setState(() {
                  if (selected) {
                    _selectedDays.add(day.key);
                  } else {
                    _selectedDays.remove(day.key);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _tagFilters('Learning styles', _styles, _selectedStyles),
        const SizedBox(height: 8),
        _tagFilters('Goals', _goals, _selectedGoals),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _sort,
          decoration: const InputDecoration(labelText: 'Sort by'),
          items: [
            const DropdownMenuItem(value: 'score', child: Text('Best match')),
            const DropdownMenuItem(value: 'distance', child: Text('Nearest')),
            DropdownMenuItem(
              value: isStudent ? 'rate' : 'budget',
              child: Text(isStudent ? 'Lowest rate' : 'Highest budget'),
            ),
          ],
          onChanged: (value) => setState(() => _sort = value ?? 'score'),
        ),
      ],
    );
  }

  Widget _tagFilters(
    String title,
    Map<String, String> options,
    Set<String> selected,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 6,
          children: [
            for (final item in options.entries)
              FilterChip(
                label: Text(item.value),
                selected: selected.contains(item.key),
                onSelected: (value) => setState(() {
                  if (value) {
                    selected.add(item.key);
                  } else {
                    selected.remove(item.key);
                  }
                }),
              ),
          ],
        ),
      ],
    );
  }

  Widget _relaxedNotice() {
    final labels = _relaxedFilters.map((filter) {
      if (filter is Map) {
        return filter['label']?.toString() ??
            filter['filter']?.toString() ??
            filter['name']?.toString() ??
            'a filter';
      }
      return filter.toString();
    }).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        'We widened ${labels.join(', ')} to show more possible matches.',
        style: TextStyle(color: context.appPalette.ink),
      ),
    );
  }

  Widget _resultCard(Map<String, dynamic> item) {
    final profile = _map(item['profile']);
    final match = _map(item['match']);
    final name = profile['name']?.toString() ?? 'TutorMatch member';
    final role = profile['role']?.toString() ?? 'member';
    final subjects = _mapList(profile['subjects']);
    final overlap = match['availabilityOverlap'] ?? match['overlap'];
    final reasons = _mapList(match['reasons']);
    final warnings = match['warnings'] is List
        ? match['warnings'] as List<dynamic>
        : const <dynamic>[];
    final breakdown = _map(match['breakdown']);
    final bands = match['band']?.toString() ?? 'match';
    final score = match['score']?.toString() ?? '—';
    final knnDistance = match['knnDistance'] is num
        ? (match['knnDistance'] as num).toDouble()
        : null;
    final photo = profile['photoUrl']?.toString();
    final legitimacyProofs = parseLegitimacyProofs(profile['legitimacyProofs']);
    final id = profile['id'];
    final impressionId = int.tryParse(item['impressionId']?.toString() ?? '');
    final feedback = item['isGoodMatch'] is bool
        ? item['isGoodMatch'] as bool
        : null;
    final feedbackPending =
        impressionId != null && _pendingFeedback.contains(impressionId);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: id == null ? null : () => context.go('/app/profile/$id'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final identity = Row(
                    children: [
                      _Avatar(photoUrl: photo, name: name),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: Theme.of(context).textTheme.titleLarge,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (profile['verified'] == true)
                              Row(
                                children: [
                                  Icon(
                                    Icons.verified,
                                    size: 16,
                                    color: context.appPalette.success,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Verified',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            Text(
                              profile['headline']?.toString() ?? role,
                              style: Theme.of(context).textTheme.bodySmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  final scoreBadge = Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$score%',
                        style: const TextStyle(
                          color: AppColors.orange,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(bands, style: Theme.of(context).textTheme.bodySmall),
                      if (knnDistance != null)
                        Text(
                          'KNN distance ${knnDistance.toStringAsFixed(3)}',
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  );
                  if (constraints.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        identity,
                        Align(
                          alignment: Alignment.centerRight,
                          child: scoreBadge,
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: identity),
                      const SizedBox(width: 8),
                      scoreBadge,
                    ],
                  );
                },
              ),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final subject in subjects.take(4))
                      Chip(
                        label: Text(
                          '${subject['name'] ?? subject['id']}'
                          '${subject['level'] == null ? '' : ' · ${subject['level']}'}',
                        ),
                      ),
                  ],
                ),
              ],
              if (legitimacyProofs.isNotEmpty) ...[
                const SizedBox(height: 10),
                _SearchProofStrip(proofs: legitimacyProofs),
              ],
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final location = Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 17),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _barangay(profile),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  );
                  final availability = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.schedule, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        '${_listLength(overlap)} shared',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  );
                  if (constraints.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        location,
                        const SizedBox(height: 4),
                        availability,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: location),
                      const SizedBox(width: 8),
                      availability,
                    ],
                  );
                },
              ),
              if (reasons.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final reason in reasons.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: context.appPalette.success,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            reason['label']?.toString() ?? '',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final warning in warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 16,
                          color: AppColors.orange,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            warning is Map
                                ? (warning['label'] ??
                                          warning['message'] ??
                                          warning['text'] ??
                                          '')
                                      .toString()
                                : warning.toString(),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (breakdown.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final factor in breakdown.entries)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '${_titleCase(factor.key)} '
                          '${_scorePercent(factor.value)}',
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: id == null
                    ? null
                    : () => context.go('/app/profile/$id'),
                child: const Text('View profile'),
              ),
              if (impressionId != null) ...[
                const Divider(height: 20),
                Text(
                  feedbackPending
                      ? 'Saving your feedback...'
                      : 'Was this a good match?',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _submitMatchFeedback(impressionId, true),
                      icon: Icon(
                        feedback == true
                            ? Icons.check_circle
                            : Icons.thumb_up_alt_outlined,
                      ),
                      label: const Text('Good match'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _submitMatchFeedback(impressionId, false),
                      icon: Icon(
                        feedback == false
                            ? Icons.check_circle
                            : Icons.thumb_down_alt_outlined,
                      ),
                      label: const Text('Not a match'),
                    ),
                  ],
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Thanks for helping improve matches.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _barangay(Map<String, dynamic> profile) {
    final area = _map(profile['area']);
    final barangay = area['barangay']?.toString();
    final city = area['city']?.toString();
    if (barangay == null || barangay.isEmpty) return 'Location not shared';
    return city == null || city.isEmpty ? barangay : '$barangay, $city';
  }
}

class _SearchScanner extends StatefulWidget {
  const _SearchScanner({required this.label});

  final String label;

  @override
  State<_SearchScanner> createState() => _SearchScannerState();
}

class _SearchScannerState extends State<_SearchScanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1250),
      vsync: this,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.creamBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.radar, color: palette.orange, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'Scanning profiles and matching preferences',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Opacity(
                  opacity: 0.45 + _controller.value * 0.55,
                  child: child,
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: palette.orange,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            height: 12,
            decoration: BoxDecoration(
              color: palette.creamSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => CustomPaint(
                painter: _SearchScanPainter(
                  progress: Curves.easeInOut.transform(_controller.value),
                  scannerColor: palette.orange,
                  gridColor: palette.creamBorder,
                ),
                child: child,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchScanPainter extends CustomPainter {
  const _SearchScanPainter({
    required this.progress,
    required this.scannerColor,
    required this.gridColor,
  });

  final double progress;
  final Color scannerColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.75)
      ..strokeWidth = 1;
    for (var index = 1; index < 8; index++) {
      final x = size.width * index / 8;
      canvas.drawLine(Offset(x, 3), Offset(x, size.height - 3), gridPaint);
    }

    final scanX = size.width * (0.08 + progress * 0.84);
    final beamLeft = scanX > 18 ? scanX - 18 : 0.0;
    final beamRight = scanX + 18 < size.width ? scanX + 18 : size.width;
    final beamRect = Rect.fromLTRB(beamLeft, 0, beamRight, size.height);
    canvas.drawRect(
      beamRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            scannerColor.withValues(alpha: 0),
            scannerColor.withValues(alpha: 0.3),
            scannerColor.withValues(alpha: 0),
          ],
        ).createShader(beamRect),
    );
    canvas.drawLine(
      Offset(scanX, 0),
      Offset(scanX, size.height),
      Paint()
        ..color = scannerColor
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SearchScanPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.scannerColor != scannerColor ||
      oldDelegate.gridColor != gridColor;
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.photoUrl, required this.name});

  final String? photoUrl;
  final String name;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    final api = ProviderScope.containerOf(context).read(apiClientProvider);
    return CircleAvatar(
      radius: 25,
      backgroundColor: context.appPalette.creamBorder,
      backgroundImage: url == null || url.isEmpty
          ? null
          : NetworkImage(api.resolveMediaUrl(url)),
      onBackgroundImageError: url == null || url.isEmpty ? null : (_, _) {},
      child: url == null || url.isEmpty
          ? Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            )
          : null,
    );
  }
}

class _SearchProofStrip extends ConsumerWidget {
  const _SearchProofStrip({required this.proofs});

  final List<Map<String, dynamic>> proofs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    final label = proofs.length == 1
        ? '1 proof of legitimacy photo'
        : '${proofs.length} proof of legitimacy photos';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.fact_check_outlined,
              size: 16,
              color: context.appPalette.success,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: proofs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final proof = proofs[index];
              final resolvedUrl = api.resolveMediaUrl(
                proof['imageUrl']?.toString() ?? '',
              );
              final caption = proof['caption']?.toString() ?? '';
              return Tooltip(
                message: caption.isNotEmpty ? caption : 'View proof picture',
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: resolvedUrl.isEmpty
                      ? null
                      : () => showLegitimacyProofViewer(
                          context,
                          resolvedUrl: resolvedUrl,
                          caption: caption,
                        ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 72,
                      height: 54,
                      child: Image.network(
                        resolvedUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            ColoredBox(
                              color: context.appPalette.creamSoft,
                              child: const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                ),
                              ),
                            ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) return const {};
  return {for (final entry in value.entries) entry.key.toString(): entry.value};
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map) _map(item),
  ];
}

int _intValue(Object? value, int fallback) =>
    value is int ? value : int.tryParse('$value') ?? fallback;

int _listLength(Object? value) => value is List ? value.length : 0;

String _scorePercent(Object? value) {
  if (value is! num) return value?.toString() ?? '';
  final percent = value <= 1 ? value * 100 : value;
  return '${percent.round()}%';
}

String _titleCase(String value) => value
    .replaceAll(RegExp(r'([A-Z])'), r' $1')
    .replaceAll('_', ' ')
    .split(' ')
    .where((word) => word.isNotEmpty)
    .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
    .join(' ');
