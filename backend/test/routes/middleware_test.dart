import 'package:dart_frog/dart_frog.dart';
import 'package:test/test.dart';

import '../../routes/_middleware.dart' as middleware;

class _TestRequestContext implements RequestContext {
  _TestRequestContext(this.request);

  @override
  final Request request;

  @override
  Map<String, String> get mountedParams => const {};

  @override
  RequestContext provide<T extends Object?>(T Function() create) => this;

  @override
  T read<T>() => throw UnimplementedError();
}

void main() {
  group('CORS middleware', () {
    test('answers allowed preflight requests with CORS headers', () async {
      final context = _TestRequestContext(
        Request(
          'OPTIONS',
          Uri.parse('http://localhost:8080/api/auth/login'),
          headers: {
            'origin': 'http://localhost:5173',
            'access-control-request-method': 'POST',
            'access-control-request-headers': 'authorization,content-type',
          },
        ),
      );
      var handlerCalled = false;

      final response = await middleware.middleware((_) async {
        handlerCalled = true;
        return Response();
      })(context);

      expect(response.statusCode, 204);
      expect(handlerCalled, isFalse);
      expect(
        response.headers['access-control-allow-origin'],
        'http://localhost:5173',
      );
      expect(
        response.headers['access-control-allow-methods'],
        'GET, POST, PATCH, PUT, DELETE, OPTIONS',
      );
      expect(
        response.headers['access-control-allow-headers'],
        'Authorization, Content-Type',
      );
    });

    test('adds CORS headers to error responses', () async {
      final response =
          await middleware.middleware((_) async => Response(statusCode: 401))(
            _TestRequestContext(
              Request(
                'GET',
                Uri.parse('http://localhost:8080/api/auth/me'),
                headers: {'origin': 'http://127.0.0.1:4173'},
              ),
            ),
          );

      expect(response.statusCode, 401);
      expect(
        response.headers['access-control-allow-origin'],
        'http://127.0.0.1:4173',
      );
      expect(
        response.headers['access-control-allow-methods'],
        'GET, POST, PATCH, PUT, DELETE, OPTIONS',
      );
      expect(
        response.headers['access-control-allow-headers'],
        'Authorization, Content-Type',
      );
    });

    test('does not echo origins outside localhost', () async {
      final response =
          await middleware.middleware((_) async => Response(statusCode: 500))(
            _TestRequestContext(
              Request(
                'GET',
                Uri.parse('http://localhost:8080/health'),
                headers: {'origin': 'http://localhost.attacker.test:5173'},
              ),
            ),
          );

      expect(response.statusCode, 500);
      expect(response.headers['access-control-allow-origin'], isNull);
    });
  });
}
