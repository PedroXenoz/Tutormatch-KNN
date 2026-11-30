import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../safety/safety_widgets.dart';

class ConversationsScreen extends ConsumerStatefulWidget {
  const ConversationsScreen({super.key});

  @override
  ConsumerState<ConversationsScreen> createState() =>
      _ConversationsScreenState();
}

class _ConversationsScreenState extends ConsumerState<ConversationsScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _conversations = const [];
  bool _loading = true;
  String? _error;
  int _total = 0;
  int _page = 1;
  static const _limit = 20;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
            '/api/conversations',
            queryParameters: {'tab': 'all', 'page': page, 'limit': _limit},
          );
      final items = _mapList(response['conversations']);
      if (mounted) {
        setState(() {
          _conversations = append ? [..._conversations, ...items] : items;
          _page = page;
          _total = _intValue(response['total'], items.length);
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

  @override
  Widget build(BuildContext context) {
    final filtered = _conversations.where((conversation) {
      final other = _map(conversation['otherUser']);
      final subject = _map(conversation['subject']);
      final haystack = '${other['name'] ?? ''} ${subject['name'] ?? ''}'
          .toLowerCase();
      return haystack.contains(_search.text.trim().toLowerCase());
    }).toList();
    return AppPage(
      title: 'Chats',
      subtitle: 'Conversations are private and available after acceptance.',
      child: Column(
        children: [
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              labelText: 'Search conversations',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (_error != null) AppError(_error!, onRetry: _load),
          Expanded(
            child: _loading && _conversations.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                ? const AppEmpty(
                    title: 'No conversations yet',
                    message: 'Accept a request to start a private chat.',
                    icon: Icons.chat_bubble_outline,
                  )
                : ListView(
                    children: [
                      for (final conversation in filtered)
                        _conversationTile(conversation),
                      if (_conversations.length < _total)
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

  Widget _conversationTile(Map<String, dynamic> conversation) {
    final other = _map(conversation['otherUser']);
    final subject = _map(conversation['subject']);
    final last = _map(conversation['lastMessage']);
    final unread = _intValue(conversation['unreadCount'], 0);
    final name = other['name']?.toString() ?? 'TutorMatch member';
    final id = conversation['id'];
    final photo = other['photoUrl']?.toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: _Avatar(photoUrl: photo, name: name),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${subject['name'] ?? 'Conversation'} · '
          '${last['preview'] ?? 'Start a conversation'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: unread > 0
            ? Badge(label: Text(unread > 9 ? '9+' : '$unread'))
            : const Icon(Icons.chevron_right),
        onTap: id == null
            ? null
            : () => context.go(
                '/app/chats/${Uri.encodeComponent(id.toString())}',
              ),
      ),
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.conversationId, super.key});

  final String conversationId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final _message = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  Map<String, dynamic>? _conversation;
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _polling = false;
  bool _sending = false;
  bool _foreground = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_foreground && mounted) _poll();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _message.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _poll();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final id = Uri.encodeComponent(widget.conversationId);
      final responses = await Future.wait([
        api.get('/api/conversations/$id'),
        api.get(
          '/api/conversations/$id/messages',
          queryParameters: {'limit': 30},
        ),
      ]);
      final messages = _mapList(responses[1]['messages']);
      if (!mounted) return;
      setState(() {
        _conversation = _map(responses[0]['conversation']);
        _messages = messages;
        _loading = false;
      });
      await _markRead();
      _scrollToLatest();
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _poll() async {
    if (_polling || !_foreground || !mounted) return;
    _polling = true;
    try {
      final api = ref.read(apiClientProvider);
      final id = Uri.encodeComponent(widget.conversationId);
      final responses = await Future.wait([
        api.get('/api/conversations/$id'),
        api.get(
          '/api/conversations/$id/messages',
          queryParameters: {'limit': 30},
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _conversation = _map(responses[0]['conversation']);
        _messages = _mapList(responses[1]['messages']);
        _error = null;
      });
      await _markRead();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      _polling = false;
    }
  }

  Future<void> _markRead() async {
    if (_messages.isEmpty) return;
    final id = _messages.last['id'];
    if (id == null) return;
    try {
      await ref
          .read(apiClientProvider)
          .patch(
            '/api/conversations/${Uri.encodeComponent(widget.conversationId)}/read',
            data: {'lastMessageId': id},
          );
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _send() async {
    final body = _message.text.trim();
    if (body.isEmpty || body.length > 2000) {
      setState(() => _error = 'Messages must be 1–2,000 characters.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/conversations/${Uri.encodeComponent(widget.conversationId)}/messages',
            data: {'type': 'text', 'body': body},
          );
      _message.clear();
      await _poll();
      _scrollToLatest();
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conversation = _conversation;
    final other = _otherParticipant();
    final name = other['name']?.toString() ?? 'Conversation';
    final readOnly = conversation?['readOnly'] == true;
    final userId = ref.watch(authControllerProvider).user?.id;
    final latestSession = _map(conversation?['latestSession']);
    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Safety options',
            onSelected: (action) {
              if (action == 'report') _showReportDialog();
              if (action == 'block') _confirmBlock();
              if (action == 'profile' && other['id'] != null) {
                context.go('/app/profile/${other['id']}');
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'profile', child: Text('View profile')),
              PopupMenuItem(value: 'report', child: Text('Report')),
              PopupMenuItem(value: 'block', child: Text('Block')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _conversation == null
          ? AppError(_error ?? 'Conversation unavailable.', onRetry: _load)
          : Column(
              children: [
                if (readOnly)
                  Container(
                    width: double.infinity,
                    color: context.appPalette.error.withValues(alpha: 0.08),
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'This conversation is locked. New messages are unavailable.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.appPalette.error),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: context.appPalette.error),
                    ),
                  ),
                if (latestSession.isNotEmpty)
                  _SessionCard(
                    session: latestSession,
                    currentUserId: userId,
                    readOnly: readOnly,
                    onAction: _sessionAction,
                  ),
                if (latestSession.isEmpty && !readOnly)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _sessionAction('propose', const {}),
                      icon: const Icon(Icons.event_available),
                      label: const Text('Propose a session'),
                    ),
                  ),
                Expanded(
                  child: _messages.isEmpty
                      ? const AppEmpty(
                          title: 'Start a conversation',
                          message: 'Say hello and plan your first session.',
                          icon: Icons.chat_bubble_outline,
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            return _messageBubble(_messages[index], userId);
                          },
                        ),
                ),
                _chatComposer(readOnly),
              ],
            ),
    );
  }

  Widget _messageBubble(Map<String, dynamic> message, int? currentUserId) {
    final isSystem = message['type'] == 'system';
    final senderId = _intValue(message['senderId'], -1);
    final isMine = senderId == currentUserId;
    if (isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: context.appPalette.creamBorder.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              message['body']?.toString() ?? '',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isMine ? context.appPalette.ink : context.appPalette.creamSoft,
          borderRadius: BorderRadius.circular(18),
          border: isMine
              ? null
              : Border.all(color: context.appPalette.creamBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                message['body']?.toString() ?? '',
                style: TextStyle(
                  color: isMine
                      ? context.appPalette.cream
                      : context.appPalette.ink,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_clockTime(message['createdAt'])}'
              '${isMine && message['readAt'] != null ? ' · Read' : ''}',
              style: TextStyle(
                color: isMine
                    ? context.appPalette.cream.withValues(alpha: 0.7)
                    : context.appPalette.muted,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatComposer(bool readOnly) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _message,
                minLines: 1,
                maxLines: 4,
                maxLength: 2000,
                enabled: !readOnly && !_sending,
                decoration: InputDecoration(
                  hintText: readOnly ? 'Chat is locked' : 'Write a message',
                  counterText: '',
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: readOnly || _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
              tooltip: 'Send',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sessionAction(
    String action,
    Map<String, dynamic> session,
  ) async {
    if (action == 'propose' || action == 'reschedule') {
      final result = await showModalBottomSheet<_SessionDraft>(
        context: context,
        isScrollControlled: true,
        builder: (context) =>
            _SessionEditor(existing: action == 'reschedule' ? session : null),
      );
      if (result == null) return;
      try {
        if (action == 'propose') {
          await ref
              .read(apiClientProvider)
              .post(
                '/api/sessions',
                data: {
                  'conversationId':
                      _conversation?['id'] ?? widget.conversationId,
                  ...result.toJson(),
                },
              );
        } else {
          await ref
              .read(apiClientProvider)
              .patch(
                '/api/sessions/${session['id']}',
                data: {'action': 'reschedule', ...result.toJson()},
              );
        }
        await _poll();
      } on ApiFailure catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
      return;
    }

    final sessionId = session['id'];
    if (sessionId == null) return;
    try {
      await ref
          .read(apiClientProvider)
          .patch('/api/sessions/$sessionId', data: {'action': action});
      await _poll();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _showReportDialog() async {
    final other = _otherParticipant();
    final userId = other['id'];
    final conversationId = _conversation?['id'] ?? widget.conversationId;
    if (userId == null) return;
    final reported = await showDialog<bool>(
      context: context,
      builder: (context) => SafetyReportDialog(
        reportedUserId: userId,
        conversationId: conversationId,
      ),
    );
    if (reported == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Report submitted.')));
      await _load();
    }
  }

  Future<void> _confirmBlock() async {
    final other = _otherParticipant();
    final id = other['id'];
    if (id == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Block this person?'),
        content: const Text(
          'The shared conversation will be locked and pending requests cancelled.',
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
          .post(
            '/api/conversations/${Uri.encodeComponent(widget.conversationId)}/block',
          );
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Map<String, dynamic> _otherParticipant() {
    final userId = ref.read(authControllerProvider).user?.id;
    final participants = _mapList(_conversation?['participants']);
    return participants.firstWhere(
      (participant) => _intValue(participant['id'], -1) != userId,
      orElse: () => _map(_conversation?['otherUser']),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.currentUserId,
    required this.readOnly,
    required this.onAction,
  });

  final Map<String, dynamic> session;
  final int? currentUserId;
  final bool readOnly;
  final Future<void> Function(String action, Map<String, dynamic> session)
  onAction;

  @override
  Widget build(BuildContext context) {
    final status = session['status']?.toString() ?? '';
    final proposer = _intValue(session['proposedBy'], -1);
    final isProposer = proposer == currentUserId;
    final starts = DateTime.tryParse(session['startsAt']?.toString() ?? '');
    final isProposal = status == 'proposed' || status == 'rescheduled';
    final isOpen = isProposal || status == 'accepted';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.event_available, color: AppColors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Session ${status.isEmpty ? 'proposal' : status}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text('${session['durationMins'] ?? 60} min'),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              starts == null ? 'Time not set' : _fullDateTime(starts),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (session['note'] != null &&
                session['note'].toString().isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(session['note'].toString()),
            ],
            if (isOpen) ...[
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (isProposal && !isProposer) ...[
                    if (!readOnly)
                      _ActionButton(
                        label: 'Accept',
                        action: () => onAction('accept', session),
                      ),
                    _ActionButton(
                      label: 'Decline',
                      outlined: true,
                      action: () => onAction('decline', session),
                    ),
                  ],
                  if (isProposal && isProposer)
                    _ActionButton(
                      label: 'Cancel',
                      outlined: true,
                      action: () => onAction('cancel', session),
                    ),
                  if (status == 'accepted') ...[
                    if (!readOnly) ...[
                      _ActionButton(
                        label: 'Complete',
                        action: () => onAction('complete', session),
                      ),
                      _ActionButton(
                        label: 'Reschedule',
                        outlined: true,
                        action: () => onAction('reschedule', session),
                      ),
                    ],
                    _ActionButton(
                      label: 'Cancel',
                      outlined: true,
                      action: () => onAction('cancel', session),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.action,
    this.outlined = false,
  });

  final String label;
  final Future<void> Function() action;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return outlined
        ? OutlinedButton(onPressed: action, child: Text(label))
        : FilledButton(onPressed: action, child: Text(label));
  }
}

class _SessionEditor extends StatefulWidget {
  const _SessionEditor({this.existing});

  final Map<String, dynamic>? existing;

  @override
  State<_SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<_SessionEditor> {
  late DateTime _date;
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);
  int _duration = 60;
  String _format = 'online';
  final _location = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final parsed = DateTime.tryParse(existing?['startsAt']?.toString() ?? '');
    _date = parsed?.toLocal() ?? DateTime.now().add(const Duration(days: 1));
    if (parsed != null) {
      _time = TimeOfDay.fromDateTime(parsed.toLocal());
    }
    _duration = _intValue(existing?['durationMins'], 60);
    _format = existing?['format']?.toString() ?? 'online';
    _location.text = existing?['location']?.toString() ?? '';
    _note.text = existing?['note']?.toString() ?? '';
  }

  @override
  void dispose() {
    _location.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final date = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    );
    if (!date.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a time in the future.')),
      );
      return;
    }
    Navigator.of(context).pop(
      _SessionDraft(
        startsAt: date.toUtc(),
        durationMins: _duration,
        format: _format,
        location: _location.text.trim(),
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
              widget.existing == null ? 'Propose a session' : 'Reschedule',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                '${_date.year}-${_date.month.toString().padLeft(2, '0')}-'
                '${_date.day.toString().padLeft(2, '0')}',
              ),
            ),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule),
              label: Text(_time.format(context)),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _duration,
              decoration: const InputDecoration(labelText: 'Duration'),
              items: const [
                DropdownMenuItem(value: 30, child: Text('30 minutes')),
                DropdownMenuItem(value: 60, child: Text('60 minutes')),
                DropdownMenuItem(value: 90, child: Text('90 minutes')),
                DropdownMenuItem(value: 120, child: Text('120 minutes')),
              ],
              onChanged: (value) => setState(() => _duration = value ?? 60),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _format,
              decoration: const InputDecoration(labelText: 'Format'),
              items: const [
                DropdownMenuItem(value: 'online', child: Text('Online')),
                DropdownMenuItem(value: 'in_person', child: Text('In person')),
              ],
              onChanged: (value) => setState(() => _format = value ?? 'online'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _location,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Location or meeting link (optional)',
              ),
            ),
            TextField(
              controller: _note,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _save, child: const Text('Save session')),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(now)
          ? now.add(const Duration(days: 1))
          : _date,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date != null) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: _time);
    if (time != null) setState(() => _time = time);
  }
}

class _SessionDraft {
  const _SessionDraft({
    required this.startsAt,
    required this.durationMins,
    required this.format,
    required this.location,
    required this.note,
  });

  final DateTime startsAt;
  final int durationMins;
  final String format;
  final String location;
  final String note;

  Map<String, Object?> toJson() => {
    'startsAt': startsAt.toIso8601String(),
    'durationMins': durationMins,
    'format': format,
    if (location.isNotEmpty) 'location': location,
    if (note.isNotEmpty) 'note': note,
  };
}

String _clockTime(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return '';
  final local = date.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

String _fullDateTime(DateTime date) {
  final local = date.toLocal();
  return '${local.month}/${local.day}/${local.year} · '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

int _intValue(Object? value, int fallback) =>
    value is int ? value : int.tryParse('$value') ?? fallback;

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

class _Avatar extends ConsumerWidget {
  const _Avatar({required this.photoUrl, required this.name});

  final String? photoUrl;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = photoUrl;
    final uri = photo == null || photo.isEmpty
        ? null
        : ref.read(apiClientProvider).resolveMediaUrl(photo);
    return CircleAvatar(
      backgroundColor: context.appPalette.creamBorder,
      backgroundImage: uri == null ? null : NetworkImage(uri),
      child: uri == null ? Text(name.substring(0, 1).toUpperCase()) : null,
    );
  }
}
