import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../../lib/auth/auth_principal.dart';
import '../../../../lib/safety/safety_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.post) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final conversationId = int.tryParse(id);
  if (conversationId == null || conversationId <= 0) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Conversation not found.'},
      },
    );
  }
  final decoded = await context.request.json();
  final result = await context.read<SafetyService>().reportConversation(
    userId: context.read<AuthPrincipal>().userId,
    conversationId: conversationId,
    body: decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{},
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
