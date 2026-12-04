import 'package:flutter/material.dart';
import '../design/admin_tokens.dart';

enum Tone { neutral, success, warning, danger }

class AdminCard extends StatelessWidget {
  const AdminCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) =>
      Card(child: Padding(padding: padding ?? EdgeInsets.all(context.tokens.gap), child: child));
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, required this.icon, this.onTap});
  final String label;
  final int value;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 200,
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tokens.cardRadius),
        onTap: onTap,
        child: AdminCard(
          child: Row(children: [
            Icon(icon, color: t.colorScheme.primary),
            SizedBox(width: context.tokens.gap),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$value', style: t.textTheme.headlineSmall),
                Text(label, style: t.textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = Tone.neutral});
  final String label;
  final Tone tone;
  @override
  Widget build(BuildContext context) {
    final tk = context.tokens;
    final c = switch (tone) {
      Tone.success => tk.success,
      Tone.warning => tk.warning,
      Tone.danger => tk.danger,
      Tone.neutral => Theme.of(context).colorScheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

Tone toneFor(String status) => switch (status) {
      'approved' || 'resolved' || 'active' => Tone.success,
      'pending' || 'open' => Tone.warning,
      'rejected' || 'suspended' || 'dismissed' => Tone.danger,
      _ => Tone.neutral,
    };

/// Asks for a written reason (required by the audit trail). Returns null if cancelled.
Future<String?> askReason(BuildContext context,
    {required String title, String confirmLabel = 'Confirm', bool required = true}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(labelText: required ? 'Reason (required)' : 'Note (optional)'),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: required && ctrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ),
  );
}

Future<String?> askDeleteReason(
  BuildContext context, {
  required String name,
  required String email,
}) async {
  final reasonController = TextEditingController();
  final confirmationController = TextEditingController();
  final reason = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Permanently delete account?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Delete $name ($email) and its linked profile, requests, '
                'conversations, messages, reports, and account data? '
                'This cannot be undone.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason (required)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: confirmationController,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed:
                reasonController.text.trim().isEmpty ||
                    confirmationController.text.trim() != 'DELETE'
                ? null
                : () => Navigator.pop(ctx, reasonController.text.trim()),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    ),
  );
  reasonController.dispose();
  confirmationController.dispose();
  return reason;
}

/// Runs an admin action, shows success/error, then refreshes. Never throws.
Future<void> runAction(BuildContext context, Future<void> Function() action,
    {required String ok, required VoidCallback reload}) async {
  final m = ScaffoldMessenger.of(context);
  try {
    await action();
    m.showSnackBar(SnackBar(content: Text(ok)));
    reload();
  } catch (e) {
    m.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Loading / Error(+retry) / Empty / Data states in one reusable widget.
class LoaderView<T> extends StatefulWidget {
  const LoaderView({
    super.key,
    required this.loader,
    required this.builder,
    this.isEmpty,
    this.emptyText = 'Nothing here.',
  });
  final Future<T> Function() loader;
  final Widget Function(BuildContext, T data, VoidCallback reload) builder;
  final bool Function(T data)? isEmpty;
  final String emptyText;

  @override
  State<LoaderView<T>> createState() => _LoaderViewState<T>();
}

class _LoaderViewState<T> extends State<LoaderView<T>> {
  late Future<T> _f = widget.loader();
  void _reload() => setState(() => _f = widget.loader());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${snap.error}', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _reload, child: const Text('Retry')),
              ]),
            );
          }
          final data = snap.data as T;
          if (widget.isEmpty?.call(data) ?? false) {
            return Center(child: Text(widget.emptyText));
          }
          return widget.builder(context, data, _reload);
        },
      );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: context.tokens.gap),
        child: Text(text, style: Theme.of(context).textTheme.titleLarge),
      );
}
