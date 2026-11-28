import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final profileId = int.tryParse(id);
  if (profileId == null || profileId < 1) {
    return Response.json(
      statusCode: HttpStatus.notFound,
      body: {
        'error': {'code': 'NOT_FOUND', 'message': 'Profile not found.'},
      },
    );
  }
  final result = await context.read<ProfileService>().publicProfile(
    viewerId: context.read<AuthPrincipal>().userId,
    profileId: profileId,
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
