import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

const bool useWebSessionStorage = true;

Future<String?> readWebSessionToken(String key) async {
  try {
    return web.window.sessionStorage.getItem(key);
  } catch (error) {
    throw PlatformException(
      code: 'web-session-storage-unavailable',
      message: error.toString(),
    );
  }
}

Future<void> writeWebSessionToken(String key, String value) async {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (error) {
    throw PlatformException(
      code: 'web-session-storage-unavailable',
      message: error.toString(),
    );
  }
}

Future<void> deleteWebSessionToken(String key) async {
  try {
    web.window.sessionStorage.removeItem(key);
  } catch (error) {
    throw PlatformException(
      code: 'web-session-storage-unavailable',
      message: error.toString(),
    );
  }
}
