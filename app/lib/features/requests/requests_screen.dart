import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';

class RequestsScreen extends ConsumerStatefulWidget {
  const RequestsScreen({super.key});

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen> {
  String _box = 'incoming';
  String _status = 'pending';
  List<Map<String, dynamic>> _requests = const [];
  bool _loading = true;
  bool _actionBusy = false;
  String? _error;
  int _page = 1;
  int _total = 0;
  static const _limit = 10;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final page = append ? _page + 1 : 1;
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/api/requests',
            queryParameters: {
              'box': _box,
              if (_status != 'all') 'status': _status,
              'page': page,
              'limit': _limit,
            },
          );
      final requests = _mapList(response['requests']);
      if (mounted) {
        setState(() {
          _requests = append ? [..._requests, ...requests] : requests;
          _page = page;
          _total = _intValue(response['total'], requests.length);
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _act(Map<String, dynamic> request, String action) async {
    final id = request['id'];
    if (id == null) return;
    setState(() {
      _actionBusy = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .patch(
            '/api/requests/${Uri.encodeComponent(id.toString())}',
            data: {'action': action},
          );
      await _load();
      final conversationId = response['conversationId'];
      if (action == 'accept' && conversationId != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Request accepted. Chat is ready.')),
        );
        context.go('/app/chats/$conversationId');
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Requests',
      subtitle: 'A conversation opens once a request is accepted.',
      child: Column(
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'incoming', label: Text('Incoming')),
              ButtonSegment(value: 'outgoing', label: Text('Outgoing')),
            ],
            selected: {_box},
            onSelectionChanged: (value) {
              setState(() => _box = value.first);
              _load();
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'pending', child: Text('Pending')),
              DropdownMenuItem(value: 'accepted', child: Text('Accepted')),
              DropdownMenuItem(value: 'declined', child: Text('Declined')),
              DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
              DropdownMenuItem(value: 'expired', child: Text('Expired')),
              DropdownMenuItem(value: 'all', child: Text('All')),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() => _status = value);
              _load();
            },
          ),
          const SizedBox(height: 10),
          if (_error != null) ...[
            AppError(_error!, onRetry: _load),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: _loading && _requests.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _requests.isEmpty
                ? const AppEmpty(
                    title: 'No requests here',
                    message:
                        'Requests appear after someone sends an introduction.',
                    icon: Icons.inbox_outlined,
                  )
                : ListView(
                    children: [
                      for (final request in _requests) _requestCard(request),
                      if (_requests.length < _total)
                        OutlinedButton(
                          onPressed: _loading
                              ? null
                              : () => _load(append: true),
                          child: const Text('Load more'),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final incoming = _box == 'incoming';
    final other = _map(incoming ? request['from'] : request['to']);
    final subject = _map(request['subject']);
    final status = request['status']?.toString() ?? 'pending';
    final preferred = _mapList(request['preferredSlots']);
    final name = other['name']?.toString() ?? 'TutorMatch member';
    final photo = other['photoUrl']?.toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: context.appPalette.creamBorder,
                  backgroundImage: photo == null || photo.isEmpty
                      ? null
                      : NetworkImage(
                          ref.read(apiClientProvider).resolveMediaUrl(photo),
                        ),
                  child: photo == null || photo.isEmpty
                      ? Text(name.substring(0, 1).toUpperCase())
                      : null,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${subject['name'] ?? 'Subject'} · ${other['role'] ?? ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                _StatusPill(status),
              ],
            ),
            const SizedBox(height: 12),
            Text(request['message']?.toString() ?? ''),
            if (preferred.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                preferred
                    .map(
                      (slot) =>
                          '${slot['day']} ${slot['start']}-${slot['end']}',
                    )
                    .join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Format: ${request['format'] ?? 'not specified'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (status == 'accepted')
              OutlinedButton.icon(
                onPressed: () {
                  final conversationId = request['conversationId'];
                  if (conversationId != null) {
                    context.go('/app/chats/$conversationId');
                  } else {
                    context.go('/app/chats');
                  }
                },
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Open chat'),
              )
            else if (status == 'pending')
              Row(
                children: [
                  if (incoming)
                    Expanded(
                      child: FilledButton(
                        onPressed: _actionBusy
                            ? null
                            : () => _act(request, 'accept'),
                        child: const Text('Accept'),
                      ),
                    ),
                  if (incoming) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _actionBusy
                          ? null
                          : () =>
                                _act(request, incoming ? 'decline' : 'cancel'),
                      child: Text(incoming ? 'Decline' : 'Cancel'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = status == 'accepted'
        ? context.appPalette.success
        : status == 'pending'
        ? AppColors.orange
        : context.appPalette.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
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
