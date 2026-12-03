import 'package:flutter/material.dart';

class RecaptchaChallenge extends StatelessWidget {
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
  Widget build(BuildContext context) =>
      const Text('Google reCAPTCHA is available on Android and Web.');
}
