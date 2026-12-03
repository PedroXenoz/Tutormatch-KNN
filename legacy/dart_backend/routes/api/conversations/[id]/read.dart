import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../../lib/auth/auth_principal.dart';
import '../../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.patch) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final conversationId = int.tryParse(id);
  if (conversationId == null || conversationId < 1) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Conversation not found.'},
      },
    );
  }
  final decoded = await context.request.json();
  final result = await context.read<InteractionService>().markConversationRead(
    userId: context.read<AuthPrincipal>().userId,
    conversationId: conversationId,
    body: decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{},
  );
  if (result.statusCode == HttpStatus.noContent) {
    return Response(statusCode: result.statusCode);
  }
  return Response.json(statusCode: result.statusCode, body: result.body);
}
