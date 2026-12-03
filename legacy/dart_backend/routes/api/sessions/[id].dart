import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/sessions/session_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.patch) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final sessionId = int.tryParse(id);
  if (sessionId == null || sessionId <= 0) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Session not found.'},
      },
    );
  }
  final decoded = await context.request.json();
  final result = await context.read<SessionService>().update(
    userId: context.read<AuthPrincipal>().userId,
    sessionId: sessionId,
    body: decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{},
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
