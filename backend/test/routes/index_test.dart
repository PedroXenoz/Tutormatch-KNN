import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../../routes/index.dart' as route;

class _MockRequestContext extends Mock implements RequestContext {}

void main() {
  group('GET /', () {
    test('responds with a 200 and health JSON', () {
      final context = _MockRequestContext();
      when(
        () => context.request,
      ).thenReturn(Request('GET', Uri.parse('http://localhost/health')));
      final response = route.onRequest(context);
      expect(response.statusCode, equals(HttpStatus.ok));
      expect(
        response.body(),
        completion(allOf(contains('"status":"ok"'), contains('"time":'))),
      );
    });
  });
}
