import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../safety/safety_widgets.dart';
import 'legitimacy_proof_widgets.dart';

class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen({required this.profileId, super.key});

  final String profileId;

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PublicProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileId != widget.profileId) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/profiles/${Uri.encodeComponent(widget.profileId)}');
      if (mounted) {
        setState(() {
          _profile = _map(response['profile']);
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return AppPage(
      title: 'Profile',
      actions: [
        if (profile != null)
          PopupMenuButton<String>(
            tooltip: 'Safety options',
            onSelected: (action) {
              if (action == 'report') _report(profile);
              if (action == 'block') _block(profile);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'report', child: Text('Report')),
              PopupMenuItem(value: 'block', child: Text('Block')),
            ],
          ),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? AppError(_error!, onRetry: _load)
          : profile == null
          ? const AppEmpty(title: 'Profile unavailable')
          : ListView(
              children: [
                _profileHeader(profile),
                const SizedBox(height: 18),
                _factCard(profile),
                const SizedBox(height: 18),
                const SectionHeading('About'),
                Text(profile['bio']?.toString() ?? 'No bio added yet.'),
                const SizedBox(height: 18),
                const SectionHeading('Subjects'),
                for (final subject in _mapList(profile['subjects']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(subject['name']?.toString() ?? 'Subject'),
                    subtitle: Text(subject['level']?.toString() ?? ''),
                  ),
                const SizedBox(height: 12),
                const SectionHeading('Availability'),
                for (final slot in _mapList(profile['availability']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.schedule),
                    title: Text(
                      '${_dayName(slot['day']?.toString())} · '
                      '${slot['start'] ?? ''}–${slot['end'] ?? ''}',
                    ),
                  ),
                if (profile['role'] == 'tutor') ...[
                  const SizedBox(height: 16),
                  const SectionHeading('Proof of legitimacy'),
                  LegitimacyProofGallery(
                    proofs: parseLegitimacyProofs(profile['legitimacyProofs']),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => _showRequestSheet(context, profile),
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Send a request'),
                ),
                const SizedBox(height: 22),
              ],
            ),
    );
  }

  Future<void> _report(Map<String, dynamic> profile) async {
    final userId = profile['userId'];
    if (userId == null) return;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => SafetyReportDialog(reportedUserId: userId),
    );
    if (result == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Report submitted.')));
    }
  }

  Future<void> _block(Map<String, dynamic> profile) async {
    final userId = profile['userId'];
    if (userId == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Block this person?'),
        content: const Text(
          'They will be hidden from your search and shared chats will be locked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref
          .read(apiClientProvider)
          .post('/api/blocks/${Uri.encodeComponent(userId.toString())}');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Account blocked.')));
        context.go('/app/search');
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Widget _profileHeader(Map<String, dynamic> profile) {
    final name = profile['name']?.toString() ?? 'TutorMatch member';
    final photo = profile['photoUrl']?.toString();
    final api = ref.read(apiClientProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 38,
              backgroundColor: context.appPalette.creamBorder,
              backgroundImage: photo == null || photo.isEmpty
                  ? null
                  : NetworkImage(api.resolveMediaUrl(photo)),
              onBackgroundImageError: photo == null || photo.isEmpty
                  ? null
                  : (_, _) {},
              child: photo == null || photo.isEmpty
                  ? Text(name.substring(0, 1).toUpperCase())
                  : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: Theme.of(context).textTheme.titleLarge),
                  Text(
                    profile['role']?.toString() ?? '',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (profile['verified'] == true)
                    Row(
                      children: [
                        Icon(
                          Icons.verified,
                          size: 16,
                          color: context.appPalette.success,
                        ),
                        SizedBox(width: 4),
                        Text('Verified'),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        if (profile['headline'] != null) ...[
          const SizedBox(height: 14),
          Text(
            profile['headline'].toString(),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ],
    );
  }

  Widget _factCard(Map<String, dynamic> profile) {
    final area = _map(profile['area']);
    final rate = profile['rateCentavos'];
    final minBudget = profile['budgetMinCentavos'];
    final maxBudget = profile['budgetMaxCentavos'];
    final price = profile['role'] == 'tutor'
        ? rate is num
              ? '₱${(rate / 100).toStringAsFixed(0)} / hour'
              : 'Rate not listed'
        : minBudget is num && maxBudget is num
        ? '₱${(minBudget / 100).toStringAsFixed(0)}–'
              '₱${(maxBudget / 100).toStringAsFixed(0)} / hour'
        : 'Budget not listed';
    final subjects = _mapList(profile['subjects']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FactRow(
              icon: Icons.location_on_outlined,
              text: [area['barangay'], area['city']]
                  .where((part) => part != null && part.toString().isNotEmpty)
                  .join(', '),
            ),
            _FactRow(icon: Icons.payments_outlined, text: price),
            _FactRow(
              icon: Icons.laptop_mac_outlined,
              text: _formatLabel(profile['format']?.toString()),
            ),
            if (subjects.isNotEmpty)
              _FactRow(
                icon: Icons.menu_book_outlined,
                text: subjects
                    .take(3)
                    .map((item) => item['name']?.toString() ?? '')
                    .join(', '),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRequestSheet(
    BuildContext context,
    Map<String, dynamic> profile,
  ) async {
    final response = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _RequestSheet(profile: profile),
    );
    if (response == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Request sent.')));
    }
  }
}

class MyProfileScreen extends ConsumerStatefulWidget {
  const MyProfileScreen({super.key});

  @override
  ConsumerState<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends ConsumerState<MyProfileScreen> {
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _completeness;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get('/api/me/profile'),
        api.get('/api/me/completeness'),
      ]);
      if (mounted) {
        setState(() {
          _profile = _map(responses[0]['profile']);
          _completeness = responses[1];
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return AppPage(
      title: 'My profile',
      actions: [
        IconButton(
          onPressed: () => context.go('/app/profile/edit'),
          tooltip: 'Edit profile',
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? AppError(_error!, onRetry: _load)
          : profile == null
          ? const AppEmpty(title: 'Profile unavailable')
          : ListView(
              children: [
                _OwnerHeader(profile: profile),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Profile completeness',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text('${_completeness?['percent'] ?? 0}%'),
                          ],
                        ),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: (_num(_completeness?['percent']) / 100).clamp(
                            0,
                            1,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final missing in _mapList(
                          _completeness?['missing'],
                        ))
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              '• ${missing['label'] ?? missing['field'] ?? 'Complete your profile'}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeading('About me'),
                Text(profile['bio']?.toString() ?? 'Add a short bio.'),
                if (profile['role'] == 'tutor') ...[
                  const SizedBox(height: 16),
                  const SectionHeading('Proof of legitimacy'),
                  LegitimacyProofGallery(
                    proofs: parseLegitimacyProofs(profile['legitimacyProofs']),
                    emptyText:
                        'Add proof pictures in Edit profile so students can check your achievements.',
                  ),
                ],
                const SizedBox(height: 16),
                const SectionHeading('Location and privacy'),
                Text(
                  '${_map(profile['area'])['barangay'] ?? 'Barangay not set'}, '
                  '${_map(profile['area'])['city'] ?? ''}',
                ),
                const SizedBox(height: 8),
                Text(
                  profile['showPhone'] == true
                      ? 'Phone is visible to accepted matches.'
                      : 'Phone is hidden from other members.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  profile['showAddress'] == true
                      ? 'Address is visible to accepted matches.'
                      : 'Address is hidden from other members.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: () => context.go('/app/blocked'),
                  icon: const Icon(Icons.block_outlined),
                  label: const Text('Blocked accounts'),
                ),
                const SizedBox(height: 12),
                const AppSignOutButton(),
              ],
            ),
    );
  }
}

class _OwnerHeader extends ConsumerWidget {
  const _OwnerHeader({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = profile['name']?.toString() ?? 'Your profile';
    final photo = profile['photoUrl']?.toString();
    return Row(
      children: [
        CircleAvatar(
          radius: 34,
          backgroundColor: context.appPalette.creamBorder,
          backgroundImage: photo == null || photo.isEmpty
              ? null
              : NetworkImage(
                  ref.read(apiClientProvider).resolveMediaUrl(photo),
                ),
          onBackgroundImageError: photo == null || photo.isEmpty
              ? null
              : (_, _) {},
          child: photo == null || photo.isEmpty
              ? Text(name.substring(0, 1).toUpperCase())
              : null,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleLarge),
              Text(
                profile['role']?.toString() ?? '',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RequestSheet extends ConsumerStatefulWidget {
  const _RequestSheet({required this.profile});

  final Map<String, dynamic> profile;

  @override
  ConsumerState<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends ConsumerState<_RequestSheet> {
  final _message = TextEditingController();
  String? _subjectId;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final subjects = _mapList(widget.profile['subjects']);
    _subjectId = subjects.isNotEmpty ? subjects.first['id']?.toString() : null;
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final targetUserId = widget.profile['userId'];
    if (targetUserId == null || _subjectId == null) {
      setState(() => _error = 'This profile cannot receive a request yet.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/requests',
            data: {
              'toUserId': targetUserId,
              'subjectId': _subjectId,
              'message': _message.text.trim(),
              'preferredSlots': _mapList(widget.profile['availability'])
                  .take(2)
                  .map(
                    (slot) => {
                      'day': slot['day'],
                      'start': slot['start'],
                      'end': slot['end'],
                    },
                  )
                  .toList(),
              'format': widget.profile['format'] ?? 'both',
            },
          );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjects = _mapList(widget.profile['subjects']);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Introduce yourself',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            if (_error != null)
              Text(_error!, style: TextStyle(color: context.appPalette.error)),
            DropdownButtonFormField<String>(
              initialValue: _subjectId,
              decoration: const InputDecoration(labelText: 'Subject'),
              items: [
                for (final subject in subjects)
                  DropdownMenuItem(
                    value: subject['id']?.toString(),
                    child: Text(subject['name']?.toString() ?? 'Subject'),
                  ),
              ],
              onChanged: (value) => setState(() => _subjectId = value),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _message,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'A short message',
                hintText: 'What would you like help with?',
              ),
            ),
            const SizedBox(height: 12),
            BusyButton(label: 'Send request', busy: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 19, color: context.appPalette.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

String _dayName(String? day) {
  const names = {
    'mon': 'Monday',
    'tue': 'Tuesday',
    'wed': 'Wednesday',
    'thu': 'Thursday',
    'fri': 'Friday',
    'sat': 'Saturday',
    'sun': 'Sunday',
  };
  return names[day?.toLowerCase()] ?? day ?? 'Day';
}

String _formatLabel(String? format) => switch (format) {
  'online' => 'Online',
  'in_person' => 'In person',
  'both' => 'Online or in person',
  _ => 'Format not listed',
};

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

num _num(Object? value) => value is num ? value : num.tryParse('$value') ?? 0;
