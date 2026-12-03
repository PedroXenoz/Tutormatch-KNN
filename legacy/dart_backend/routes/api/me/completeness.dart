import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<ProfileService>().myCompleteness(
    context.read<AuthPrincipal>().userId,
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
