import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/auth/auth_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<AuthService>().currentUser(
    context.read<AuthPrincipal>(),
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
