import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.patch) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context
      .read<InteractionService>()
      .markAllNotificationsRead(userId: context.read<AuthPrincipal>().userId);
  return Response(statusCode: result.statusCode);
}
