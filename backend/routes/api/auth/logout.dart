import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/auth/auth_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  await context.read<AuthService>().logout(
    principal: context.read<AuthPrincipal>(),
    ipAddress: context.request.connectionInfo.remoteAddress.address,
    userAgent: context.request.headers['user-agent'],
  );
  return Response(statusCode: HttpStatus.noContent);
}
