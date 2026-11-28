import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/auth/auth_service.dart';

Future<Response> onRequest(RequestContext context) async {
  final service = context.read<AuthService>();
  final principal = context.read<AuthPrincipal>();
  if (context.request.method == HttpMethod.get) {
    final result = await service.mySecurityQuestions(principal.userId);
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.put) {
    final decoded = await context.request.json();
    final body = decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{};
    final result = await service.updateSecurityQuestions(
      userId: principal.userId,
      body: body,
      ipAddress: context.request.connectionInfo.remoteAddress.address,
      userAgent: context.request.headers['user-agent'],
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
