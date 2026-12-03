import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/sessions/session_service.dart';

Future<Response> onRequest(RequestContext context) async {
  final service = context.read<SessionService>();
  final userId = context.read<AuthPrincipal>().userId;
  if (context.request.method == HttpMethod.post) {
    final decoded = await context.request.json();
    final result = await service.create(
      userId: userId,
      body: decoded is Map
          ? Map<String, Object?>.from(decoded)
          : <String, Object?>{},
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.get) {
    final result = await service.list(
      userId: userId,
      query: context.request.uri.queryParameters,
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
