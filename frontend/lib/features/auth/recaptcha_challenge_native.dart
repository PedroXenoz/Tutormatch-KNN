import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'recaptcha_html.dart';

/// reCAPTCHA renders a 304px wide checkbox and opens its image challenge in a
/// fixed overlay inside the same viewport. The widget starts short so the page
/// stays tidy, then grows to give the whole quiz enough room to appear.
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
  WebViewController? _controller;
  bool _loading = true;
  bool _expanded = false;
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not open the security check. Please try again.';
      });
      widget.onError(_loadError!);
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
      case 'resize':
        final expanded = decoded['value'] == 'expanded';
        if (expanded != _expanded) {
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

    final controller = _controller;
    final challenge = _loadError != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _loadError!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, height: 1.5),
              ),
            ),
          )
        : controller == null || _loading
        ? const Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : WebViewWidget(controller: controller);

    return SizedBox(
      width: _captchaWidth,
      height: _expanded ? _captchaExpandedHeight : _captchaCollapsedHeight,
      child: challenge,
    );
  }
}
