import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/cabadbaran_locations.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_toggle.dart';
import '../../core/widgets/app_widgets.dart';
import 'security_verification_screen.dart';

const _questionBank = <Map<String, String>>[
  {
    'key': 'childhood_street',
    'text': 'What was the name of the street you grew up on?',
  },
  {'key': 'first_pet', 'text': 'What was the name of your first pet?'},
  {'key': 'mother_maiden', 'text': "What is your mother's maiden name?"},
  {'key': 'first_school', 'text': 'What elementary school did you attend?'},
  {'key': 'childhood_nickname', 'text': 'What was your childhood nickname?'},
  {
    'key': 'favorite_teacher',
    'text': 'What was the name of your favorite teacher?',
  },
  {'key': 'first_job', 'text': 'What was the name of your first employer?'},
  {'key': 'birth_city', 'text': 'In what city or town were you born?'},
  {'key': 'favorite_food', 'text': 'What is your favorite home-cooked food?'},
  {
    'key': 'childhood_friend',
    'text': 'What was the first name of your best childhood friend?',
  },
];

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _remember = true;
  bool _showPassword = false;
  bool _captchaConfigLoading = true;
  bool _captchaEnabled = false;
  String _captchaSiteKey = '';
  String? _captchaConfigError;
  String? _captchaError;
  String? _captchaToken;
  int _captchaResetVersion = 0;
  String? _error;
  String? _errorCode;

  @override
  void initState() {
    super.initState();
    _loadCaptchaConfig();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadCaptchaConfig() async {
    setState(() {
      _captchaConfigLoading = true;
      _captchaConfigError = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/public-config');
      if (!mounted) return;
      setState(() {
        _captchaEnabled = response['recaptchaEnabled'] == true;
        _captchaSiteKey = response['recaptchaSiteKey']?.toString() ?? '';
        _captchaConfigLoading = false;
        _captchaToken = null;
        _captchaError = null;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _captchaConfigLoading = false;
        _captchaConfigError = error.message;
      });
    }
  }

  void _onCaptchaToken(String? token) {
    if (!mounted) return;
    setState(() {
      _captchaToken = token;
      _captchaError = null;
      _error = null;
    });
  }

  void _onCaptchaError(String message) {
    if (!mounted) return;
    setState(() {
      _captchaToken = null;
      _captchaError = message;
    });
  }

  Future<void> _openSecurityCheck() async {
    if (!mounted || !_captchaEnabled) return;
    setState(() => _captchaError = null);
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SecurityVerificationScreen(
          siteKey: _captchaSiteKey,
          resetVersion: _captchaResetVersion,
          onToken: _onCaptchaToken,
          onError: _onCaptchaError,
        ),
      ),
    );
  }

  Widget _captchaPanel(BuildContext context) {
    final theme = Theme.of(context);
    final borderColor = theme.colorScheme.outlineVariant;
    final content = _captchaConfigLoading
        ? const Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text('Preparing the security check…')),
            ],
          )
        : _captchaConfigError != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Could not load login security settings.'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _loadCaptchaConfig,
                  child: const Text('Retry'),
                ),
              ),
            ],
          )
        : !_captchaEnabled
        ? const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Human verification is not configured on this server. '
                  'Login rate limits and lockouts remain active.',
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_user_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Security verification',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_captchaToken != null)
                Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: context.appPalette.success,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const Text('Verification complete'),
                  ],
                )
              else
                Text(
                  'Complete the security check before signing in.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (_captchaError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _captchaError!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _captchaToken == null ? _openSecurityCheck : null,
                  icon: Icon(
                    _captchaToken == null
                        ? Icons.open_in_new
                        : Icons.check_circle_outline,
                  ),
                  label: Text(
                    _captchaToken != null
                        ? 'Verified'
                        : _captchaError != null
                        ? 'Retry security check'
                        : 'Open security check',
                  ),
                ),
              ),
            ],
          );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: content,
    );
  }

  Future<void> _submit() async {
    if (!await _validateAndReveal(_formKey)) return;
    if (_captchaConfigLoading) {
      setState(() => _error = 'Please wait for the security check to load.');
      return;
    }
    if (_captchaConfigError != null) {
      setState(() {
        _error = 'Retry loading the login security settings before signing in.';
      });
      return;
    }
    if (_captchaEnabled && _captchaToken == null) {
      setState(() => _error = 'Please complete the security verification.');
      await _openSecurityCheck();
      return;
    }
    setState(() {
      _error = null;
      _errorCode = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .login(
            email: _email.text,
            password: _password.text,
            remember: _remember,
            captchaToken: _captchaToken,
          );
    } on ApiFailure catch (error) {
      setState(() {
        _error = error.message;
        _errorCode = error.code;
      });
    } on FormatException catch (error) {
      setState(() {
        _error = error.message;
        _errorCode = null;
      });
    } finally {
      if (mounted && _captchaEnabled) {
        setState(() {
          _captchaToken = null;
          _captchaResetVersion++;
        });
      }
    }
  }

  void _openEmailVerification() {
    final email = _email.text.trim();
    if (email.isEmpty) return;
    context.go('/verify-email?email=${Uri.encodeQueryComponent(email)}');
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return _AuthLayout(
      title: 'Welcome back',
      description: 'Sign in with the email and password you registered with.',
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          const Text('New to TutorMatch?'),
          TextButton(
            onPressed: () => context.go('/signup'),
            child: const Text('Create account'),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (auth.startupError != null) _InlineError(auth.startupError!),
            if (_error != null) ...[
              _InlineError(_error!),
              if (_errorCode == 'EMAIL_NOT_VERIFIED')
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _openEmailVerification,
                    child: const Text('Verify email'),
                  ),
                ),
            ],
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'example@gmail.com',
              ),
              validator: _requiredValidator,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: !_showPassword,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  icon: _PasswordVisibilityIcon(visible: _showPassword),
                ),
              ),
              validator: _requiredValidator,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            _captchaPanel(context),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _remember,
                      onChanged: (value) =>
                          setState(() => _remember = value ?? false),
                    ),
                    const Flexible(child: Text('Keep me signed in')),
                  ],
                ),
                TextButton(
                  onPressed: () => context.go('/forgot-password'),
                  child: const Text('Forgot password?'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: BusyButton(
                  label: 'Log in',
                  busy: auth.busy,
                  onPressed: _submit,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({this.initialRole = 'student', super.key});

  final String initialRole;

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _accountKey = GlobalKey<FormState>();
  final _aboutKey = GlobalKey<FormState>();
  final _recoveryKey = GlobalKey<FormState>();

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  final _birthdate = TextEditingController();
  final _bio = TextEditingController();
  final _phone = TextEditingController();
  final _answer1 = TextEditingController();
  final _answer2 = TextEditingController();
  final _answer3 = TextEditingController();

  int _step = 0;
  int _stepDirection = 1;
  late String _role;
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  String _gender = 'prefer_not_to_say';
  String _day = 'tue';
  String? _barangay;
  String _question1 = 'childhood_street';
  String _question2 = 'first_pet';
  String _question3 = 'mother_maiden';
  bool _terms = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _role = widget.initialRole == 'tutor' ? 'tutor' : 'student';
  }

  @override
  void dispose() {
    for (final controller in [
      _email,
      _password,
      _confirm,
      _first,
      _middle,
      _last,
      _birthdate,
      _bio,
      _phone,
      _answer1,
      _answer2,
      _answer3,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _next() async {
    final form = switch (_step) {
      0 => _accountKey,
      1 => _aboutKey,
      _ => _recoveryKey,
    };
    if (!await _validateAndReveal(form)) return;
    if (_step == 0 && !_terms) {
      setState(() => _error = 'Please accept the terms to continue.');
      return;
    }
    if (_step == 2) {
      _createAccount();
    } else {
      setState(() {
        _error = null;
        _stepDirection = 1;
        _step++;
      });
    }
  }

  Future<void> _createAccount() async {
    if (_question1 == _question2 ||
        _question1 == _question3 ||
        _question2 == _question3) {
      setState(() => _error = 'Choose 3 different recovery questions.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/auth/register',
            data: {
              'role': _role,
              'firstName': _first.text.trim(),
              'middleName': _middle.text.trim(),
              'lastName': _last.text.trim(),
              'email': _email.text.trim(),
              'password': _password.text,
              'confirmPassword': _confirm.text,
              'terms': true,
              'birthdate': _birthdate.text.trim(),
              'gender': _gender,
              'phone': _phone.text.trim(),
              'barangay': _barangay,
              'city': cabadbaranCity,
              'bio': _bio.text.trim(),
              'availability': [
                {'day': _day, 'start': '18:00', 'end': '20:00'},
              ],
              'securityQuestions': [
                {'key': _question1, 'answer': _answer1.text},
                {'key': _question2, 'answer': _answer2.text},
                {'key': _question3, 'answer': _answer3.text},
              ],
            },
          );
      if (mounted) {
        context.go(
          '/verify-email?email=${Uri.encodeQueryComponent(_email.text.trim())}',
        );
      }
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      0 => 'Your account',
      1 => 'About you',
      _ => 'Account recovery',
    };
    final description = switch (_step) {
      0 =>
        'Choose Student to find a tutor or Tutor to offer lessons, then '
            'create your login.',
      1 =>
        'Add details about you, your location, and availability so people '
            'can find a good match.',
      _ =>
        'Choose three different recovery questions to help protect your '
            'account.',
    };

    return Scaffold(
      backgroundColor: context.appPalette.cream,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              context.appPalette.creamSoft,
              context.appPalette.cream,
              context.appPalette.creamSoft,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow = constraints.maxWidth < 420;
                        if (narrow) {
                          final brandWidth = (constraints.maxWidth - 104)
                              .clamp(0.0, constraints.maxWidth)
                              .toDouble();
                          return Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: brandWidth,
                                ),
                                child: const _BrandMark(),
                              ),
                              const ThemeModeToggleButton(compact: true),
                              IconButton(
                                onPressed: () => context.go('/'),
                                tooltip: 'Back to home',
                                icon: const Icon(Icons.home_outlined),
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            const _BrandMark(),
                            const Spacer(),
                            const ThemeModeToggleButton(compact: true),
                            const SizedBox(width: 8),
                            _AuthBackButton(
                              label: 'Back to home',
                              onPressed: () => context.go('/'),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CREATE YOUR ACCOUNT',
                            style: TextStyle(
                              color: AppColors.orange,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Create your account in 3 steps.',
                            style: Theme.of(context).textTheme.headlineLarge
                                ?.copyWith(
                                  fontFamily: 'InstrumentSerif',
                                  fontSize:
                                      MediaQuery.sizeOf(context).width < 600
                                      ? 36
                                      : 52,
                                  height: 1,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: -0.5,
                                ),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: Text(
                              'Choose Student to find a tutor or Tutor to '
                              'offer lessons. Complete the three steps, then '
                              'verify your email to activate your account. '
                              'You can customize your profile afterward.',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: context.appPalette.muted,
                                    fontSize: 14,
                                    height: 1.65,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 28),
                          _SignupProgress(step: _step),
                          const SizedBox(height: 18),
                          Card(
                            color: context.appPalette.card,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                              side: BorderSide(
                                color: context.appPalette.creamBorder,
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(
                                MediaQuery.sizeOf(context).width < 600
                                    ? 20
                                    : 32,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 280,
                                        ),
                                        width: 52,
                                        height: 52,
                                        decoration: BoxDecoration(
                                          color: AppColors.orange.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            17,
                                          ),
                                        ),
                                        child: Icon(
                                          switch (_step) {
                                            0 => Icons.person_add_alt_1_rounded,
                                            1 => Icons.auto_awesome_rounded,
                                            _ => Icons.shield_outlined,
                                          },
                                          color: AppColors.orange,
                                          size: 24,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'STEP ${_step + 1} OF 3',
                                              style: const TextStyle(
                                                color: AppColors.orange,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 1.6,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              title,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .headlineMedium
                                                  ?.copyWith(
                                                    fontFamily:
                                                        'InstrumentSerif',
                                                    fontSize:
                                                        MediaQuery.sizeOf(
                                                              context,
                                                            ).width <
                                                            600
                                                        ? 30
                                                        : 36,
                                                    fontWeight: FontWeight.w400,
                                                    letterSpacing: 0,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    description,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(fontSize: 13),
                                  ),
                                  const SizedBox(height: 24),
                                  if (_error != null) _InlineError(_error!),
                                  AnimatedSize(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 320),
                                    curve: Curves.easeInOutCubic,
                                    alignment: Alignment.topCenter,
                                    child: AnimatedSwitcher(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 320),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, animation) {
                                        final start = _stepDirection > 0
                                            ? const Offset(0.035, 0)
                                            : const Offset(-0.035, 0);
                                        return FadeTransition(
                                          opacity: animation,
                                          child: SlideTransition(
                                            position: Tween<Offset>(
                                              begin: start,
                                              end: Offset.zero,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        );
                                      },
                                      child: KeyedSubtree(
                                        key: ValueKey(_step),
                                        child: switch (_step) {
                                          0 => _accountForm(),
                                          1 => _aboutForm(),
                                          _ => _recoveryForm(),
                                        },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  const Divider(),
                                  const SizedBox(height: 14),
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final backButton = _step > 0
                                          ? _AuthBackButton(
                                              label: 'Back',
                                              compact: true,
                                              onPressed: _busy
                                                  ? null
                                                  : () => setState(() {
                                                      _error = null;
                                                      _stepDirection = -1;
                                                      _step--;
                                                    }),
                                            )
                                          : const SizedBox.shrink();
                                      final continueButton = BusyButton(
                                        label: _step == 2
                                            ? 'Create account'
                                            : 'Continue',
                                        busy: _busy,
                                        onPressed: _next,
                                      );
                                      if (constraints.maxWidth < 420) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            if (_step > 0) ...[
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: backButton,
                                              ),
                                              const SizedBox(height: 10),
                                            ],
                                            continueButton,
                                          ],
                                        );
                                      }
                                      return Row(
                                        children: [
                                          backButton,
                                          const Spacer(),
                                          SizedBox(
                                            width: 190,
                                            child: continueButton,
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Center(
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              children: [
                                Text(
                                  'Already have an account?',
                                  style: TextStyle(
                                    color: context.appPalette.muted,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => context.go('/login'),
                                  child: const Text('Sign in'),
                                ),
                              ],
                            ),
                          ),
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

  Widget _responsiveFields(List<Widget> fields) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      if (constraints.maxWidth < 620) {
        return Column(
          children: [
            for (var index = 0; index < fields.length; index++) ...[
              if (index > 0) const SizedBox(height: gap),
              fields[index],
            ],
          ],
        );
      }
      final width =
          (constraints.maxWidth - gap * (fields.length - 1)) / fields.length;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final field in fields) SizedBox(width: width, child: field),
        ],
      );
    },
  );

  Widget _accountForm() => Form(
    key: _accountKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('I am joining as a'),
        LayoutBuilder(
          builder: (context, constraints) {
            final studentCard = _SignupRoleCard(
              selected: _role == 'student',
              icon: Icons.school_outlined,
              title: 'Student',
              description: 'Find a tutor',
              onTap: () => setState(() => _role = 'student'),
            );
            final tutorCard = _SignupRoleCard(
              selected: _role == 'tutor',
              icon: Icons.menu_book_outlined,
              title: 'Tutor',
              description: 'Find students',
              onTap: () => setState(() => _role = 'tutor'),
            );
            final stacked = constraints.maxWidth < 320;
            return Flex(
              direction: stacked ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.center,
              children: [
                if (stacked) studentCard else Expanded(child: studentCard),
                SizedBox(height: stacked ? 10 : 0, width: stacked ? 0 : 12),
                if (stacked) tutorCard else Expanded(child: tutorCard),
              ],
            );
          },
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Your role is fixed after registration.',
            style: TextStyle(
              color: AppColors.orange,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 18),
        _responsiveFields([
          TextFormField(
            controller: _first,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'First name'),
            validator: (value) => _nameValidator(value, isRequired: true),
          ),
          TextFormField(
            controller: _middle,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Middle name (optional)',
            ),
            validator: _nameValidator,
          ),
          TextFormField(
            controller: _last,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Last name'),
            validator: (value) => _nameValidator(value, isRequired: true),
          ),
        ]),
        const SizedBox(height: 14),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            hintText: 'example@gmail.com',
          ),
          validator: _requiredValidator,
        ),
        const SizedBox(height: 12),
        _responsiveFields([
          TextFormField(
            controller: _password,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: _PasswordVisibilityIcon(visible: _showPassword),
              ),
            ),
            onChanged: (_) => setState(() {}),
            validator: (value) {
              if (value == null || value.length < 8) {
                return 'Use at least 8 characters.';
              }
              if (!RegExp(r'[A-Za-z]').hasMatch(value) ||
                  !RegExp(r'\d').hasMatch(value)) {
                return 'Include at least one letter and one number.';
              }
              return null;
            },
          ),
          TextFormField(
            controller: _confirm,
            obscureText: !_showConfirmPassword,
            decoration: InputDecoration(
              labelText: 'Confirm password',
              suffixIcon: IconButton(
                tooltip: _showConfirmPassword
                    ? 'Hide password'
                    : 'Show password',
                onPressed: () => setState(
                  () => _showConfirmPassword = !_showConfirmPassword,
                ),
                icon: _PasswordVisibilityIcon(visible: _showConfirmPassword),
              ),
            ),
            validator: (value) =>
                value != _password.text ? "Passwords don't match." : null,
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _PasswordStrengthMeter(password: _password.text),
        ),
        const SizedBox(height: 10),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _terms,
          onChanged: (value) => setState(() {
            _terms = value ?? false;
            _error = null;
          }),
          title: const Text('I agree to the terms and privacy policy'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      ],
    ),
  );

  Widget _aboutForm() => Form(
    key: _aboutKey,
    child: Column(
      children: [
        _responsiveFields([
          TextFormField(
            controller: _birthdate,
            readOnly: true,
            decoration: const InputDecoration(
              labelText: 'Birthdate',
              suffixIcon: Icon(Icons.calendar_today_outlined),
            ),
            validator: _requiredValidator,
            onTap: _pickBirthdate,
          ),
          DropdownButtonFormField<String>(
            initialValue: _gender,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Gender (optional)'),
            items: const [
              DropdownMenuItem(value: 'female', child: Text('Female')),
              DropdownMenuItem(value: 'male', child: Text('Male')),
              DropdownMenuItem(value: 'other', child: Text('Other')),
              DropdownMenuItem(
                value: 'prefer_not_to_say',
                child: Text('Prefer not to say'),
              ),
            ],
            onChanged: (value) => setState(() => _gender = value ?? _gender),
          ),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone (optional)'),
          ),
        ]),
        const SizedBox(height: 12),
        TextFormField(
          controller: _bio,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'A little about you',
            hintText: 'At least 10 characters',
          ),
          validator: (value) => (value?.trim().length ?? 0) < 10
              ? 'Write at least 10 characters.'
              : null,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _barangay,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Barangay'),
          items: [
            for (final barangay in cabadbaranBarangays)
              DropdownMenuItem(value: barangay, child: Text(barangay)),
          ],
          validator: (value) =>
              value == null ? 'Choose a barangay in Cabadbaran City.' : null,
          onChanged: (value) => setState(() => _barangay = value),
        ),
        const SizedBox(height: 10),
        InputDecorator(
          decoration: const InputDecoration(labelText: 'City / province'),
          child: Text('$cabadbaranCity, $cabadbaranProvince'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _day,
          decoration: const InputDecoration(labelText: 'One available day'),
          items: const [
            DropdownMenuItem(value: 'mon', child: Text('Monday')),
            DropdownMenuItem(value: 'tue', child: Text('Tuesday')),
            DropdownMenuItem(value: 'wed', child: Text('Wednesday')),
            DropdownMenuItem(value: 'thu', child: Text('Thursday')),
            DropdownMenuItem(value: 'fri', child: Text('Friday')),
            DropdownMenuItem(value: 'sat', child: Text('Saturday')),
            DropdownMenuItem(value: 'sun', child: Text('Sunday')),
          ],
          onChanged: (value) => setState(() => _day = value ?? _day),
        ),
      ],
    ),
  );

  Widget _recoveryForm() => Form(
    key: _recoveryKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Choose three different questions. Your answers help protect your account.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        Card(
          color: context.appPalette.cream,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _RecoveryQuestionField(
              label: 'Question 1',
              value: _question1,
              usedQuestions: {_question2, _question3},
              onChanged: (value) => setState(() => _question1 = value),
              answer: _answer1,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: context.appPalette.cream,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _RecoveryQuestionField(
              label: 'Question 2',
              value: _question2,
              usedQuestions: {_question1, _question3},
              onChanged: (value) => setState(() => _question2 = value),
              answer: _answer2,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: context.appPalette.cream,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _RecoveryQuestionField(
              label: 'Question 3',
              value: _question3,
              usedQuestions: {_question1, _question2},
              onChanged: (value) => setState(() => _question3 = value),
              answer: _answer3,
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _pickBirthdate() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (selected == null) return;
    _birthdate.text =
        '${selected.year.toString().padLeft(4, '0')}-'
        '${selected.month.toString().padLeft(2, '0')}-'
        '${selected.day.toString().padLeft(2, '0')}';
  }
}

class _SignupProgress extends StatelessWidget {
  const _SignupProgress({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    const labels = ['Account', 'About you', 'Recovery'];
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Container(
            height: 6,
            color: context.appPalette.creamBorder,
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              widthFactor: (step + 1) / 3,
              child: const ColoredBox(color: AppColors.orange),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (var index = 0; index < labels.length; index++)
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 25,
                      height: 25,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: index < step
                            ? context.appPalette.ink
                            : index == step
                            ? AppColors.orange
                            : context.appPalette.creamSoft,
                        border: Border.all(
                          color: index <= step
                              ? (index < step
                                    ? context.appPalette.ink
                                    : AppColors.orange)
                              : context.appPalette.creamBorder,
                        ),
                      ),
                      child: Text(
                        index < step ? '✓' : '${index + 1}',
                        style: TextStyle(
                          color: index < step
                              ? context.appPalette.cream
                              : index == step
                              ? Colors.white
                              : context.appPalette.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        labels[index],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: index == step
                              ? context.appPalette.ink
                              : context.appPalette.muted,
                          fontSize: 12,
                          fontWeight: index == step
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SignupRoleCard extends StatelessWidget {
  const _SignupRoleCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(minHeight: 122),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? context.appPalette.card : context.appPalette.cream,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.orange : context.appPalette.creamBorder,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppColors.orange.withValues(alpha: 0.1),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: context.appPalette.creamSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 18, color: AppColors.orange),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                color: context.appPalette.ink,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              description,
              style: TextStyle(color: context.appPalette.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    ),
  );
}

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({required this.email, super.key});

  final String email;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _otp = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .verifyEmail(email: widget.email, otp: _otp.text);
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _error = null;
      _message = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .post('/api/auth/resend-otp', data: {'email': widget.email});
      setState(
        () => _message =
            response['message']?.toString() ??
            'If the account needs verification, a new code will be sent.',
      );
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      title: 'Check your email',
      description: 'Enter the 6-digit code sent to ${widget.email}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) _InlineError(_error!),
          if (_message != null)
            Text(
              _message!,
              style: TextStyle(color: context.appPalette.success),
            ),
          TextField(
            controller: _otp,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 8,
            ),
            decoration: const InputDecoration(labelText: 'Verification code'),
          ),
          const SizedBox(height: 10),
          BusyButton(label: 'Verify email', busy: _busy, onPressed: _verify),
          TextButton(
            onPressed: _busy ? null : _resend,
            child: const Text('Resend code'),
          ),
        ],
      ),
    );
  }
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .post(
            '/api/auth/forgot-password',
            data: {'email': _email.text.trim()},
          );
      setState(
        () => _message =
            response['message']?.toString() ??
            'If the account exists, reset instructions have been sent.',
      );
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      title: 'Reset your password',
      description: 'Request a reset link, then enter its token and your recovery answers.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) _InlineError(_error!),
          if (_message != null)
            Text(
              _message!,
              style: TextStyle(color: context.appPalette.success),
            ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email',
              hintText: 'example@gmail.com',
            ),
          ),
          const SizedBox(height: 16),
          BusyButton(label: 'Send reset link', busy: _busy, onPressed: _submit),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => context.go('/reset-password'),
            child: const Text('I have a reset token'),
          ),
        ],
      ),
    );
  }
}

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({this.initialToken = '', super.key});

  final String initialToken;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _token = TextEditingController();
  final _password = TextEditingController();
  final _answerControllers = List.generate(3, (_) => TextEditingController());
  List<Map<String, dynamic>> _questions = const [];
  bool _showPassword = false;
  bool _loadingQuestions = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _token.text = widget.initialToken;
    if (widget.initialToken.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadQuestions());
    }
  }

  @override
  void dispose() {
    _token.dispose();
    _password.dispose();
    for (final controller in _answerControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadQuestions() async {
    setState(() {
      _loadingQuestions = true;
      _error = null;
      _questions = const [];
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/api/auth/reset-context',
            queryParameters: {'token': _token.text.trim()},
          );
      final raw = response['questions'];
      if (response['required'] == true && raw is List) {
        setState(() {
          _questions = [
            for (final item in raw)
              if (item is Map)
                {
                  for (final entry in item.entries)
                    entry.key.toString(): entry.value,
                },
          ];
        });
      } else {
        setState(() => _error = 'That reset token is invalid or has expired.');
      }
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loadingQuestions = false);
    }
  }

  Future<void> _submit() async {
    if (_questions.length != 3) {
      setState(() => _error = 'Load a valid reset token first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/api/auth/reset-password',
            data: {
              'token': _token.text.trim(),
              'password': _password.text,
              'answers': [
                for (var index = 0; index < _questions.length; index++)
                  {
                    'key': _questions[index]['key'],
                    'answer': _answerControllers[index].text,
                  },
              ],
            },
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password updated. Please sign in.')),
        );
        context.go('/login');
      }
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      title: 'Choose a new password',
      description: 'Enter your reset token and answer your recovery questions.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) _InlineError(_error!),
          TextField(
            controller: _token,
            decoration: const InputDecoration(labelText: 'Reset token'),
            onSubmitted: (_) => _loadQuestions(),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _loadingQuestions ? null : _loadQuestions,
            child: _loadingQuestions
                ? const Text('Loading questions…')
                : const Text('Load recovery questions'),
          ),
          const SizedBox(height: 12),
          if (_questions.isNotEmpty) ...[
            for (var index = 0; index < _questions.length; index++) ...[
              Text(
                _questions[index]['text']?.toString() ?? 'Recovery answer',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _answerControllers[index],
                decoration: const InputDecoration(labelText: 'Your answer'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _password,
              obscureText: !_showPassword,
              decoration: InputDecoration(
                labelText: 'New password',
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  icon: _PasswordVisibilityIcon(visible: _showPassword),
                ),
              ),
            ),
            const SizedBox(height: 16),
            BusyButton(
              label: 'Update password',
              busy: _busy,
              onPressed: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

class _PasswordVisibilityIcon extends StatelessWidget {
  const _PasswordVisibilityIcon({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: Icon(
        visible ? Icons.visibility_off : Icons.visibility,
        key: ValueKey(visible),
      ),
    );
  }
}

class _AuthBackButton extends StatelessWidget {
  const _AuthBackButton({
    required this.label,
    required this.onPressed,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 30.0 : 32.0;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: context.appPalette.ink,
        backgroundColor: context.appPalette.card.withValues(alpha: 0.88),
        side: BorderSide(color: context.appPalette.creamBorder),
        minimumSize: Size(0, compact ? 40 : 44),
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: AppColors.orange.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.arrow_back_rounded,
              size: 17,
              color: AppColors.orange,
            ),
          ),
          const SizedBox(width: 9),
          Text(label),
        ],
      ),
    );
  }
}

class _AuthLayout extends StatelessWidget {
  const _AuthLayout({
    required this.title,
    required this.description,
    required this.child,
    this.footer,
  });

  final String title;
  final String description;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appPalette.cream,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              context.appPalette.creamSoft,
              context.appPalette.cream,
              context.appPalette.creamSoft,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              return Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 28 : 18,
                      10,
                      wide ? 28 : 18,
                      0,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 920),
                        child: Align(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 920),
                            child: Row(
                              children: [
                                _AuthBackButton(
                                  label: 'Back',
                                  onPressed: () => context.canPop()
                                      ? context.pop()
                                      : context.go('/'),
                                ),
                                const Spacer(),
                                const ThemeModeToggleButton(compact: true),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, scrollConstraints) {
                        final horizontalPadding = wide ? 28.0 : 18.0;
                        final minContentHeight =
                            (scrollConstraints.maxHeight - 36)
                                .clamp(0.0, double.infinity)
                                .toDouble();
                        return SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontalPadding,
                              12,
                              horizontalPadding,
                              24,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: minContentHeight,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: wide ? 920 : 560,
                                  ),
                                  child: Card(
                                    color: context.appPalette.card,
                                    clipBehavior: Clip.antiAlias,
                                    child: Padding(
                                      padding: EdgeInsets.all(wide ? 34 : 22),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          const _BrandMark(),
                                          const SizedBox(height: 24),
                                          Text(
                                            title,
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineMedium
                                                ?.copyWith(
                                                  fontFamily: 'InstrumentSerif',
                                                  fontSize: wide ? 42 : 34,
                                                  fontWeight: FontWeight.w400,
                                                  height: 1.02,
                                                ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            description,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                          const SizedBox(height: 22),
                                          child,
                                          if (footer != null) ...[
                                            const SizedBox(height: 14),
                                            footer!,
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: context.appPalette.ink,
          fontFamily: 'InstrumentSerif',
          fontSize: 25,
        ),
        children: [
          TextSpan(text: 'TutorMatch '),
          TextSpan(
            text: 'A.I.',
            style: TextStyle(
              color: AppColors.orange,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appPalette.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.appPalette.error.withValues(alpha: 0.25),
        ),
      ),
      child: Text(message, style: TextStyle(color: context.appPalette.error)),
    );
  }
}

class _RecoveryQuestionField extends StatelessWidget {
  const _RecoveryQuestionField({
    required this.label,
    required this.value,
    required this.usedQuestions,
    required this.onChanged,
    required this.answer,
  });

  final String label;
  final String value;
  final Set<String> usedQuestions;
  final ValueChanged<String> onChanged;
  final TextEditingController answer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final question in _questionBank)
              DropdownMenuItem(
                value: question['key'],
                enabled: !usedQuestions.contains(question['key']),
                child: Text(
                  usedQuestions.contains(question['key'])
                      ? '${question['text']} (Already used)'
                      : question['text']!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: usedQuestions.contains(question['key'])
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: answer,
          decoration: const InputDecoration(labelText: 'Your answer'),
          validator: (value) =>
              (value?.trim().length ?? 0) < 2 ? 'Enter your answer.' : null,
        ),
      ],
    );
  }
}

String? _requiredValidator(String? value) =>
    value == null || value.trim().isEmpty ? 'This field is required.' : null;

Future<bool> _validateAndReveal(GlobalKey<FormState> formKey) async {
  final invalidFields = formKey.currentState!.validateGranularly();
  if (invalidFields.isEmpty) return true;

  await Scrollable.ensureVisible(
    invalidFields.first.context,
    duration: const Duration(milliseconds: 250),
    alignment: 0.2,
  );
  return false;
}

class _PasswordStrengthMeter extends StatelessWidget {
  const _PasswordStrengthMeter({required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final checks = [
      password.length >= 8,
      password.length >= 12,
      RegExp(r'[a-z]').hasMatch(password),
      RegExp(r'[A-Z]').hasMatch(password),
      RegExp(r'\d').hasMatch(password),
      RegExp(r'[^A-Za-z0-9]').hasMatch(password),
    ];
    final score = checks.where((passed) => passed).length;
    final strength = switch (score) {
      <= 1 => 'Weak',
      <= 3 => 'Fair',
      <= 4 => 'Good',
      _ => 'Strong',
    };
    final suggestions = <String>[
      if (password.length < 12) 'use 12+ characters',
      if (!RegExp(r'[a-z]').hasMatch(password) ||
          !RegExp(r'[A-Z]').hasMatch(password))
        'mix uppercase and lowercase letters',
      if (!RegExp(r'[^A-Za-z0-9]').hasMatch(password))
        'add a special character',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(value: score / checks.length),
        const SizedBox(height: 5),
        Text(
          'Required: 8+ characters with at least one letter and one number.',
          style: TextStyle(color: context.appPalette.muted, fontSize: 11),
        ),
        Text(
          password.isEmpty
              ? 'Password strength: Not rated'
              : 'Password strength: $strength',
          style: TextStyle(color: context.appPalette.muted, fontSize: 11),
        ),
        Text(
          suggestions.isEmpty
              ? 'No optional suggestions; nice mix.'
              : 'Optional suggestions: ${suggestions.join(', ')}.',
          style: TextStyle(color: context.appPalette.muted, fontSize: 11),
        ),
      ],
    );
  }
}

String? _nameValidator(String? value, {bool isRequired = false}) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) {
    return isRequired ? 'This field is required.' : null;
  }
  if (RegExp(r'[0-9]').hasMatch(name)) {
    return 'Names cannot contain numbers.';
  }
  return null;
}
