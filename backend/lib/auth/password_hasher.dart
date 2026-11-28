import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

class PasswordHasher {
  const PasswordHasher();

  static const _n = 32768;
  static const _r = 8;
  static const _p = 1;
  static const _keyLength = 64;

  String hash(String password) {
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => Random.secure().nextInt(256)),
    );
    final derived = _derive(password, salt);
    return 'scrypt:$_n:$_r:$_p\$'
        '${base64Url.encode(salt).replaceAll('=', '')}\$'
        '${base64Url.encode(derived).replaceAll('=', '')}';
  }

  bool verify(String encoded, String password) {
    final parts = encoded.split(r'$');
    if (parts.length != 3 || parts[0] != 'scrypt:$_n:$_r:$_p') {
      return false;
    }

    try {
      final salt = _decodeBase64Url(parts[1]);
      final expected = _decodeBase64Url(parts[2]);
      final actual = _derive(password, salt);
      if (expected.length != actual.length) return false;
      var difference = 0;
      for (var index = 0; index < expected.length; index++) {
        difference |= expected[index] ^ actual[index];
      }
      return difference == 0;
    } on FormatException {
      return false;
    }
  }

  Uint8List _derive(String password, Uint8List salt) {
    final derivator = Scrypt()
      ..init(ScryptParameters(_n, _r, _p, _keyLength, salt));
    return derivator.process(Uint8List.fromList(utf8.encode(password)));
  }

  Uint8List _decodeBase64Url(String value) {
    final normalized = base64Url.normalize(value);
    return Uint8List.fromList(base64Url.decode(normalized));
  }
}
