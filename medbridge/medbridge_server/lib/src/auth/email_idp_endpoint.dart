import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';

import 'demo_login.dart';

/// By extending [EmailOtpIdpBaseEndpoint], the email identity provider
/// endpoints, including the passwordless sign-in with one-time passwords, are
/// made available on the server and enable the corresponding sign-in widget on
/// the client.
///
/// In demo-login mode ([DemoLogin]) only `@medbridge.test` addresses may
/// start a sign-in, registration or password reset.
class EmailIdpEndpoint extends EmailOtpIdpBaseEndpoint {
  void _checkDemo(Session session, String email) {
    if (session.serverpod.runMode == ServerpodRunMode.development ||
        session.serverpod.runMode == ServerpodRunMode.test) {
      return;
    }
    if (DemoLogin.code != null && !DemoLogin.allows(email)) {
      throw EmailAccountRequestException(
        reason: EmailAccountRequestExceptionReason.policyViolation,
      );
    }
  }

  @override
  Future<UuidValue> startOtpLogin(
    Session session, {
    required String email,
  }) {
    _checkDemo(session, email);
    return super.startOtpLogin(session, email: email);
  }

  @override
  Future<UuidValue> startRegistration(
    Session session, {
    required String email,
  }) {
    _checkDemo(session, email);
    return super.startRegistration(session, email: email);
  }

  @override
  Future<UuidValue> startPasswordReset(
    Session session, {
    required String email,
  }) {
    _checkDemo(session, email);
    return super.startPasswordReset(session, email: email);
  }
}
