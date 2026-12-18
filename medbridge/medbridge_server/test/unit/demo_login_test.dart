import 'package:medbridge_server/src/auth/demo_login.dart';
import 'package:test/test.dart';

void main() {
  group('DemoLogin.codeFrom', () {
    test('off when the variable is unset or blank', () {
      expect(DemoLogin.codeFrom({}), isNull);
      expect(DemoLogin.codeFrom({DemoLogin.envVar: '   '}), isNull);
    });

    test('a code shorter than 6 characters is refused, not weakened', () {
      expect(DemoLogin.codeFrom({DemoLogin.envVar: '12345'}), isNull);
    });

    test('a 6+ character code turns demo mode on (trimmed)', () {
      expect(DemoLogin.codeFrom({DemoLogin.envVar: ' 123456 '}), '123456');
    });
  });

  group('DemoLogin.allows', () {
    test('only @medbridge.test addresses, any case', () {
      expect(DemoLogin.allows('rdoe@medbridge.test'), isTrue);
      expect(DemoLogin.allows(' Pharmacist@MedBridge.TEST '), isTrue);
      expect(DemoLogin.allows('someone@gmail.com'), isFalse);
      expect(DemoLogin.allows('x@medbridge.test.evil.com'), isFalse);
      expect(DemoLogin.allows('medbridge.test@gmail.com'), isFalse);
    });
  });
}
