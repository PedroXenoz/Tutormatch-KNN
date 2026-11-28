import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../../lib/auth/auth_principal.dart';
import '../../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) {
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
  final result = await context.read<InteractionService>().getConversation(
    userId: context.read<AuthPrincipal>().userId,
    conversationId: conversationId,
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
