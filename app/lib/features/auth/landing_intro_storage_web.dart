import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

const _landingIntroPlayedKey = 'tutormatch.landingIntroPlayed.v1';

bool claimLandingIntroPlayback() {
  try {
    final storage = web.window.localStorage;
    if (storage.getItem(_landingIntroPlayedKey) != null) return false;
    storage.setItem(_landingIntroPlayedKey, 'true');
    return true;
  } catch (error) {
    if (error.isA<web.DOMException>()) {
      debugPrint('Could not persist landing intro playback: $error');
      return true;
    }
    rethrow;
  }
}
