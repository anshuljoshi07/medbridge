import 'package:mailer/mailer.dart' as m;
import 'package:mailer/smtp_server.dart';
import 'package:serverpod/serverpod.dart';

/// Why a sign-in code is being sent; picks the email's wording.
enum CodePurpose {
  /// Passwordless sign-in (the app's normal path).
  signIn,

  /// Confirming a new account's email address.
  register,

  /// Resetting a password.
  passwordReset,
}

/// Sends one-time codes by email. The message holds only the code: no
/// name, no health information (A11).
abstract interface class CodeMailer {
  /// Emails [code] to [to].
  Future<void> send(String to, String code, CodePurpose purpose);
}

/// The email text for [code]. Pure; shared by every mailer and tested.
({String subject, String body}) codeEmail(String code, CodePurpose purpose) {
  final what = switch (purpose) {
    CodePurpose.signIn => 'sign-in code',
    CodePurpose.register => 'code to confirm your email',
    CodePurpose.passwordReset => 'password reset code',
  };
  return (
    subject: 'Your MedBridge $what',
    body:
        'Your MedBridge $what is: $code\n\n'
        'It works for a few minutes. If you did not ask for it, you can '
        'ignore this email.\n\n'
        'MedBridge will never ask you for this code by phone.',
  );
}

/// SMTP settings read from the server passwords (`config/passwords.yaml` or
/// `SERVERPOD_PASSWORD_smtp…` environment variables). Never in git.
class SmtpSettings {
  /// Creates settings.
  const SmtpSettings({
    required this.host,
    required this.port,
    required this.username,
    required this.password,
    required this.from,
    this.ssl = false,
  });

  /// Password keys.
  static const keys = (
    host: 'smtpHost',
    port: 'smtpPort',
    username: 'smtpUsername',
    password: 'smtpPassword',
    from: 'smtpFrom',
    ssl: 'smtpSsl',
  );

  /// The settings in [passwords], or `null` unless host, username, password
  /// and sender are all present (half a configuration is treated as none).
  static SmtpSettings? fromPasswords(Map<String, String> passwords) {
    String? v(String k) {
      final s = passwords[k]?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    final host = v(keys.host);
    final user = v(keys.username);
    final pass = v(keys.password);
    final from = v(keys.from);
    if (host == null || user == null || pass == null || from == null) {
      return null;
    }
    return SmtpSettings(
      host: host,
      port: int.tryParse(v(keys.port) ?? '') ?? 587,
      username: user,
      password: pass,
      from: from,
      ssl: v(keys.ssl) == 'true',
    );
  }

  /// SMTP host.
  final String host;

  /// SMTP port (587 STARTTLS by default; 465 with [ssl]).
  final int port;

  /// SMTP user.
  final String username;

  /// SMTP password.
  final String password;

  /// Sender address, e.g. `no-reply@example.org` (shown as "MedBridge").
  final String from;

  /// Implicit TLS (port 465) instead of STARTTLS.
  final bool ssl;
}

/// Sends codes through an SMTP server (any provider: SES, Postmark,
/// a hospital relay…).
class SmtpCodeMailer implements CodeMailer {
  /// Creates a mailer for [settings].
  SmtpCodeMailer(this.settings);

  /// Connection settings.
  final SmtpSettings settings;

  @override
  Future<void> send(String to, String code, CodePurpose purpose) async {
    final mail = codeEmail(code, purpose);
    final server = SmtpServer(
      settings.host,
      port: settings.port,
      ssl: settings.ssl,
      username: settings.username,
      password: settings.password,
    );
    final message = m.Message()
      ..from = m.Address(settings.from, 'MedBridge')
      ..recipients.add(to)
      ..subject = mail.subject
      ..text = mail.body;
    await m.send(message, server);
  }
}

/// Logs a send failure without the address or the code.
void logMailFailure(Session session, Object error) => session.log(
  'Could not send a code email: ${error.runtimeType}',
  level: LogLevel.error,
);
