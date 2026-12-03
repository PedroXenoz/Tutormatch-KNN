import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

int _nextViewId = 0;

/// The reCAPTCHA checkbox is 304px wide, and its image challenge opens in a
/// fixed overlay inside the same iframe. Keep the widget short until the quiz
/// opens so the page does not show a large empty white block.
const double _captchaWidth = 304;
const double _captchaCollapsedHeight = 100;
const double _captchaExpandedHeight = 600;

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
  bool _expanded = false;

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
      ..style.width = '${_captchaWidth.toInt()}px'
      ..style.height = '${_captchaCollapsedHeight.toInt()}px'
      ..style.overflow = 'visible';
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
      case 'resize':
        final expanded = decoded['value'] == 'expanded';
        if (expanded != _expanded) {
          _frame.style.height =
              '${(expanded ? _captchaExpandedHeight : _captchaCollapsedHeight).toInt()}px';
          setState(() => _expanded = expanded);
        }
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
    width: _captchaWidth,
    height: _expanded ? _captchaExpandedHeight : _captchaCollapsedHeight,
    child: HtmlElementView(viewType: _viewType),
  );
}
