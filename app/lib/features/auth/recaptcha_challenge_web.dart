import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

int _nextViewId = 0;

class RecaptchaChallenge extends StatefulWidget {
  const RecaptchaChallenge({
    required this.siteKey,
    required this.onToken,
    required this.onError,
    required this.resetVersion,
    super.key,
  });

  final String siteKey;
  final ValueChanged<String?> onToken;
  final ValueChanged<String> onError;
  final int resetVersion;

  @override
  State<RecaptchaChallenge> createState() => _RecaptchaChallengeState();
}

class _RecaptchaChallengeState extends State<RecaptchaChallenge> {
  late final String _viewType;
  late final web.HTMLIFrameElement _frame;
  late final JSFunction _messageListener;

  @override
  void initState() {
    super.initState();
    _viewType = 'tutormatch-recaptcha-${_nextViewId++}';
    final recaptchaUri = Uri.base
        .resolve('recaptcha.html')
        .replace(queryParameters: {'sitekey': widget.siteKey});
    _frame = web.HTMLIFrameElement()
      ..src = recaptchaUri.toString()
      ..style.border = '0'
      ..style.width = '304px'
      ..style.height = '100px'
      ..style.overflow = 'hidden';
    _messageListener = ((web.Event event) => _handleMessage(
      event as web.MessageEvent,
    )).toJS;
    ui.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _frame,
    );
    web.window.addEventListener('message', _messageListener);
  }

  void _handleMessage(web.MessageEvent event) {
    final messageData = event.data;
    if (event.origin != web.window.location.origin ||
        event.source != _frame.contentWindow ||
        messageData == null ||
        !messageData.isA<JSString>()) {
      return;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode((messageData as JSString).toDart);
    } on FormatException {
      widget.onError('Google reCAPTCHA returned an invalid response.');
      return;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['source'] != 'tutormatch-recaptcha') {
      return;
    }

    switch (decoded['type']) {
      case 'verified':
        final token = decoded['value'];
        if (token is String && token.isNotEmpty) {
          widget.onToken(token);
        }
        return;
      case 'expired':
        widget.onToken(null);
        return;
      case 'error':
        final message = decoded['value'];
        widget.onError(
          message is String && message.isNotEmpty
              ? message
              : 'Google reCAPTCHA could not load. Try again.',
        );
        return;
    }
  }

  @override
  void didUpdateWidget(covariant RecaptchaChallenge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetVersion != widget.resetVersion) {
      _frame.contentWindow?.postMessage(
        jsonEncode({'source': 'tutormatch-captcha-parent', 'type': 'reset'})
            .toJS,
        '*'.toJS,
      );
    }
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _messageListener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 304,
    height: 100,
    child: HtmlElementView(viewType: _viewType),
  );
}
