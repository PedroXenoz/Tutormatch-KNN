import 'dart:typed_data';

import 'package:app/core/network/api_client.dart';
import 'package:dio/dio.dart';

import 'admin_models.dart';

class AdminApiException implements Exception {
  AdminApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// The ONLY thing screens know about. Swap implementations freely.
abstract class AdminRepository {
  Future<Overview> overview();
  Future<List<VerificationRequest>> verifications({String status = 'pending'});
  Future<Uint8List> downloadEvidence(String id);
  Future<Uint8List> downloadReportEvidence(String reportId, String evidenceId);
  Future<void> decideVerification(
    String id, {
    required bool approve,
    required String reason,
  });
  Future<List<ReportItem>> reports({String status = 'open'});
  Future<void> resolveReport(
    String id, {
    required String status,
    required String note,
    bool suspendTarget = false,
  });
  Future<List<AdminUser>> users({String? q, String? role, String? status});
  Future<void> setUserStatus(
    String id, {
    required bool suspend,
    required String reason,
  });
  Future<void> deleteUser(String id, {required String reason});
  Future<List<AuditEntry>> audit();
}

/// Uses the app API client so bearer auth and token refresh stay consistent.
class HttpAdminRepository implements AdminRepository {
  HttpAdminRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String?>? query,
    Object? body,
  }) async {
    final queryParameters = <String, Object?>{
      for (final entry in (query ?? {}).entries)
        if (entry.value != null && entry.value!.isNotEmpty)
          entry.key: entry.value,
    };
    try {
      if (method == 'GET') {
        return await apiClient.get(
          '/api/admin$path',
          queryParameters: queryParameters,
        );
      }
      return await apiClient.post('/api/admin$path', data: body ?? {});
    } on ApiFailure catch (error) {
      throw AdminApiException(error.message, error.statusCode);
    }
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> response) {
    final items = response['items'];
    if (items is! List) {
      throw AdminApiException('The server returned an invalid item list.');
    }
    if (items.any((item) => item is! Map)) {
      throw AdminApiException('The server returned an invalid item.');
    }
    return [
      for (final item in items)
        {
          for (final entry in (item as Map).entries)
            entry.key.toString(): entry.value,
        },
    ];
  }

  @override
  Future<Overview> overview() async =>
      Overview.fromJson(await _send('GET', '/overview'));

  @override
  Future<List<VerificationRequest>> verifications({
    String status = 'pending',
  }) async =>
      _items(await _send('GET', '/verifications', query: {'status': status}))
          .map(VerificationRequest.fromJson)
          .toList();

  @override
  Future<Uint8List> downloadEvidence(String id) =>
      _downloadBytes('/api/admin/verifications/$id/evidence');

  @override
  Future<Uint8List> downloadReportEvidence(
    String reportId,
    String evidenceId,
  ) => _downloadBytes('/api/admin/reports/$reportId/evidence/$evidenceId');

  Future<Uint8List> _downloadBytes(String path) async {
    try {
      final response = await apiClient.dio.get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw AdminApiException('The evidence file is empty.');
      }
      return Uint8List.fromList(bytes);
    } on ApiFailure catch (error) {
      throw AdminApiException(error.message, error.statusCode);
    } on DioException catch (error) {
      final failure = ApiFailure.fromDio(error);
      throw AdminApiException(failure.message, failure.statusCode);
    }
  }

  @override
  Future<void> decideVerification(
    String id, {
    required bool approve,
    required String reason,
  }) async {
    await _send(
      'POST',
      '/verifications/$id/decision',
      body: {'approve': approve, 'reason': reason},
    );
  }

  @override
  Future<List<ReportItem>> reports({String status = 'open'}) async =>
      _items(await _send('GET', '/reports', query: {'status': status}))
          .map(ReportItem.fromJson)
          .toList();

  @override
  Future<void> resolveReport(
    String id, {
    required String status,
    required String note,
    bool suspendTarget = false,
  }) async {
    await _send(
      'POST',
      '/reports/$id/resolve',
      body: {'status': status, 'note': note, 'suspend_target': suspendTarget},
    );
  }

  @override
  Future<List<AdminUser>> users({
    String? q,
    String? role,
    String? status,
  }) async => _items(
    await _send(
      'GET',
      '/users',
      query: {'q': q, 'role': role, 'status': status},
    ),
  ).map(AdminUser.fromJson).toList();

  @override
  Future<void> setUserStatus(
    String id, {
    required bool suspend,
    required String reason,
  }) async {
    await _send(
      'POST',
      '/users/$id/status',
      body: {'status': suspend ? 'suspended' : 'active', 'reason': reason},
    );
  }

  @override
  Future<void> deleteUser(String id, {required String reason}) async {
    try {
      await apiClient.delete('/api/admin/users/$id', data: {'reason': reason});
    } on ApiFailure catch (error) {
      throw AdminApiException(error.message, error.statusCode);
    }
  }

  @override
  Future<List<AuditEntry>> audit() async =>
      _items(await _send('GET', '/audit')).map(AuditEntry.fromJson).toList();
}

/// Offline sample data so the dashboard runs before the backend is ready.
class MockAdminRepository implements AdminRepository {
  final _now = DateTime.now();
  late final List<VerificationRequest> _v = [
    VerificationRequest(
      id: 'v1',
      tutorName: 'Maria Santos',
      tutorEmail: 'maria@example.com',
      status: 'pending',
      evidenceNote: 'Transcript of records (PDF)',
      submittedAt: _now.subtract(const Duration(hours: 5)),
    ),
    VerificationRequest(
      id: 'v2',
      tutorName: 'Juan Dela Cruz',
      tutorEmail: 'juan@example.com',
      status: 'pending',
      evidenceNote: 'School ID + certificate',
      submittedAt: _now.subtract(const Duration(days: 1)),
    ),
  ];
  late final List<ReportItem> _r = [
    ReportItem(
      id: 'r1',
      reporterName: 'Ana (student)',
      reportedName: 'Mark (tutor)',
      reason: 'No-show',
      details: 'Tutor did not attend the agreed session.',
      status: 'open',
      createdAt: _now.subtract(const Duration(hours: 9)),
    ),
  ];
  late final List<AdminUser> _u = [
    AdminUser(
      id: 'u1',
      name: 'Maria Santos',
      email: 'maria@example.com',
      role: 'tutor',
      status: 'active',
      verified: false,
      createdAt: _now.subtract(const Duration(days: 30)),
    ),
    AdminUser(
      id: 'u2',
      name: 'Ana Reyes',
      email: 'ana@example.com',
      role: 'student',
      status: 'active',
      verified: false,
      createdAt: _now.subtract(const Duration(days: 12)),
    ),
    AdminUser(
      id: 'u3',
      name: 'Mark Lim',
      email: 'mark@example.com',
      role: 'tutor',
      status: 'suspended',
      verified: true,
      createdAt: _now.subtract(const Duration(days: 60)),
    ),
  ];
  final List<AuditEntry> _a = [];

  Future<T> _d<T>(T v) =>
      Future.delayed(const Duration(milliseconds: 250), () => v);
  void _log(String action, String type, String id, String reason) => _a.insert(
    0,
    AuditEntry(
      id: '${_a.length + 1}',
      adminName: 'You (mock)',
      action: action,
      targetType: type,
      targetId: id,
      reason: reason,
      createdAt: DateTime.now(),
    ),
  );

  @override
  Future<Overview> overview() => _d(
    Overview(
      pendingVerifications: _v.where((e) => e.status == 'pending').length,
      openReports: _r.where((e) => e.status == 'open').length,
      byRole: {'student': 1, 'tutor': 2, 'admin': 1},
      byStatus: {
        'active': _u.where((e) => !e.isSuspended).length + 1,
        'suspended': _u.where((e) => e.isSuspended).length,
      },
    ),
  );

  @override
  Future<List<VerificationRequest>> verifications({
    String status = 'pending',
  }) => _d(_v.where((e) => e.status == status).toList());

  @override
  Future<void> decideVerification(
    String id, {
    required bool approve,
    required String reason,
  }) async {
    final i = _v.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final o = _v[i];
    _v[i] = VerificationRequest(
      id: o.id,
      tutorName: o.tutorName,
      tutorEmail: o.tutorEmail,
      status: approve ? 'approved' : 'rejected',
      evidenceNote: o.evidenceNote,
      submittedAt: o.submittedAt,
      reviewedAt: DateTime.now(),
      decisionReason: reason,
    );
    _log(
      approve ? 'verification.approve' : 'verification.reject',
      'verification',
      id,
      reason,
    );
    await _d(null);
  }

  @override
  Future<Uint8List> downloadEvidence(String id) async =>
      throw AdminApiException(
        'Evidence downloads are unavailable in demo mode.',
      );

  @override
  Future<Uint8List> downloadReportEvidence(
    String reportId,
    String evidenceId,
  ) async => throw AdminApiException(
    'Report evidence downloads are unavailable in demo mode.',
  );

  @override
  Future<List<ReportItem>> reports({String status = 'open'}) =>
      _d(_r.where((e) => e.status == status).toList());

  @override
  Future<void> resolveReport(
    String id, {
    required String status,
    required String note,
    bool suspendTarget = false,
  }) async {
    final i = _r.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final o = _r[i];
    _r[i] = ReportItem(
      id: o.id,
      reporterName: o.reporterName,
      reportedName: o.reportedName,
      reason: o.reason,
      details: o.details,
      status: status,
      createdAt: o.createdAt,
    );
    _log('report.$status', 'report', id, note);
    await _d(null);
  }

  @override
  Future<List<AdminUser>> users({String? q, String? role, String? status}) =>
      _d(
        _u.where((e) {
          final hit =
              q == null ||
              q.isEmpty ||
              e.name.toLowerCase().contains(q.toLowerCase()) ||
              e.email.toLowerCase().contains(q.toLowerCase());
          return hit &&
              (role == null || role.isEmpty || e.role == role) &&
              (status == null || status.isEmpty || e.status == status);
        }).toList(),
      );

  @override
  Future<void> setUserStatus(
    String id, {
    required bool suspend,
    required String reason,
  }) async {
    final i = _u.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final o = _u[i];
    _u[i] = AdminUser(
      id: o.id,
      name: o.name,
      email: o.email,
      role: o.role,
      status: suspend ? 'suspended' : 'active',
      verified: o.verified,
      createdAt: o.createdAt,
    );
    _log(suspend ? 'user.suspend' : 'user.restore', 'user', id, reason);
    await _d(null);
  }

  @override
  Future<void> deleteUser(String id, {required String reason}) async {
    final index = _u.indexWhere((user) => user.id == id);
    if (index < 0) return;
    _u.removeAt(index);
    _log('user.delete', 'user', id, reason);
    await _d(null);
  }

  @override
  Future<List<AuditEntry>> audit() => _d(List.of(_a));
}

/// Single switch-point, initialized from the app's API client.
class AdminModule {
  static AdminRepository? _repo;

  static AdminRepository get repo =>
      _repo ?? (throw StateError('Admin module has not been configured.'));

  static void configure({required ApiClient apiClient}) {
    _repo = HttpAdminRepository(apiClient: apiClient);
  }

  static void reset() => _repo = null;
}
