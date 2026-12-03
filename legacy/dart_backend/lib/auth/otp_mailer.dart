import 'dart:io';

import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

abstract interface class OtpMailer {
  Future<bool> sendOtp({
    required String email,
    required String name,
    required String otp,
    required int expiresInMinutes,
  });

  Future<bool> sendPasswordReset({
    required String email,
    required String name,
    required String token,
    required int expiresInMinutes,
  });
}

class EnvironmentOtpMailer implements OtpMailer {
  EnvironmentOtpMailer({
    required Map<String, String> environment,
    required Directory backendDirectory,
  }) : _environment = environment,
       _outbox = File(
         '${backendDirectory.path}${Platform.pathSeparator}outbox.log',
       );

  final Map<String, String> _environment;
  final File _outbox;

  @override
  Future<bool> sendOtp({
    required String email,
    required String name,
    required String otp,
    required int expiresInMinutes,
  }) async {
    final body =
        'Hi $name,\n\n'
        'Your TutorMatch verification code is:\n\n'
        '    $otp\n\n'
        'This code is valid for $expiresInMinutes minutes and can be used once.\n'
        'If you did not create a TutorMatch account, you can ignore this email.';
    final subject = 'Your TutorMatch verification code';

    if (_environment['MAIL_DEV_MODE']?.toLowerCase() != 'false') {
      await _deliver(email, subject, body);
      return true;
    }

    return _sendSmtpOrOutbox(email, subject, body);
  }

  @override
  Future<bool> sendPasswordReset({
    required String email,
    required String name,
    required String token,
    required int expiresInMinutes,
  }) async {
    final subject = 'TutorMatch: reset your password';
    final body =
        'Hi $name,\n\n'
        'Use this single-use reset token to choose a new password:\n\n'
        '    $token\n\n'
        'It expires in $expiresInMinutes minutes. If you did not request this, '
        'ignore this message; your password is unchanged.';
    if (_environment['MAIL_DEV_MODE']?.toLowerCase() != 'false') {
      await _deliver(email, subject, body);
      return true;
    }
    return _sendSmtpOrOutbox(email, subject, body);
  }

  Future<bool> _sendSmtpOrOutbox(
    String email,
    String subject,
    String body,
  ) async {
    try {
      final username = _environment['MAIL_USERNAME']?.trim() ?? '';
      final password = _environment['MAIL_PASSWORD']?.trim() ?? '';
      if (username.isEmpty || password.isEmpty) {
        throw StateError(
          'SMTP is enabled but MAIL_USERNAME or MAIL_PASSWORD is empty.',
        );
      }

      final message = Message()
        ..from = Address(
          username,
          _environment['MAIL_SENDER_NAME']?.trim().isNotEmpty == true
              ? _environment['MAIL_SENDER_NAME']!.trim()
              : 'TutorMatch',
        )
        ..recipients.add(email)
        ..subject = subject
        ..text = body;
      final port = int.tryParse(_environment['MAIL_PORT'] ?? '') ?? 587;
      final server = SmtpServer(
        _environment['MAIL_SERVER']?.trim().isNotEmpty == true
            ? _environment['MAIL_SERVER']!.trim()
            : 'smtp.gmail.com',
        port: port,
        ssl: _environment['MAIL_USE_SSL']?.toLowerCase() == 'true',
        username: username,
        password: password,
      );
      await send(message, server, timeout: const Duration(seconds: 20));
      return true;
    } on Exception catch (error) {
      stderr.writeln('[mailer] SMTP delivery failed: $error');
      stderr.writeln('[mailer] Writing verification message to outbox.log.');
      await _deliver(email, subject, body);
      return false;
    }
  }

  Future<void> _deliver(String email, String subject, String body) =>
      _writeOutbox(email, subject, body);

  Future<void> _writeOutbox(String email, String subject, String body) async {
    final timestamp = DateTime.now().toUtc().toIso8601String();
    final block =
        '\n${'=' * 70}\n'
        '[$timestamp] TO: $email\n'
        'SUBJECT: $subject\n'
        '${'-' * 70}\n'
        '$body\n'
        '${'=' * 70}\n';
    stdout.write(block);
    await _outbox.writeAsString(block, mode: FileMode.append, flush: true);
  }
}

class DeterministicOtpMailer implements OtpMailer {
  final List<String> deliveredOtps = [];
  final List<String> resetTokens = [];

  @override
  Future<bool> sendOtp({
    required String email,
    required String name,
    required String otp,
    required int expiresInMinutes,
  }) async {
    deliveredOtps.add(otp);
    return true;
  }

  @override
  Future<bool> sendPasswordReset({
    required String email,
    required String name,
    required String token,
    required int expiresInMinutes,
  }) async {
    resetTokens.add(token);
    return true;
  }
}
