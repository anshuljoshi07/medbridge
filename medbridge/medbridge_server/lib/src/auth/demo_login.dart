import 'dart:io';

/// Hosted-demo sign-in (synthetic data only).
///
/// When the environment variable [envVar] holds a code of at least 6
/// characters, the server runs in demo-login mode:
/// - every one-time code is that fixed value (no email is sent), and
/// - only `@medbridge.test` addresses may start a sign-in, registration or
///   password reset, so the demo can never hold a real person's account.
///
/// Unset (the default) means real one-time codes, as before. Development and
/// test modes keep their own fixed code and are not restricted.
abstract final class DemoLogin {
  /// Environment variable that turns demo-login mode on.
  static const envVar = 'MEDBRIDGE_DEMO_LOGIN_CODE';

  /// The only email domain allowed in demo-login mode.
  static const allowedDomain = '@medbridge.test';

  /// Shortest accepted demo code.
  static const minCodeLength = 6;

  /// The demo code from [env], or `null` when demo mode is off (unset, blank
  /// or too short — a short code is refused rather than silently weakened).
  static String? codeFrom(Map<String, String> env) {
    final code = env[envVar]?.trim();
    if (code == null || code.length < minCodeLength) return null;
    return code;
  }

  /// The demo code for this process, or `null`.
  static String? get code => codeFrom(Platform.environment);

  /// Whether [email] may sign in while demo mode is on.
  static bool allows(String email) =>
      email.trim().toLowerCase().endsWith(allowedDomain);
}
