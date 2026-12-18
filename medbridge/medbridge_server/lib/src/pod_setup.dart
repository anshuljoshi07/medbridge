import 'dart:io';

import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';
import 'package:serverpod_auth_idp_server/providers/google.dart';

import 'auth/demo_login.dart';
import 'generated/serverpod.dart';
import 'services/code_mailer.dart';

/// The fixed one-time code accepted in development (synthetic data only).
/// Staging/production use it only in demo-login mode ([DemoLogin]).
const devLoginCode = '123456';

/// How sign-in codes are delivered.
enum EmailMode {
  /// Development/test: every account uses [devLoginCode]; nothing is sent.
  devCode,

  /// Hosted demo: one fixed code for `@medbridge.test` only ([DemoLogin]).
  demoCode,

  /// Real random codes emailed through the configured SMTP server.
  smtp,

  /// Real random codes emailed through Serverpod Cloud.
  serverpodCloud,
}

/// Picks the delivery mode. Pure, so the order is tested: dev code, then
/// demo code, then SMTP when fully configured, else Serverpod Cloud.
EmailMode emailModeFor({
  required bool isDev,
  required String? demoCode,
  required SmtpSettings? smtp,
}) {
  if (isDev) return EmailMode.devCode;
  if (demoCode != null) return EmailMode.demoCode;
  if (smtp != null) return EmailMode.smtp;
  return EmailMode.serverpodCloud;
}

/// Password key holding the Google OAuth client secret JSON. When present,
/// Google sign-in is offered (HUMAN: create the OAuth client, B0).
const googleSecretKey = 'googleClientSecret';

/// Builds the Serverpod instance with auth configured. Shared by the server,
/// the seed script and the admin CLI so they all see the same providers.
Serverpod createPod(List<String> args) {
  final pod = Serverpod(args);
  final isDev =
      pod.runMode == ServerpodRunMode.development ||
      pod.runMode == ServerpodRunMode.test;
  final demoCode = isDev ? null : DemoLogin.code;
  final smtp = SmtpSettings.fromPasswords({
    for (final k in [
      SmtpSettings.keys.host,
      SmtpSettings.keys.port,
      SmtpSettings.keys.username,
      SmtpSettings.keys.password,
      SmtpSettings.keys.from,
      SmtpSettings.keys.ssl,
    ])
      k: ?pod.getPassword(k),
  });
  final mode = emailModeFor(isDev: isDev, demoCode: demoCode, smtp: smtp);
  if (mode == EmailMode.demoCode) {
    stderr.writeln(
      'WARNING: demo-login mode is ON (${DemoLogin.envVar}). Every '
      '${DemoLogin.allowedDomain} account signs in with one fixed code. '
      'Synthetic data only.',
    );
  }
  final google = pod.getPassword(googleSecretKey);
  pod.initializeAuthServices(
    tokenManagerBuilders: [JwtConfigFromPasswords()],
    identityProviderBuilders: [
      // Email one-time passwords (F1).
      switch (mode) {
        EmailMode.devCode => _fixedCodeIdp(devLoginCode),
        EmailMode.demoCode => _fixedCodeIdp(demoCode!),
        EmailMode.smtp => _smtpIdp(SmtpCodeMailer(smtp!)),
        EmailMode.serverpodCloud => ServerpodCloudEmailIdpConfig(
          appDisplayName: 'MedBridge',
        ),
      },
      // Google sign-in, once its OAuth client secret is configured.
      if (google != null && google.trim().isNotEmpty)
        GoogleIdpConfigFromPasswords(),
    ],
  );
  return pod;
}

/// Every account uses [code]; nothing is emailed.
EmailIdpConfig _fixedCodeIdp(String code) => EmailIdpConfigFromPasswords(
  otpLoginVerificationCodeGenerator: () => code,
  otpLoginVerificationCodeAllowedAttempts: 10,
  maxOtpLoginAttempts: const RateLimit(
    timeframe: Duration(minutes: 1),
    maxAttempts: 100,
  ),
  sendOtpLoginVerificationCode:
      (
        session, {
        required email,
        required otpLoginRequestId,
        required verificationCode,
        required transaction,
      }) {
        session.log('Fixed login code issued for $email');
      },
);

/// Random codes, emailed by [mailer]. A failed send fails the request, so
/// the person sees an error instead of waiting for a code that never comes.
EmailIdpConfig _smtpIdp(CodeMailer mailer) {
  Future<void> deliver(
    Session session,
    String email,
    String code,
    CodePurpose purpose,
  ) async {
    try {
      await mailer.send(email, code, purpose);
    } on Exception catch (e) {
      logMailFailure(session, e);
      rethrow;
    }
  }

  return EmailIdpConfigFromPasswords(
    sendOtpLoginVerificationCode:
        (
          session, {
          required email,
          required otpLoginRequestId,
          required verificationCode,
          required transaction,
        }) => deliver(session, email, verificationCode, CodePurpose.signIn),
    sendRegistrationVerificationCode:
        (
          session, {
          required email,
          required accountRequestId,
          required verificationCode,
          required transaction,
        }) => deliver(session, email, verificationCode, CodePurpose.register),
    sendPasswordResetVerificationCode:
        (
          session, {
          required email,
          required passwordResetRequestId,
          required verificationCode,
          required transaction,
        }) => deliver(
          session,
          email,
          verificationCode,
          CodePurpose.passwordReset,
        ),
  );
}
