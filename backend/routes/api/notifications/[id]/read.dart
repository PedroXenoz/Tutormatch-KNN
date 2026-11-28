import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../../lib/auth/auth_principal.dart';
import '../../../../lib/interactions/interaction_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.patch) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final notificationId = int.tryParse(id);
  if (notificationId == null || notificationId < 1) {
    return Response(statusCode: HttpStatus.notFound);
  }
  final result = await context.read<InteractionService>().markNotificationRead(
    userId: context.read<AuthPrincipal>().userId,
    notificationId: notificationId,
  );
  return Response(statusCode: result.statusCode);
}
