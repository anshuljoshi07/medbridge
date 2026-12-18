import 'package:flutter_test/flutter_test.dart';
import 'package:medbridge/clinic/clinic_routes.dart';
import 'package:medbridge/routing/router.dart';

String? go(
  String location, {
  bool signedIn = true,
  bool onboarded = true,
  List<String>? roles = const ['patient'],
}) => appRedirect(
  signedIn: signedIn,
  onboarded: onboarded,
  roles: roles,
  location: Uri.parse(location),
);

void main() {
  group('signed out', () {
    test('everything goes to sign-in, and sign-in itself is allowed', () {
      expect(go('/', signedIn: false), Routes.signIn);
      expect(go(ClinicRoutes.patients, signedIn: false), Routes.signIn);
      expect(go(Routes.signIn, signedIn: false), isNull);
    });
  });

  group('while me() is unknown', () {
    test('waits on /start and keeps the requested location', () {
      final to = go('/clinic/patients/7', roles: null)!;
      expect(Uri.parse(to).path, Routes.start);
      expect(Uri.parse(to).queryParameters['from'], '/clinic/patients/7');
    });

    test('the start page itself is allowed (no loop)', () {
      expect(go('/start?from=%2F', roles: null), isNull);
    });
  });

  group('patients and caregivers', () {
    test('keep their tabs and deep links', () {
      expect(go('/?tab=2'), isNull);
      expect(go('/invite/CARE2345', roles: const ['caregiver']), isNull);
    });

    test('never see the care-team area', () {
      expect(go(ClinicRoutes.patients), Routes.home);
      expect(go('/clinic/patients/1', roles: const ['caregiver']), Routes.home);
    });

    test('are onboarded first', () {
      expect(go('/', onboarded: false), Routes.onboarding);
      expect(go(Routes.onboarding, onboarded: false), isNull);
      expect(go(Routes.onboarding), Routes.home);
    });

    test('leave /start for where they were going', () {
      expect(go('/start?from=%2Fsettings'), Routes.settings);
      expect(go('/start'), Routes.home);
    });
  });

  group('pharmacists, clinicians and PCPs', () {
    for (final role in ['pharmacist', 'clinician', 'pcp']) {
      test('$role opens the care-team area, skipping onboarding', () {
        expect(go('/', roles: [role], onboarded: false), ClinicRoutes.patients);
        expect(go(Routes.signIn, roles: [role]), ClinicRoutes.patients);
        expect(go(ClinicRoutes.flags, roles: [role]), isNull);
      });
    }

    test('a deep link to a patient survives sign-in', () {
      expect(
        go('/start?from=%2Fclinic%2Fpatients%2F7', roles: const ['pharmacist']),
        '/clinic/patients/7',
      );
    });

    test('patient-only screens send them back to their area', () {
      expect(
        go(Routes.scan, roles: const ['clinician']),
        ClinicRoutes.patients,
      );
    });
  });
}
