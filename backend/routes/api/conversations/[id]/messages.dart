import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../../lib/auth/auth_principal.dart';
import '../../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  final conversationId = int.tryParse(id);
  if (conversationId == null || conversationId < 1) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Conversation not found.'},
      },
    );
  }
  final service = context.read<InteractionService>();
  final principal = context.read<AuthPrincipal>();
  if (context.request.method == HttpMethod.get) {
    final result = await service.listMessages(
      userId: principal.userId,
      conversationId: conversationId,
      query: context.request.uri.queryParameters,
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.post) {
    final decoded = await context.request.json();
    final result = await service.sendMessage(
      userId: principal.userId,
      conversationId: conversationId,
      ipAddress: context.request.connectionInfo.remoteAddress.address,
      userAgent: context.request.headers['user-agent'],
      body: decoded is Map
          ? Map<String, Object?>.from(decoded)
          : <String, Object?>{},
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
