import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

class TutorVerificationCard extends ConsumerStatefulWidget {
  const TutorVerificationCard({super.key});

  @override
  ConsumerState<TutorVerificationCard> createState() =>
      _TutorVerificationCardState();
}

class _TutorVerificationCardState extends ConsumerState<TutorVerificationCard> {
  static const _maxFileBytes = 5 * 1024 * 1024;
  final _note = TextEditingController();

  Map<String, dynamic>? _request;
  Uint8List? _fileBytes;
  String? _fileName;
  String? _error;
  bool _verified = false;
  bool _loading = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/me/verification');
      final rawRequest = response['request'];
      if (!mounted) return;
      setState(() {
        _verified = response['verified'] == true;
        _request = rawRequest is Map
            ? {
                for (final entry in rawRequest.entries)
                  entry.key.toString(): entry.value,
              }
            : null;
        _error = null;
        _loading = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _chooseEvidence() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (!mounted || files.isEmpty) return;
      final file = files.single;
      final size = await file.length();
      if (size == null) {
        setState(() => _error = 'The selected file size could not be read.');
        return;
      }
      if (size > _maxFileBytes) {
        setState(() => _error = 'Choose a file no larger than 5 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _fileBytes = bytes;
        _fileName = file.name;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not open the file picker: $error');
      }
    }
  }

  Future<void> _submit() async {
    final bytes = _fileBytes;
    final fileName = _fileName;
    final note = _note.text.trim();
    if (bytes == null || fileName == null) {
      setState(() => _error = 'Choose your evidence file first.');
      return;
    }
    if (note.isEmpty) {
      setState(() => _error = 'Describe the evidence you are submitting.');
      return;
    }

    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .uploadVerificationEvidence(
            bytes: bytes,
            fileName: fileName,
            note: note,
          );
      _note.clear();
      _fileBytes = null;
      _fileName = null;
      await _loadStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Evidence submitted for review.')),
        );
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final status = _request?['status']?.toString();
    final canSubmit = !_verified && status != 'pending' && status != 'approved';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tutor verification',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_verified) ...[
              const Chip(
                avatar: Icon(Icons.verified, size: 18),
                label: Text('Verified'),
              ),
              const Text('Your tutor profile has been verified.'),
            ] else if (status == 'pending') ...[
              const Chip(
                avatar: Icon(Icons.hourglass_top, size: 18),
                label: Text('Pending verification'),
              ),
              const Text('Your evidence is waiting for admin review.'),
            ] else if (status == 'rejected') ...[
              const Text(
                'Your previous evidence was not approved. You can submit updated evidence.',
              ),
              if ((_request?['decision_reason']?.toString() ?? '').isNotEmpty)
                Text('Review note: ${_request!['decision_reason']}'),
            ] else
              const Text(
                'Submit a document or image that supports your tutor credentials.',
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (canSubmit) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _uploading ? null : _chooseEvidence,
                icon: const Icon(Icons.attach_file),
                label: Text(_fileName ?? 'Choose PDF, JPG, or PNG (max 5 MB)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLength: 1000,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Evidence description',
                  hintText: 'For example, teaching certificate or transcript',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _uploading ? null : _submit,
                child: _uploading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Submit for review'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
