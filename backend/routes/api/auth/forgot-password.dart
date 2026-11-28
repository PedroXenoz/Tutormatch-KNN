import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final decoded = await context.request.json();
  final body = decoded is Map
      ? Map<String, Object?>.from(decoded)
      : <String, Object?>{};
  final result = await context.read<AuthService>().forgotPassword(
    body: body,
    ipAddress: context.request.connectionInfo.remoteAddress.address,
    userAgent: context.request.headers['user-agent'],
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
