import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';

class SafetyReportDialog extends ConsumerStatefulWidget {
  const SafetyReportDialog({
    required this.reportedUserId,
    this.conversationId,
    super.key,
  });

  final Object reportedUserId;
  final Object? conversationId;

  @override
  ConsumerState<SafetyReportDialog> createState() => _SafetyReportDialogState();
}

class _SafetyReportDialogState extends ConsumerState<SafetyReportDialog> {
  static const _reasons = [
    'harassment',
    'spam',
    'impersonation',
    'inappropriate',
    'no_show',
    'other',
  ];

  final _details = TextEditingController();
  String _reason = 'harassment';
  bool _block = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/reports',
            data: {
              'reportedUserId': widget.reportedUserId,
              'reason': _reason,
              'details': _details.text.trim(),
              if (widget.conversationId != null)
                'conversationId': widget.conversationId,
              if (_block) 'block': true,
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
    return AlertDialog(
      title: const Text('Report this person'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null)
              Text(_error!, style: TextStyle(color: context.appPalette.error)),
            DropdownButtonFormField<String>(
              initialValue: _reason,
              decoration: const InputDecoration(labelText: 'Reason'),
              items: [
                for (final reason in _reasons)
                  DropdownMenuItem(
                    value: reason,
                    child: Text(reason.replaceAll('_', ' ')),
                  ),
              ],
              onChanged: (value) => setState(() => _reason = value ?? _reason),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _details,
              maxLength: 1000,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _block,
              onChanged: (value) => setState(() => _block = value ?? false),
              title: const Text('Also block this person'),
              subtitle: const Text(
                'The report and block will be submitted together.',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Submit'),
        ),
      ],
    );
  }
}

class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  List<Map<String, dynamic>> _blocks = const [];
  bool _loading = true;
  String? _error;
  String? _updatingUserId;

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
      final response = await ref.read(apiClientProvider).get('/api/blocks');
      if (mounted) {
        setState(() {
          _blocks = _mapList(response['blocks']);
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

  Future<void> _unblock(Map<String, dynamic> block) async {
    final id = block['userId'];
    if (id == null) return;
    setState(() {
      _updatingUserId = id.toString();
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .delete('/api/blocks/${Uri.encodeComponent(id.toString())}');
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _updatingUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Blocked accounts',
      subtitle:
          'Unblocking restores only the access allowed by the other person.',
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? AppError(_error!, onRetry: _load)
          : _blocks.isEmpty
          ? const AppEmpty(
              title: 'No blocked accounts',
              message: 'People you block will be listed here.',
              icon: Icons.block_outlined,
            )
          : ListView(
              children: [
                for (final block in _blocks)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: context.appPalette.creamBorder,
                        backgroundImage:
                            block['photoUrl'] == null ||
                                block['photoUrl'].toString().isEmpty
                            ? null
                            : NetworkImage(
                                ref
                                    .read(apiClientProvider)
                                    .resolveMediaUrl(
                                      block['photoUrl'].toString(),
                                    ),
                              ),
                        child:
                            block['photoUrl'] == null ||
                                block['photoUrl'].toString().isEmpty
                            ? Text(
                                (block['name']?.toString() ?? '?')
                                    .substring(0, 1)
                                    .toUpperCase(),
                              )
                            : null,
                      ),
                      title: Text(block['name']?.toString() ?? 'Member'),
                      subtitle: Text(block['role']?.toString() ?? ''),
                      trailing: TextButton(
                        onPressed:
                            _updatingUserId == block['userId']?.toString()
                            ? null
                            : () => _unblock(block),
                        child: const Text('Unblock'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map)
        {for (final entry in item.entries) entry.key.toString(): entry.value},
  ];
}
