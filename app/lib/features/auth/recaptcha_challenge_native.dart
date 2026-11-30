import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'recaptcha_html.dart';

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
  WebViewController? _controller;
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _loadChallenge();
    }
  }

  Future<void> _loadChallenge() async {
    try {
      final controller = WebViewController();
      _controller = controller;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(Colors.white);
      await controller.addJavaScriptChannel(
        'TutorMatchCaptcha',
        onMessageReceived: (message) => _handleMessage(message.message),
      );
      await controller.loadHtmlString(
        buildRecaptchaHtml(widget.siteKey),
        baseUrl: 'https://localhost',
      );
      if (mounted) setState(() => _loading = false);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not open the security check. Please try again.';
      });
      widget.onError(error.message ?? _loadError!);
    }
  }

  void _handleMessage(String raw) {
    if (!mounted) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      widget.onError('Google reCAPTCHA returned an invalid response.');
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      widget.onError('Google reCAPTCHA returned an invalid response.');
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
    if (oldWidget.resetVersion != widget.resetVersion && _controller != null) {
      unawaited(_controller!.runJavaScript('window.resetTutorMatchCaptcha();'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox(
        height: 78,
        child: Center(
          child: Text('Google reCAPTCHA is available on Android and Web.'),
        ),
      );
    }

    if (_loadError != null) {
      return SizedBox(
        width: 304,
        height: 100,
        child: Center(child: Text(_loadError!)),
      );
    }

    final controller = _controller;
    if (controller == null || _loading) {
      return const SizedBox(
        width: 304,
        height: 100,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    return SizedBox(
      width: 304,
      height: 100,
      child: WebViewWidget(controller: controller),
    );
  }
}
