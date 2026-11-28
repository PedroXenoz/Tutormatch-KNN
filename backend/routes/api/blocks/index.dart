import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/safety/safety_service.dart';

Future<Response> onRequest(RequestContext context) async {
  final service = context.read<SafetyService>();
  final userId = context.read<AuthPrincipal>().userId;
  if (context.request.method == HttpMethod.get) {
    final result = await service.listBlocks(userId: userId);
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
