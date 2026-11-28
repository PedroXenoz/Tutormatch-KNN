import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context, String filename) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final avatar = await context.read<ProfileService>().readAvatar(filename);
  if (avatar == null) return Response(statusCode: HttpStatus.notFound);
  return Response.bytes(
    body: avatar.bytes,
    headers: {
      HttpHeaders.contentTypeHeader: avatar.contentType,
      HttpHeaders.cacheControlHeader: 'public, max-age=31536000, immutable',
      'X-Content-Type-Options': 'nosniff',
    },
  );
}
