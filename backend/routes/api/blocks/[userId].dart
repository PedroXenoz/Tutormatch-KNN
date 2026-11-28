import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/safety/safety_service.dart';

Future<Response> onRequest(RequestContext context, String userId) async {
  final otherUserId = int.tryParse(userId);
  if (otherUserId == null || otherUserId <= 0) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'User not found.'},
      },
    );
  }
  final service = context.read<SafetyService>();
  final currentUserId = context.read<AuthPrincipal>().userId;
  if (context.request.method == HttpMethod.post) {
    final result = await service.blockUser(
      userId: currentUserId,
      otherUserId: otherUserId,
    );
    if (result.statusCode == HttpStatus.noContent) {
      return Response(statusCode: result.statusCode);
    }
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.delete) {
    final result = await service.unblockUser(
      userId: currentUserId,
      otherUserId: otherUserId,
    );
    if (result.statusCode == HttpStatus.noContent) {
      return Response(statusCode: result.statusCode);
    }
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}
