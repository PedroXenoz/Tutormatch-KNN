import 'package:shared/shared.dart';
import 'package:test/test.dart';

void main() {
  test('ApiHealth parses JSON', () {
    final health = ApiHealth.fromJson({
      'status': 'ok',
      'time': '2026-11-27T03:51:20Z',
    });

    expect(health.status, 'ok');
    expect(health.time, '2026-11-27T03:51:20Z');
  });
}
