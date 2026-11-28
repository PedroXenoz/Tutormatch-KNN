import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<ProfileService>().subjects(
    context.request.uri.queryParameters['q'] ?? '',
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
