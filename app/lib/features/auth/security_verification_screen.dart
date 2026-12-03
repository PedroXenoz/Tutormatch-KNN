import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_toggle.dart';
import 'recaptcha_challenge.dart';

/// A dedicated, full-screen home for the reCAPTCHA challenge.
///
/// The challenge is rendered at its natural 304px width here instead of being
/// squeezed into a dialog or scaled with a transform. Platform views (Android
/// WebView / web iframe) do not survive Flutter transforms reliably, so giving
/// the widget its own section is what keeps the image quiz fully visible.
class SecurityVerificationScreen extends StatefulWidget {
  const SecurityVerificationScreen({
    required this.siteKey,
    required this.resetVersion,
    required this.onToken,
    required this.onError,
    super.key,
  });

  final String siteKey;
  final int resetVersion;
  final ValueChanged<String?> onToken;
  final ValueChanged<String> onError;

  @override
  State<SecurityVerificationScreen> createState() =>
      _SecurityVerificationScreenState();
}

class _SecurityVerificationScreenState
    extends State<SecurityVerificationScreen> {
  late int _attempt;
  String? _error;

  @override
  void initState() {
    super.initState();
    _attempt = widget.resetVersion;
  }

  void _handleToken(String? token) {
    if (!mounted) return;
    if (token == null) {
      widget.onToken(null);
      return;
    }
    widget.onToken(token);
    Navigator.of(context).maybePop();
  }

  void _handleError(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    widget.onError(message);
  }

  void _retry() {
    setState(() {
      _error = null;
      _attempt++;
    });
  }

  void _close() {
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 420;
    final pagePadding = compact ? 2.0 : 24.0;
    final cardPadding = compact ? 2.0 : 20.0;

    return Scaffold(
      backgroundColor: palette.cream,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.creamSoft, palette.cream, palette.creamSoft],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 8 : 20,
                  10,
                  compact ? 8 : 20,
                  0,
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _close,
                      tooltip: 'Back to sign in',
                      style: IconButton.styleFrom(
                        foregroundColor: palette.ink,
                        backgroundColor: palette.card.withValues(alpha: 0.9),
                        side: BorderSide(color: palette.creamBorder),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const Spacer(),
                    const ThemeModeToggleButton(compact: true),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pagePadding, 8, pagePadding, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header(context),
                          const SizedBox(height: 22),
                          Card(
                            color: palette.card,
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                cardPadding,
                                compact ? 12 : 20,
                                cardPadding,
                                compact ? 14 : 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compact ? 10 : 0,
                                    ),
                                    child: _statusHeader(context),
                                  ),
                                  if (_error != null) ...[
                                    SizedBox(height: compact ? 10 : 14),
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: compact ? 10 : 0,
                                      ),
                                      child: _errorBanner(context, _error!),
                                    ),
                                  ],
                                  const SizedBox(height: 14),
                                  _challengeArea(),
                                  const SizedBox(height: 10),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compact ? 10 : 0,
                                    ),
                                    child: _actions(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _footerNote(context),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.appPalette;
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: AppColors.orange.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.orange.withValues(alpha: 0.24)),
          ),
          child: const Icon(
            Icons.verified_user_outlined,
            color: AppColors.orange,
            size: 30,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'SECURITY VERIFICATION',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.orange,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          "Let's make sure you're human.",
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontFamily: 'InstrumentSerif',
            fontSize: MediaQuery.sizeOf(context).width < 600 ? 34 : 44,
            height: 1.05,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            children: [
              Text(
                'Complete the reCAPTCHA challenge to continue signing in.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The full challenge, including the image quiz, opens right '
                'here so nothing gets cut off.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusHeader(BuildContext context) {
    final palette = context.appPalette;
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: palette.creamSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.creamBorder),
          ),
          child: const Icon(
            Icons.gpp_good_outlined,
            color: AppColors.orange,
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Google reCAPTCHA challenge',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _error == null
                    ? 'Waiting for verification'
                    : 'Verification needs another try',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _error == null ? palette.muted : palette.error,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorBanner(BuildContext context, String message) {
    final palette = context.appPalette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.error.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: palette.error, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: palette.error,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _challengeArea() {
    final challenge = RecaptchaChallenge(
      key: ValueKey(_attempt),
      siteKey: widget.siteKey,
      resetVersion: _attempt,
      onToken: _handleToken,
      onError: _handleError,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth.isFinite && constraints.maxWidth < 304) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: challenge,
          );
        }
        return Center(child: challenge);
      },
    );
  }

  Widget _actions(BuildContext context) {
    final reload = OutlinedButton.icon(
      onPressed: _retry,
      icon: const Icon(Icons.refresh_rounded, size: 18),
      label: Text(_error == null ? 'Reload challenge' : 'Try again'),
    );
    final close = TextButton(
      onPressed: _close,
      child: const Text('Back to sign in'),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [reload, const SizedBox(height: 6), close],
          );
        }
        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [reload, close],
        );
      },
    );
  }

  Widget _footerNote(BuildContext context) {
    final palette = context.appPalette;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.lock_outline, size: 15, color: palette.muted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Your answer is sent to Google only to confirm you are human.',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted, fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}
