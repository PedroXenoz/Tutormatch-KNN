import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'token_storage.dart';

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: bool.fromEnvironment('dart.library.js_interop')
      ? 'http://localhost:8080'
      : 'http://10.0.2.2:8080',
);

class ApiFailure implements Exception {
  const ApiFailure({
    required this.message,
    this.statusCode,
    this.code,
    this.fields = const {},
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Map<String, String> fields;

  factory ApiFailure.fromDio(DioException exception) {
    final response = exception.response;
    final data = response?.data;
    final envelope = data is Map ? data['error'] : null;
    if (envelope is Map) {
      final rawFields = envelope['fields'];
      return ApiFailure(
        message: envelope['message']?.toString() ?? 'Request failed.',
        statusCode: response?.statusCode,
        code: envelope['code']?.toString(),
        fields: rawFields is Map
            ? {
                for (final entry in rawFields.entries)
                  entry.key.toString(): entry.value.toString(),
              }
            : const {},
      );
    }
    return ApiFailure(
      message: response == null
          ? 'Cannot reach TutorMatch. Check your connection and try again.'
          : 'Request failed. Please try again.',
      statusCode: response?.statusCode,
    );
  }

  @override
  String toString() => message;
}

class ApiClient {
  static const _requestTimeout = Duration(seconds: 60);

  static BaseOptions _baseOptions(
    String baseUrl, {
    bool includeJsonAccept = true,
  }) => BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: _requestTimeout,
    receiveTimeout: _requestTimeout,
    sendTimeout: _requestTimeout,
    headers: includeJsonAccept ? const {'Accept': 'application/json'} : null,
  );

  ApiClient({
    required this.tokens,
    required this.onSessionExpired,
    String baseUrl = apiBaseUrl,
  }) : _baseUrl = baseUrl {
    _dio = Dio(_baseOptions(baseUrl));
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _addAccessToken,
        onError: _handleUnauthorized,
      ),
    );
  }

  final TokenStorage tokens;
  final Future<void> Function() onSessionExpired;
  final String _baseUrl;
  late final Dio _dio;
  Future<void>? _refreshInProgress;

  Dio get dio => _dio;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? queryParameters,
  }) => _mapRequest(
    () => _dio.get<dynamic>(path, queryParameters: queryParameters),
  );

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, Object?>? queryParameters,
  }) => _mapRequest(
    () =>
        _dio.post<dynamic>(path, data: data, queryParameters: queryParameters),
  );

  Future<void> logout(String? refreshToken) async {
    final client = Dio(_baseOptions(_baseUrl));
    try {
      await client.post<dynamic>(
        '/api/auth/logout',
        data: {'refreshToken': refreshToken},
      );
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _mapRequest(() => _dio.patch<dynamic>(path, data: data));

  Future<Map<String, dynamic>> put(String path, {Object? data}) =>
      _mapRequest(() => _dio.put<dynamic>(path, data: data));

  Future<void> delete(String path, {Object? data}) async {
    try {
      await _dio.delete<dynamic>(path, data: data);
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> uploadPhoto({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final form = FormData.fromMap({
        'photo': MultipartFile.fromBytes(bytes, filename: fileName),
      });
      final response = await _dio.post<dynamic>('/api/me/photo', data: form);
      return _asMap(response.data);
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> uploadVerificationEvidence({
    required Uint8List bytes,
    required String fileName,
    required String note,
  }) async {
    try {
      final form = FormData.fromMap({
        'evidence': MultipartFile.fromBytes(bytes, filename: fileName),
        'note': note,
      });
      final response = await _dio.post<dynamic>(
        '/api/me/verification',
        data: form,
      );
      return _asMap(response.data);
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> uploadLegitimacyProof({
    required Uint8List bytes,
    required String fileName,
    String caption = '',
  }) async {
    try {
      final form = FormData.fromMap({
        'photo': MultipartFile.fromBytes(bytes, filename: fileName),
        if (caption.trim().isNotEmpty) 'caption': caption.trim(),
      });
      final response = await _dio.post<dynamic>(
        '/api/me/legitimacy-proofs',
        data: form,
      );
      return _asMap(response.data);
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    }
  }

  Future<void> deleteLegitimacyProof(int proofId) async {
    await delete('/api/me/legitimacy-proofs/$proofId');
  }

  String resolveMediaUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) return value;
    return Uri.parse(_baseUrl).resolve(value).toString();
  }

  void close() => _dio.close(force: true);

  Future<Map<String, dynamic>> _mapRequest(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      final response = await request();
      return _asMap(response.data);
    } on DioException catch (error) {
      throw ApiFailure.fromDio(error);
    }
  }

  static Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return {
        for (final entry in value.entries) entry.key.toString(): entry.value,
      };
    }
    return <String, dynamic>{};
  }

  Future<void> _addAccessToken(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await tokens.readAccessToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  Future<void> _handleUnauthorized(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final options = error.requestOptions;
    final path = options.path;
    final isAuthRequest =
        path.endsWith('/api/auth/login') ||
        path.endsWith('/api/auth/register') ||
        path.endsWith('/api/auth/verify-email') ||
        path.endsWith('/api/auth/refresh') ||
        path.endsWith('/api/auth/reset-password');
    if (error.response?.statusCode != 401 ||
        options.extra['tm_retried'] == true ||
        isAuthRequest) {
      handler.next(error);
      return;
    }

    try {
      await _refreshTokens();
      final accessToken = await tokens.readAccessToken();
      if (accessToken == null || accessToken.isEmpty) {
        throw StateError('Refresh completed without an access token.');
      }
      options
        ..headers['Authorization'] = 'Bearer $accessToken'
        ..extra['tm_retried'] = true;
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on Object {
      await tokens.clear();
      await onSessionExpired();
      handler.next(error);
    }
  }

  Future<void> _refreshTokens() {
    final activeRefresh = _refreshInProgress;
    if (activeRefresh != null) return activeRefresh;

    late final Future<void> sharedRefresh;
    sharedRefresh = _performRefresh().whenComplete(() {
      if (identical(_refreshInProgress, sharedRefresh)) {
        _refreshInProgress = null;
      }
    });
    _refreshInProgress = sharedRefresh;
    return sharedRefresh;
  }

  Future<void> _performRefresh() async {
    final refreshToken = await tokens.readRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      throw StateError('No refresh token is available.');
    }
    final response = await Dio(
      _baseOptions(_baseUrl, includeJsonAccept: false),
    ).post<dynamic>('/api/auth/refresh', data: {'refreshToken': refreshToken});
    final body = _asMap(response.data);
    final access = body['accessToken']?.toString() ?? '';
    final refresh = body['refreshToken']?.toString() ?? '';
    if (access.isEmpty || refresh.isEmpty) {
      throw StateError('The refresh response did not contain both tokens.');
    }
    await tokens.saveTokens(accessToken: access, refreshToken: refresh);
  }
}
