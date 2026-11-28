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
  final result = await context.read<SafetyService>().blockConversation(
    userId: context.read<AuthPrincipal>().userId,
    conversationId: conversationId,
  );
  if (result.statusCode == HttpStatus.noContent) {
    return Response(statusCode: result.statusCode);
  }
  return Response.json(statusCode: result.statusCode, body: result.body);
}
