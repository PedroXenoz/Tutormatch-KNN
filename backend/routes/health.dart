import 'dart:convert';

import 'package:dart_frog/dart_frog.dart';

Response onRequest(RequestContext context) {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: 405);
  }

  return Response(
    headers: const {'content-type': 'application/json'},
    body: jsonEncode({
      'status': 'ok',
      'time': DateTime.now().toUtc().toIso8601String(),
    }),
  );
}
