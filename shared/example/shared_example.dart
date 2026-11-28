import 'package:shared/shared.dart';

void main() {
  const health = ApiHealth(status: 'ok', time: '2026-11-27T03:51:20Z');
  print('health: ${health.status} ${health.time}');
}
