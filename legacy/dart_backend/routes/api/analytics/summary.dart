import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/analytics/analytics_service.dart';
import '../../../lib/auth/auth_principal.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final result = await context.read<AnalyticsService>().summary(
    userId: context.read<AuthPrincipal>().userId,
  );
  return Response.json(statusCode: result.statusCode, body: result.body);
}
