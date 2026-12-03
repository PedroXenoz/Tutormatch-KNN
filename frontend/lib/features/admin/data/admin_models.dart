// Plain models. JSON keys are snake_case and match backend/admin_routes.py.

DateTime? _dt(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
String _s(dynamic v, [String d = '']) => v == null ? d : v.toString();
int _i(dynamic v) => v is int ? v : int.tryParse(_s(v)) ?? 0;

String fmtDate(DateTime? d) {
  if (d == null) return '-';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

class Overview {
  const Overview({
    required this.pendingVerifications,
    required this.openReports,
    required this.byRole,
    required this.byStatus,
  });
  final int pendingVerifications, openReports;
  final Map<String, int> byRole, byStatus;

  int get totalUsers => byRole.values.fold(0, (a, b) => a + b);
  int get suspended => byStatus['suspended'] ?? 0;

  factory Overview.fromJson(Map<String, dynamic> j) => Overview(
    pendingVerifications: _i(j['pending_verifications']),
    openReports: _i(j['open_reports']),
    byRole: {
      for (final e in (j['users_by_role'] as Map? ?? {}).entries)
        '${e.key}': _i(e.value),
    },
    byStatus: {
      for (final e in (j['users_by_status'] as Map? ?? {}).entries)
        '${e.key}': _i(e.value),
    },
  );
}

class VerificationRequest {
  const VerificationRequest({
    required this.id,
    required this.tutorName,
    required this.tutorEmail,
    required this.status,
    required this.evidenceNote,
    required this.submittedAt,
    this.hasEvidence = false,
    this.evidenceExtension = 'pdf',
    this.reviewedAt,
    this.decisionReason,
  });
  final String id, tutorName, tutorEmail, status, evidenceNote;
  final DateTime? submittedAt, reviewedAt;
  final String? decisionReason;
  final bool hasEvidence;
  final String evidenceExtension;

  factory VerificationRequest.fromJson(Map<String, dynamic> j) =>
      VerificationRequest(
        id: _s(j['id']),
        tutorName: _s(j['tutor_name'], 'Unnamed tutor'),
        tutorEmail: _s(j['tutor_email']),
        status: _s(j['status'], 'pending'),
        evidenceNote: _s(j['evidence_note']),
        hasEvidence: j['has_evidence'] == true,
        evidenceExtension: _s(j['evidence_extension'], 'pdf'),
        submittedAt: _dt(j['submitted_at']),
        reviewedAt: _dt(j['reviewed_at']),
        decisionReason: j['decision_reason']?.toString(),
      );
}

class ReportItem {
  const ReportItem({
    required this.id,
    required this.reporterName,
    required this.reportedName,
    required this.reason,
    required this.details,
    required this.status,
    required this.createdAt,
    this.evidence = const [],
  });
  final String id, reporterName, reportedName, reason, details, status;
  final DateTime? createdAt;
  final List<ReportEvidence> evidence;

  factory ReportItem.fromJson(Map<String, dynamic> j) => ReportItem(
    id: _s(j['id']),
    reporterName: _s(j['reporter_name'], 'Unknown'),
    reportedName: _s(j['reported_name'], 'Unknown'),
    reason: _s(j['reason']),
    details: _s(j['details']),
    status: _s(j['status'], 'open'),
    createdAt: _dt(j['created_at']),
    evidence: [
      for (final item
          in (j['evidence'] is List ? j['evidence'] as List : const []))
        if (item is Map)
          ReportEvidence.fromJson({
            for (final entry in item.entries) entry.key.toString(): entry.value,
          }),
    ],
  );
}

class ReportEvidence {
  const ReportEvidence({
    required this.id,
    required this.contentType,
    required this.fileSizeBytes,
  });

  final String id, contentType;
  final int fileSizeBytes;

  factory ReportEvidence.fromJson(Map<String, dynamic> j) => ReportEvidence(
    id: _s(j['id']),
    contentType: _s(j['content_type']),
    fileSizeBytes: _i(j['file_size_bytes']),
  );
}

class AdminUser {
  const AdminUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.status,
    required this.verified,
    required this.createdAt,
  });
  final String id, name, email, role, status;
  final bool verified;
  final DateTime? createdAt;
  bool get isSuspended => status == 'suspended';

  factory AdminUser.fromJson(Map<String, dynamic> j) => AdminUser(
    id: _s(j['id']),
    name: _s(j['name'], _s(j['email'])),
    email: _s(j['email']),
    role: _s(j['role']),
    status: _s(j['status'], 'active'),
    verified: j['verified'] == true,
    createdAt: _dt(j['created_at']),
  );
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.adminName,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.reason,
    required this.createdAt,
  });
  final String id, adminName, action, targetType, targetId, reason;
  final DateTime? createdAt;

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
    id: _s(j['id']),
    adminName: _s(j['admin_name'], 'Admin'),
    action: _s(j['action']),
    targetType: _s(j['target_type']),
    targetId: _s(j['target_id']),
    reason: _s(j['reason']),
    createdAt: _dt(j['created_at']),
  );
}
