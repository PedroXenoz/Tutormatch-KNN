import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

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
  final _imagePicker = ImagePicker();
  final List<_ReportPhoto> _photos = [];
  String _reason = 'harassment';
  bool _block = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _addPhotos() async {
    try {
      final selected = await _imagePicker.pickMultiImage();
      if (!mounted || selected.isEmpty) return;
      if (selected.length + _photos.length > 2) {
        setState(() => _error = 'Choose no more than 2 photos.');
        return;
      }

      final added = <_ReportPhoto>[];
      for (final file in selected) {
        if (await file.length() > 5 * 1024 * 1024) {
          setState(() => _error = 'Each photo must be 5 MB or smaller.');
          return;
        }
        added.add(_ReportPhoto(await file.readAsBytes(), file.name));
      }
      if (!mounted) return;
      setState(() {
        _photos.addAll(added);
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not open photos: $error');
    }
  }

  void _removePhoto(_ReportPhoto photo) {
    setState(() => _photos.remove(photo));
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fields = <String, Object>{
        'reportedUserId': widget.reportedUserId,
        'reason': _reason,
        'details': _details.text.trim(),
        if (widget.conversationId != null)
          'conversationId': widget.conversationId!,
        if (_block) 'block': true,
      };
      final api = ref.read(apiClientProvider);
      if (_photos.isEmpty) {
        await api.post('/api/reports', data: fields);
      } else {
        final form = FormData();
        for (final entry in fields.entries) {
          form.fields.add(MapEntry(entry.key, entry.value.toString()));
        }
        for (final photo in _photos) {
          form.files.add(
            MapEntry(
              'photos',
              MultipartFile.fromBytes(photo.bytes, filename: photo.fileName),
            ),
          );
        }
        await api.post('/api/reports', data: form);
      }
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
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy || _photos.length == 2 ? null : _addPhotos,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text('Add photos (${_photos.length}/2, max 5 MB each)'),
              ),
            ),
            if (_photos.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final photo in _photos)
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            photo.bytes,
                            width: 76,
                            height: 76,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            tooltip: 'Remove photo',
                            visualDensity: VisualDensity.compact,
                            onPressed: _busy ? null : () => _removePhoto(photo),
                            icon: const Icon(Icons.cancel),
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                ],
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

class _ReportPhoto {
  const _ReportPhoto(this.bytes, this.fileName);

  final Uint8List bytes;
  final String fileName;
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
