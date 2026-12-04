import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../data/admin_models.dart';
import '../data/admin_repository.dart';
import '../design/admin_tokens.dart';
import '../widgets/admin_widgets.dart';

AdminRepository get _repo => AdminModule.repo;

/// ---------- Overview ----------
class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, this.onOpen});
  final void Function(String section)?
  onOpen; // 'verification' | 'reports' | 'accounts'
  @override
  Widget build(BuildContext context) => _Page(
    title: 'Overview',
    child: LoaderView<Overview>(
      loader: _repo.overview,
      builder: (context, o, _) => ListView(
        children: [
          Wrap(
            spacing: context.tokens.gap,
            runSpacing: context.tokens.gap,
            children: [
              StatTile(
                label: 'Pending tutor reviews',
                value: o.pendingVerifications,
                icon: Icons.verified_user_outlined,
                onTap: () => onOpen?.call('verification'),
              ),
              StatTile(
                label: 'Open reports',
                value: o.openReports,
                icon: Icons.flag_outlined,
                onTap: () => onOpen?.call('reports'),
              ),
              StatTile(
                label: 'Total accounts',
                value: o.totalUsers,
                icon: Icons.people_outline,
                onTap: () => onOpen?.call('accounts'),
              ),
              StatTile(
                label: 'Suspended',
                value: o.suspended,
                icon: Icons.block,
                onTap: () => onOpen?.call('accounts'),
              ),
            ],
          ),
          SizedBox(height: context.tokens.gap),
          AdminCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Accounts by role',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                for (final e in o.byRole.entries) Text('${e.key}: ${e.value}'),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// ---------- Tutor verification queue ----------
class VerificationPage extends StatelessWidget {
  const VerificationPage({super.key});
  @override
  Widget build(BuildContext context) => _Page(
    title: 'Tutor verification',
    child: LoaderView<List<VerificationRequest>>(
      loader: () => _repo.verifications(status: 'pending'),
      isEmpty: (d) => d.isEmpty,
      emptyText: 'No tutors waiting for review.',
      builder: (context, items, reload) => ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => SizedBox(height: context.tokens.gap),
        itemBuilder: (context, i) {
          final v = items[i];
          return AdminCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        v.tutorName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    StatusChip(v.status, tone: toneFor(v.status)),
                  ],
                ),
                Text('${v.tutorEmail} · submitted ${fmtDate(v.submittedAt)}'),
                const SizedBox(height: 8),
                Text('Evidence: ${v.evidenceNote}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    if (v.hasEvidence)
                      OutlinedButton.icon(
                        onPressed: () async {
                          await runAction(
                            context,
                            () async {
                              final bytes = await _repo.downloadEvidence(v.id);
                              await FilePicker.saveFile(
                                dialogTitle: 'Save tutor evidence',
                                fileName:
                                    'tutor-evidence-${v.id}.${v.evidenceExtension}',
                                bytes: bytes,
                              );
                            },
                            ok: 'Evidence download started.',
                            reload: reload,
                          );
                        },
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Download evidence'),
                      ),
                    if (v.hasEvidence && v.evidenceExtension != 'pdf')
                      OutlinedButton.icon(
                        onPressed: () => _previewTutorEvidence(context, v),
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('View image'),
                      ),
                    FilledButton(
                      onPressed: () async {
                        final r = await askReason(
                          context,
                          title: 'Approve ${v.tutorName}?',
                          confirmLabel: 'Approve',
                        );
                        if (r == null || !context.mounted) return;
                        await runAction(
                          context,
                          () => _repo.decideVerification(
                            v.id,
                            approve: true,
                            reason: r,
                          ),
                          ok: 'Tutor approved',
                          reload: reload,
                        );
                      },
                      child: const Text('Approve'),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        final r = await askReason(
                          context,
                          title: 'Decline ${v.tutorName}?',
                          confirmLabel: 'Decline',
                        );
                        if (r == null || !context.mounted) return;
                        await runAction(
                          context,
                          () => _repo.decideVerification(
                            v.id,
                            approve: false,
                            reason: r,
                          ),
                          ok: 'Request declined',
                          reload: reload,
                        );
                      },
                      child: const Text('Decline'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

Future<void> _previewTutorEvidence(
  BuildContext context,
  VerificationRequest verification,
) async {
  try {
    final bytes = await _repo.downloadEvidence(verification.id);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tutor evidence'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 480),
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Center(child: Text('This image could not be displayed.')),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$error')));
    }
  }
}

/// ---------- Reports queue ----------
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _status = 'open';

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Reports',
    child: Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'open', label: Text('Open')),
              ButtonSegment(value: 'resolved', label: Text('Resolved')),
              ButtonSegment(value: 'dismissed', label: Text('Dismissed')),
            ],
            selected: {_status},
            onSelectionChanged: (s) => setState(() => _status = s.first),
          ),
        ),
        SizedBox(height: context.tokens.gap),
        Expanded(
          child: LoaderView<List<ReportItem>>(
            key: ValueKey(_status),
            loader: () => _repo.reports(status: _status),
            isEmpty: (d) => d.isEmpty,
            emptyText: 'No $_status reports.',
            builder: (context, items, reload) => ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => SizedBox(height: context.tokens.gap),
              itemBuilder: (context, i) => _ReportCard(items[i], reload),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard(this.r, this.reload);
  final ReportItem r;
  final VoidCallback reload;

  Future<void> _act(
    BuildContext context,
    String status, {
    bool suspend = false,
  }) async {
    final note = await askReason(
      context,
      title: suspend
          ? 'Resolve and suspend ${r.reportedName}?'
          : (status == 'resolved' ? 'Resolve report' : 'Dismiss report'),
      confirmLabel: suspend ? 'Resolve + suspend' : 'Confirm',
    );
    if (note == null || !context.mounted) return;
    await runAction(
      context,
      () => _repo.resolveReport(
        r.id,
        status: status,
        note: note,
        suspendTarget: suspend,
      ),
      ok: 'Report $status',
      reload: reload,
    );
  }

  Future<void> _viewEvidence(
    BuildContext context,
    ReportEvidence evidence,
  ) async {
    try {
      final bytes = await _repo.downloadReportEvidence(r.id, evidence.id);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Report photo'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 480),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Center(
                child: Text('This image could not be displayed.'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AdminCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${r.reporterName} → ${r.reportedName}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            StatusChip(r.status, tone: toneFor(r.status)),
          ],
        ),
        Text(
          fmtDate(r.createdAt),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(r.reason, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (r.details.isNotEmpty) Text(r.details),
        if (r.evidence.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < r.evidence.length; index++)
                OutlinedButton.icon(
                  onPressed: () => _viewEvidence(context, r.evidence[index]),
                  icon: const Icon(Icons.image_outlined),
                  label: Text('View photo ${index + 1}'),
                ),
            ],
          ),
        ],
        if (r.status == 'open') ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => _act(context, 'resolved'),
                child: const Text('Resolve'),
              ),
              OutlinedButton(
                onPressed: () => _act(context, 'dismissed'),
                child: const Text('Dismiss'),
              ),
              OutlinedButton(
                onPressed: () => _act(context, 'resolved', suspend: true),
                child: const Text('Resolve + suspend'),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// ---------- Accounts ----------
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  final _q = TextEditingController();
  String _query = '', _role = '', _status = '';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _dropdown(
    String value,
    List<String> opts,
    String hint,
    ValueChanged<String> on,
  ) => SizedBox(
    width: 150,
    child: DropdownButtonFormField<String>(
      initialValue: value,
      decoration: InputDecoration(labelText: hint),
      items: [
        DropdownMenuItem(value: '', child: Text('All')),
        for (final o in opts) DropdownMenuItem(value: o, child: Text(o)),
      ],
      onChanged: (v) => on(v ?? ''),
    ),
  );

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Accounts',
    child: Column(
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _q,
                decoration: const InputDecoration(
                  labelText: 'Search name or email',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (v) => setState(() => _query = v.trim()),
              ),
            ),
            _dropdown(
              _role,
              const ['student', 'tutor', 'admin'],
              'Role',
              (v) => setState(() => _role = v),
            ),
            _dropdown(
              _status,
              const ['active', 'suspended'],
              'Status',
              (v) => setState(() => _status = v),
            ),
          ],
        ),
        SizedBox(height: context.tokens.gap),
        Expanded(
          child: LoaderView<List<AdminUser>>(
            key: ValueKey('$_query|$_role|$_status'),
            loader: () => _repo.users(q: _query, role: _role, status: _status),
            isEmpty: (d) => d.isEmpty,
            emptyText: 'No accounts match.',
            builder: (context, items, reload) => ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final u = items[i];
                return AdminCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${u.email} · ${u.role}${u.verified ? ' · verified' : ''}',
                            ),
                          ],
                        ),
                      ),
                      StatusChip(u.status, tone: toneFor(u.status)),
                      const SizedBox(width: 12),
                      if (u.role != 'admin')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () async {
                                final suspend = !u.isSuspended;
                                final r = await askReason(
                                  context,
                                  title: suspend
                                      ? 'Suspend ${u.name}?'
                                      : 'Restore ${u.name}?',
                                  confirmLabel: suspend ? 'Suspend' : 'Restore',
                                );
                                if (r == null || !context.mounted) return;
                                await runAction(
                                  context,
                                  () => _repo.setUserStatus(
                                    u.id,
                                    suspend: suspend,
                                    reason: r,
                                  ),
                                  ok: suspend
                                      ? 'Account suspended'
                                      : 'Account restored',
                                  reload: reload,
                                );
                              },
                              child: Text(
                                u.isSuspended ? 'Restore' : 'Suspend',
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete account permanently',
                              onPressed: () async {
                                final reason = await askDeleteReason(
                                  context,
                                  name: u.name,
                                  email: u.email,
                                );
                                if (reason == null || !context.mounted) return;
                                await runAction(
                                  context,
                                  () => _repo.deleteUser(u.id, reason: reason),
                                  ok: 'Account permanently deleted',
                                  reload: reload,
                                );
                              },
                              icon: Icon(
                                Icons.delete_outline,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

/// ---------- Audit trail ----------
class AuditPage extends StatelessWidget {
  const AuditPage({super.key});
  @override
  Widget build(BuildContext context) => _Page(
    title: 'Audit trail',
    child: LoaderView<List<AuditEntry>>(
      loader: _repo.audit,
      isEmpty: (d) => d.isEmpty,
      emptyText: 'No admin actions recorded yet.',
      builder: (context, items, _) => ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final a = items[i];
          return AdminCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${a.action} · ${a.targetType} ${a.targetId}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${a.adminName} · ${fmtDate(a.createdAt)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (a.reason.isNotEmpty) Text(a.reason),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.tokens.pagePadding),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageTitle(title),
        Expanded(child: child),
      ],
    ),
  );
}
