import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../lib/profile/profile_service.dart';

Response onRequest(RequestContext context) {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = context.read<ProfileService>().levels();
  return Response.json(statusCode: result.statusCode, body: result.body);
}
