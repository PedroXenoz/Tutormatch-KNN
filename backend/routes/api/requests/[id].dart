import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.patch) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final requestId = int.tryParse(id);
  if (requestId == null || requestId < 1) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Request not found.'},
      },
    );
  }
  final decoded = await context.request.json();
  final result = await context.read<InteractionService>().updateRequest(
    userId: context.read<AuthPrincipal>().userId,
    requestId: requestId,
    ipAddress: context.request.connectionInfo.remoteAddress.address,
    userAgent: context.request.headers['user-agent'],
    body: decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{},
  );
  if (result.statusCode == HttpStatus.noContent) {
    return Response(statusCode: result.statusCode);
  }
  return Response.json(statusCode: result.statusCode, body: result.body);
}
