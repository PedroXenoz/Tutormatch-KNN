import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context) async {
  final service = context.read<InteractionService>();
  final principal = context.read<AuthPrincipal>();
  if (context.request.method == HttpMethod.post) {
    final decoded = await context.request.json();
    final result = await service.createRequest(
      userId: principal.userId,
      ipAddress: context.request.connectionInfo.remoteAddress.address,
      userAgent: context.request.headers['user-agent'],
      body: decoded is Map
          ? Map<String, Object?>.from(decoded)
          : <String, Object?>{},
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.get) {
    final result = await service.listRequests(
      userId: principal.userId,
      query: context.request.uri.queryParameters,
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
