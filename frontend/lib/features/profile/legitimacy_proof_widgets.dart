import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';

const int maxLegitimacyPhotoBytes = 5 * 1024 * 1024;
const int maxLegitimacyPhotoCount = 6;
const List<String> allowedLegitimacyExtensions = ['jpg', 'jpeg', 'png', 'webp'];

List<Map<String, dynamic>> parseLegitimacyProofs(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map)
        {for (final entry in item.entries) entry.key.toString(): entry.value},
  ];
}

Future<void> showLegitimacyProofViewer(
  BuildContext context, {
  required String resolvedUrl,
  String caption = '',
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBar(
              automaticallyImplyLeading: false,
              title: Text(
                caption.isNotEmpty ? caption : 'Proof of legitimacy',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Flexible(
              child: Container(
                color: Colors.black87,
                alignment: Alignment.center,
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.network(
                    resolvedUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white70,
                            size: 48,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Image could not be loaded.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class LegitimacyProofGallery extends ConsumerWidget {
  const LegitimacyProofGallery({
    required this.proofs,
    this.emptyText = 'No proof pictures added yet.',
    super.key,
  });

  final List<Map<String, dynamic>> proofs;
  final String emptyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (proofs.isEmpty) {
      return Text(
        emptyText,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.appPalette.muted),
      );
    }

    final api = ref.read(apiClientProvider);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final proof in proofs)
          _ProofThumbnailTile(
            resolvedUrl: api.resolveMediaUrl(
              proof['imageUrl']?.toString() ?? '',
            ),
            caption: proof['caption']?.toString() ?? '',
          ),
      ],
    );
  }
}

class _ProofThumbnailTile extends StatelessWidget {
  const _ProofThumbnailTile({
    required this.resolvedUrl,
    required this.caption,
  });

  final String resolvedUrl;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: resolvedUrl.isEmpty
              ? null
              : () => showLegitimacyProofViewer(
                  context,
                  resolvedUrl: resolvedUrl,
                  caption: caption,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Image.network(
                  resolvedUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => ColoredBox(
                    color: context.appPalette.creamSoft,
                    child: const Center(
                      child: Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  caption.isNotEmpty ? caption : 'Tap to view proof',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LegitimacyProofEditorCard extends ConsumerStatefulWidget {
  const LegitimacyProofEditorCard({
    required this.proofs,
    required this.onChanged,
    super.key,
  });

  final List<Map<String, dynamic>> proofs;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  @override
  ConsumerState<LegitimacyProofEditorCard> createState() =>
      _LegitimacyProofEditorCardState();
}

class _LegitimacyProofEditorCardState
    extends ConsumerState<LegitimacyProofEditorCard> {
  final _caption = TextEditingController();
  bool _uploading = false;
  int? _deletingId;
  String? _error;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  bool _isAllowedPicture(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return false;
    final ext = fileName.substring(dot + 1).toLowerCase();
    return allowedLegitimacyExtensions.contains(ext);
  }

  Future<void> _pickAndUpload() async {
    if (widget.proofs.length >= maxLegitimacyPhotoCount) {
      setState(() {
        _error = 'You can upload up to $maxLegitimacyPhotoCount proof pictures.';
      });
      return;
    }

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowedLegitimacyExtensions,
      );
      if (!mounted || files.isEmpty) return;

      final file = files.single;
      if (!_isAllowedPicture(file.name)) {
        setState(() {
          _error = 'Only picture files (JPG, PNG, or WebP) are allowed.';
        });
        return;
      }

      final size = await file.length();
      if (size == null) {
        setState(() => _error = 'Could not read the selected image size.');
        return;
      }
      if (size > maxLegitimacyPhotoBytes) {
        setState(() => _error = 'Keep each proof picture at or under 5 MB.');
        return;
      }

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > maxLegitimacyPhotoBytes) {
        setState(() => _error = 'Keep each proof picture at or under 5 MB.');
        return;
      }

      setState(() {
        _uploading = true;
        _error = null;
      });
      final response = await ref
          .read(apiClientProvider)
          .uploadLegitimacyProof(
            bytes: bytes,
            fileName: file.name,
            caption: _caption.text,
          );
      final rawProof = response['proof'];
      if (rawProof is Map && mounted) {
        final proof = {
          for (final entry in rawProof.entries)
            entry.key.toString(): entry.value,
        };
        _caption.clear();
        widget.onChanged([...widget.proofs, proof]);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Proof picture added.')));
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not upload proof picture: $error');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _deleteProof(int proofId) async {
    setState(() {
      _deletingId = proofId;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).deleteLegitimacyProof(proofId);
      if (!mounted) return;
      widget.onChanged([
        for (final item in widget.proofs)
          if (item['id'] != proofId) item,
      ]);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Proof picture removed.')));
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiClientProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fact_check_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Proof of legitimacy',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${widget.proofs.length}/$maxLegitimacyPhotoCount',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Add pictures of your certificates, achievements, or credentials '
              '(JPG, PNG, or WebP only, max 5 MB each). Students can view '
              'these when searching for tutors.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.appPalette.muted,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (widget.proofs.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final proof in widget.proofs)
                    _EditableProofTile(
                      resolvedUrl: api.resolveMediaUrl(
                        proof['imageUrl']?.toString() ?? '',
                      ),
                      caption: proof['caption']?.toString() ?? '',
                      deleting: _deletingId == proof['id'],
                      onDelete: proof['id'] is int
                          ? () => _deleteProof(proof['id'] as int)
                          : null,
                    ),
                ],
              ),
            ],
            if (widget.proofs.length < maxLegitimacyPhotoCount) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _caption,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Achievement or credential title (optional)',
                  hintText: 'For example, LET License or Dean\'s Lister award',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _uploading ? null : _pickAndUpload,
                icon: _uploading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  _uploading
                      ? 'Uploading proof...'
                      : 'Add proof picture (max 5 MB)',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditableProofTile extends StatelessWidget {
  const _EditableProofTile({
    required this.resolvedUrl,
    required this.caption,
    required this.deleting,
    required this.onDelete,
  });

  final String resolvedUrl;
  final String caption;
  final bool deleting;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 152,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                InkWell(
                  onTap: resolvedUrl.isEmpty
                      ? null
                      : () => showLegitimacyProofViewer(
                          context,
                          resolvedUrl: resolvedUrl,
                          caption: caption,
                        ),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Image.network(
                      resolvedUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => ColoredBox(
                        color: context.appPalette.creamSoft,
                        child: const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filledTonal(
                    tooltip: 'Remove proof',
                    constraints: const BoxConstraints.tightFor(
                      width: 30,
                      height: 30,
                    ),
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    onPressed: deleting ? null : onDelete,
                    icon: deleting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline),
                  ),
                ),
              ],
            ),
            if (caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
