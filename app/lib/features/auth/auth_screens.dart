import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';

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

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _BrandMark(),
                const SizedBox(height: 52),
                Text(
                  'Learn better,\ntogether.',
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontSize: 43, height: 1.04),
                ),
                const SizedBox(height: 18),
                Text(
                  'Find a tutor who fits your goals, schedule, and learning style.',
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: AppColors.muted, height: 1.55),
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: () => context.go('/signup'),
                  child: const Text('Create an account'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => context.go('/login'),
                  child: const Text('I already have an account'),
                ),
                const SizedBox(height: 22),
                Text(
                  'A safe, supportive space for students and tutors.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _error = null);
    try {
      await ref
          .read(authControllerProvider.notifier)
          .login(
            email: _email.text,
            password: _password.text,
            remember: _remember,
          );
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return _AuthLayout(
      title: 'Welcome back',
      description: 'Sign in to continue your learning journey.',
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.center,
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
            if (_error != null) _InlineError(_error!),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: 'Email'),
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
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  icon: Icon(
                    _showPassword ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
              validator: _requiredValidator,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Checkbox(
                  value: _remember,
                  onChanged: (value) =>
                      setState(() => _remember = value ?? false),
                ),
                const Text('Keep me signed in'),
                const Spacer(),
                TextButton(
                  onPressed: () => context.go('/forgot-password'),
                  child: const Text('Forgot password?'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            BusyButton(label: 'Sign in', busy: auth.busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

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
  final _barangay = TextEditingController();
  final _city = TextEditingController();
  final _phone = TextEditingController();
  final _answer1 = TextEditingController();
  final _answer2 = TextEditingController();
  final _answer3 = TextEditingController();

  int _step = 0;
  String _role = 'student';
  String _gender = 'prefer_not_to_say';
  String _day = 'tue';
  String _question1 = 'childhood_street';
  String _question2 = 'first_pet';
  String _question3 = 'mother_maiden';
  bool _terms = false;
  bool _busy = false;
  String? _error;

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
      _barangay,
      _city,
      _phone,
      _answer1,
      _answer2,
      _answer3,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _next() {
    final form = switch (_step) {
      0 => _accountKey,
      1 => _aboutKey,
      _ => _recoveryKey,
    };
    if (!form.currentState!.validate()) return;
    if (_step == 0 && !_terms) {
      setState(() => _error = 'Please accept the terms to continue.');
      return;
    }
    if (_step == 2) {
      _createAccount();
    } else {
      setState(() {
        _error = null;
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
              'barangay': _barangay.text.trim(),
              'city': _city.text.trim(),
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
    final stepTitle = switch (_step) {
      0 => 'Your account',
      1 => 'About you',
      _ => 'Account recovery',
    };
    return _AuthLayout(
      title: 'Create your account',
      description: 'Step ${_step + 1} of 3 · $stepTitle',
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Already have an account?'),
          TextButton(
            onPressed: () => context.go('/login'),
            child: const Text('Sign in'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(value: (_step + 1) / 3),
          const SizedBox(height: 20),
          if (_error != null) _InlineError(_error!),
          Expanded(
            child: SingleChildScrollView(
              child: switch (_step) {
                0 => _accountForm(),
                1 => _aboutForm(),
                _ => _recoveryForm(),
              },
            ),
          ),
          const SizedBox(height: 14),
          BusyButton(
            label: _step == 2 ? 'Create account' : 'Continue',
            busy: _busy,
            onPressed: _next,
          ),
          if (_step > 0) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step--),
              child: const Text('Back'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _accountForm() => Form(
    key: _accountKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('I am joining as a'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'student', label: Text('Student')),
            ButtonSegment(value: 'tutor', label: Text('Tutor')),
          ],
          selected: {_role},
          onSelectionChanged: (value) => setState(() => _role = value.first),
        ),
        const SizedBox(height: 18),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
          validator: _requiredValidator,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Password'),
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
        const SizedBox(height: 12),
        TextFormField(
          controller: _confirm,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Confirm password'),
          validator: (value) =>
              value != _password.text ? "Passwords don't match." : null,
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
        TextFormField(
          controller: _first,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'First name'),
          validator: _requiredValidator,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _middle,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Middle name (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _last,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Last name'),
          validator: _requiredValidator,
        ),
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _gender,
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
        const SizedBox(height: 12),
        TextFormField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Phone (optional)'),
        ),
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
        TextFormField(
          controller: _barangay,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Barangay'),
          validator: _requiredValidator,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _city,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'City or municipality'),
          validator: _requiredValidator,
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
        _RecoveryQuestionField(
          label: 'Question 1',
          value: _question1,
          onChanged: (value) => setState(() => _question1 = value),
          answer: _answer1,
        ),
        const SizedBox(height: 12),
        _RecoveryQuestionField(
          label: 'Question 2',
          value: _question2,
          onChanged: (value) => setState(() => _question2 = value),
          answer: _answer2,
        ),
        const SizedBox(height: 12),
        _RecoveryQuestionField(
          label: 'Question 3',
          value: _question3,
          onChanged: (value) => setState(() => _question3 = value),
          answer: _answer3,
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
            Text(_message!, style: const TextStyle(color: AppColors.success)),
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
            Text(_message!, style: const TextStyle(color: AppColors.success)),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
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
      child: ListView(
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
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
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
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _BrandMark(),
                        const SizedBox(height: 22),
                        Text(
                          title,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          description,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 24),
                        Expanded(child: child),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            footer ?? const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(
            color: AppColors.orange,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.auto_awesome, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          'TutorMatch',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 19),
        ),
      ],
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
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Text(message, style: const TextStyle(color: AppColors.error)),
    );
  }
}

class _RecoveryQuestionField extends StatelessWidget {
  const _RecoveryQuestionField({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.answer,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final TextEditingController answer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final question in _questionBank)
              DropdownMenuItem(
                value: question['key'],
                child: Text(
                  question['text']!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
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
