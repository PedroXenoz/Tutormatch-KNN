import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  List<Map<String, dynamic>> _notifications = const [];
  bool _unreadOnly = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _page = 1;
  int _total = 0;
  int _unreadCount = 0;
  static const _limit = 20;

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
            '/api/notifications',
            queryParameters: {
              if (_unreadOnly) 'unread': true,
              'page': page,
              'limit': _limit,
            },
          );
      final items = _mapList(response['notifications']);
      if (mounted) {
        setState(() {
          _notifications = append ? [..._notifications, ...items] : items;
          _page = page;
          _total = _intValue(response['total'], items.length);
          _unreadCount = _intValue(
            response['unreadCount'] ?? response['unread'],
            0,
          );
          _loading = false;
        });
        ref.invalidate(unreadNotificationsProvider);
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

  Future<void> _markRead(Map<String, dynamic> notification) async {
    final id = notification['id'];
    if (id == null) return;
    try {
      await ref
          .read(apiClientProvider)
          .patch(
            '/api/notifications/${Uri.encodeComponent(id.toString())}/read',
          );
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _markAllRead() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).patch('/api/notifications/read-all');
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Notifications',
      actions: [
        if (_unreadCount > 0)
          TextButton(
            onPressed: _busy ? null : _markAllRead,
            child: const Text('Mark all read'),
          ),
      ],
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _unreadCount == 1 ? '1 unread' : '$_unreadCount unread',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              FilterChip(
                label: const Text('Unread only'),
                selected: _unreadOnly,
                onSelected: (value) {
                  setState(() => _unreadOnly = value);
                  _load();
                },
              ),
            ],
          ),
          if (_error != null) AppError(_error!, onRetry: _load),
          Expanded(
            child: _loading && _notifications.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _notifications.isEmpty
                ? const AppEmpty(
                    title: 'All caught up',
                    message:
                        'New requests, messages, and sessions appear here.',
                    icon: Icons.notifications_none,
                  )
                : ListView(
                    children: [
                      for (final notification in _notifications)
                        _notificationTile(notification),
                      if (_notifications.length < _total)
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

  Widget _notificationTile(Map<String, dynamic> notification) {
    final payload = _map(notification['payload']);
    final isRead = notification['readAt'] != null;
    final type = notification['type']?.toString() ?? 'update';
    final actor = payload['actorName']?.toString();
    final title = _notificationTitle(type, actor);
    final timestamp = notification['createdAt']?.toString() ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        leading: Icon(
          isRead ? Icons.notifications_none : Icons.notifications_active,
          color: isRead ? context.appPalette.muted : AppColors.orange,
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(_formatTimestamp(timestamp)),
        trailing: isRead
            ? null
            : IconButton(
                tooltip: 'Mark as read',
                onPressed: () => _markRead(notification),
                icon: const Icon(Icons.done),
              ),
        onTap: () {
          if (!isRead) _markRead(notification);
          final conversationId = payload['conversationId'];
          if (conversationId != null) {
            context.go('/app/chats/$conversationId');
          } else if (payload['requestId'] != null) {
            context.go('/app/requests');
          }
        },
      ),
    );
  }
}

String _notificationTitle(String type, String? actor) {
  final who = actor ?? 'Someone';
  return switch (type) {
    'request_received' => '$who sent you a request',
    'request_accepted' => '$who accepted your request',
    'request_declined' => '$who declined your request',
    'message_received' => 'New message from $who',
    'session_proposed' => '$who proposed a session',
    'session_accepted' => '$who accepted a session',
    'session_declined' => '$who declined a session',
    'session_rescheduled' => '$who suggested a new time',
    'session_cancelled' => '$who cancelled a session',
    'session_completed' => 'Your session with $who is complete',
    _ => 'You have a new update',
  };
}

String _formatTimestamp(String value) {
  final date = DateTime.tryParse(value);
  if (date == null) return '';
  final local = date.toLocal();
  return '${local.month}/${local.day} · '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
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
