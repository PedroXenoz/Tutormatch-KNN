import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../lib/analytics/analytics_service.dart';
import '../../lib/auth/auth_principal.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final decoded = await context.request.json();
  final result = await context.read<AnalyticsService>().trackEvent(
    userId: context.read<AuthPrincipal>().userId,
    body: decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{},
  );
  if (result.statusCode == HttpStatus.noContent) {
    return Response(statusCode: result.statusCode);
  }
  return Response.json(statusCode: result.statusCode, body: result.body);
}
