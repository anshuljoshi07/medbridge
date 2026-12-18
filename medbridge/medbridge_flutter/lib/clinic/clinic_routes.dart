import 'package:go_router/go_router.dart';

import 'features/flags/flags_screen.dart';
import 'features/patient_detail/patient_screen.dart';
import 'features/patients/patients_screen.dart';
import 'features/questions/inbox_screen.dart';
import 'features/shell/clinic_shell.dart';

/// Paths of the care-team area (pharmacists, clinicians, PCPs).
abstract final class ClinicRoutes {
  static const root = '/clinic';
  static const patients = '/clinic/patients';
  static const flags = '/clinic/flags';
  static const questions = '/clinic/questions';
  static String patient(int id) => '/clinic/patients/$id';

  /// Whether [location] is inside the care-team area.
  static bool contains(String location) =>
      location == root || location.startsWith('$root/');
}

/// The care-team branch of the app's single router. Patient detail carries
/// its id in the path, so a reload or shared link rebuilds it.
final clinicShellRoute = StatefulShellRoute.indexedStack(
  builder: (_, _, shell) => ClinicShell(shell: shell),
  branches: [
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: ClinicRoutes.patients,
          builder: (_, _) => const PatientsScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, s) => PatientScreen(
                patientId: int.tryParse(s.pathParameters['id'] ?? '') ?? -1,
              ),
            ),
          ],
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: ClinicRoutes.flags,
          builder: (_, _) => const FlagsScreen(),
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: ClinicRoutes.questions,
          builder: (_, _) => const InboxScreen(),
        ),
      ],
    ),
  ],
);
