import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context) async {
  final service = context.read<ProfileService>();
  final userId = context.read<AuthPrincipal>().userId;
  if (context.request.method == HttpMethod.get) {
    final result = await service.myProfile(userId);
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  if (context.request.method == HttpMethod.patch) {
    final Object? decoded;
    try {
      decoded = await context.request.json();
    } on FormatException {
      return Response.json(
        statusCode: HttpStatus.badRequest,
        body: _invalidBody(),
      );
    }
    if (decoded is! Map) {
      return Response.json(
        statusCode: HttpStatus.badRequest,
        body: _invalidBody(),
      );
    }
    final body = Map<String, Object?>.from(decoded);
    final result = await service.updateMyProfile(userId: userId, body: body);
    return Response.json(statusCode: result.statusCode, body: result.body);
  }
  return Response(statusCode: HttpStatus.methodNotAllowed);
}

Map<String, Object?> _invalidBody() => {
  'error': {
    'code': 'VALIDATION_ERROR',
    'message': 'Please check the highlighted fields.',
    'fields': {'profile': 'Send a JSON object.'},
  },
};
