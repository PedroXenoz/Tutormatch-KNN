import 'package:backend/auth/password_hasher.dart';
import 'package:test/test.dart';

void main() {
  test('scrypt hash verifies and reports a benchmark time', () {
    const hasher = PasswordHasher();
    final stopwatch = Stopwatch()..start();
    final hash = hasher.hash('TutorMatch2026');
    stopwatch.stop();
    // ignore: avoid_print
    print('scrypt hash benchmark: ${stopwatch.elapsedMilliseconds} ms');

    expect(hash, startsWith('scrypt:32768:8:1\$'));
    final verifyStopwatch = Stopwatch()..start();
    expect(hasher.verify(hash, 'TutorMatch2026'), isTrue);
    verifyStopwatch.stop();
    // ignore: avoid_print
    print('scrypt verify benchmark: ${verifyStopwatch.elapsedMilliseconds} ms');
    expect(hasher.verify(hash, 'different-password'), isFalse);
  });
}
