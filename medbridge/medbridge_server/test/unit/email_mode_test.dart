import 'package:medbridge_server/src/pod_setup.dart';
import 'package:medbridge_server/src/services/code_mailer.dart';
import 'package:test/test.dart';

void main() {
  const smtp = SmtpSettings(
    host: 'smtp.example.org',
    port: 587,
    username: 'u',
    password: 'p',
    from: 'no-reply@example.org',
  );

  group('emailModeFor', () {
    test('development always uses the fixed dev code', () {
      expect(
        emailModeFor(isDev: true, demoCode: '999999', smtp: smtp),
        EmailMode.devCode,
      );
    });

    test('demo code wins over SMTP in staging/production', () {
      expect(
        emailModeFor(isDev: false, demoCode: '999999', smtp: smtp),
        EmailMode.demoCode,
      );
    });

    test('SMTP when configured, otherwise Serverpod Cloud', () {
      expect(
        emailModeFor(isDev: false, demoCode: null, smtp: smtp),
        EmailMode.smtp,
      );
      expect(
        emailModeFor(isDev: false, demoCode: null, smtp: null),
        EmailMode.serverpodCloud,
      );
    });
  });

  group('SmtpSettings.fromPasswords', () {
    test('a full configuration is read, port defaults to 587', () {
      final s = SmtpSettings.fromPasswords({
        'smtpHost': 'smtp.example.org',
        'smtpUsername': 'u',
        'smtpPassword': 'p',
        'smtpFrom': 'no-reply@example.org',
      })!;
      expect((s.host, s.port, s.ssl), ('smtp.example.org', 587, false));
    });

    test('half a configuration counts as none', () {
      expect(
        SmtpSettings.fromPasswords({'smtpHost': 'smtp.example.org'}),
        isNull,
      );
      expect(
        SmtpSettings.fromPasswords({
          'smtpHost': 'h',
          'smtpUsername': 'u',
          'smtpPassword': ' ',
          'smtpFrom': 'f',
        }),
        isNull,
      );
    });
  });

  test('code emails carry the code and nothing about health', () {
    for (final purpose in CodePurpose.values) {
      final mail = codeEmail('482913', purpose);
      expect(mail.body, contains('482913'));
      expect(mail.subject, startsWith('Your MedBridge'));
      expect(
        '${mail.subject} ${mail.body}'.toLowerCase(),
        isNot(matches(RegExp('medicat|dose|plan|patient|mg'))),
      );
    }
  });
}
