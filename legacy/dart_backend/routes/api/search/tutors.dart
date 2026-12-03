import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/search/search_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<SearchService>().search(
    principal: context.read<AuthPrincipal>(),
    expectedRole: 'student',
    query: context.request.uri.queryParameters,
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
