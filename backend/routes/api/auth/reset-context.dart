import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<AuthService>().resetContext(
    context.request.uri.queryParameters['token'] ?? '',
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
