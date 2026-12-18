import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../clinic/clinic_routes.dart';
import '../clinic/data/dashboard_data.dart';
import '../core/app_settings.dart';
import '../core/providers.dart';
import '../data/app_data.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/auth/start_screen.dart';
import '../features/bottle_scan/choice_screen.dart';
import '../features/bottle_scan/confirm_screen.dart';
import '../features/bottle_scan/scan_screen.dart';
import '../features/care_team/care_team_screen.dart';
import '../features/home/home_shell.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/plan_capture/capture_screen.dart';
import '../features/plan_capture/review_screen.dart';
import '../features/results/result_screen.dart';
import '../features/settings/settings_screen.dart';

/// Route paths.
abstract final class Routes {
  static const signIn = '/sign-in';
  static const start = '/start';
  static const onboarding = '/onboarding';
  static const home = '/';
  static const capture = '/capture';
  static const review = '/review';
  static const scan = '/scan';
  static const confirm = '/scan/confirm';
  static const choice = '/scan/choice';
  static const result = '/scan/result';
  static const careTeam = '/care-team';
  static const settings = '/settings';
}

/// Where a navigation should go instead of [location], or `null` to allow
/// it. Pure: the caller passes a snapshot of the app state.
///
/// [roles] is `null` while `me()` is loading or failed; the app then waits
/// on [Routes.start] and keeps the requested location in `from`, so a deep
/// link survives sign-in and reloads. Clinical roles (pharmacist,
/// clinician, PCP) get the care-team area; patients and caregivers get the
/// home tabs and never see it.
String? appRedirect({
  required bool signedIn,
  required bool onboarded,
  required List<String>? roles,
  required Uri location,
}) {
  final here = location.toString();
  if (!signedIn) return location.path == Routes.signIn ? null : Routes.signIn;
  if (roles == null) {
    return location.path == Routes.start
        ? null
        : Uri(path: Routes.start, queryParameters: {'from': here}).toString();
  }
  final wanted = location.path == Routes.start
      ? Uri.parse(location.queryParameters['from'] ?? Routes.home)
      : location;
  final target = _targetFor(wanted, onboarded: onboarded, roles: roles);
  return target == here ? null : target;
}

String _targetFor(
  Uri wanted, {
  required bool onboarded,
  required List<String> roles,
}) {
  final path = wanted.path;
  if (isClinician(roles)) {
    return ClinicRoutes.contains(path)
        ? wanted.toString()
        : ClinicRoutes.patients;
  }
  if (!onboarded) return Routes.onboarding;
  const entry = {Routes.signIn, Routes.onboarding, Routes.start};
  if (entry.contains(path) || ClinicRoutes.contains(path)) return Routes.home;
  return wanted.toString();
}

/// The single router for every role: auth, role and onboarding guards, the
/// care-team area, deep link /invite/:code.
final routerProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(authSessionProvider);

  // Re-run the guards when `me()` changes (signed-in user resolved).
  final meChanged = ValueNotifier<int>(0);
  ref.listen(meProvider, (_, _) => meChanged.value++);

  // A new sign-in must never see the previous user's data.
  void onAuthChange() {
    ref
      ..invalidate(meProvider)
      ..invalidate(selectedPatientProvider)
      ..invalidate(patientsProvider)
      ..invalidate(flaggedProvider)
      ..invalidate(inboxProvider);
  }

  final auth = session.changes..addListener(onAuthChange);
  ref.onDispose(() {
    auth.removeListener(onAuthChange);
    meChanged.dispose();
  });

  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: Listenable.merge([auth, meChanged]),
    redirect: (context, state) {
      final me = ref.read(meProvider);
      return appRedirect(
        signedIn: session.isSignedIn,
        onboarded: ref.read(settingsProvider).onboarded,
        // While `me()` reloads (e.g. a different user just signed in) the
        // previous user's roles must not pick the area.
        roles: me.isLoading || me.hasError || !me.hasValue
            ? null
            : me.value?.roles ?? const [],
        location: state.uri,
      );
    },
    routes: [
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
      GoRoute(path: Routes.start, builder: (_, _) => const StartScreen()),
      clinicShellRoute,
      GoRoute(
        path: Routes.onboarding,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: Routes.home,
        builder: (_, s) => HomeShell(
          initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
        ),
      ),
      GoRoute(path: Routes.capture, builder: (_, _) => const CaptureScreen()),
      GoRoute(path: Routes.review, builder: (_, _) => const ReviewScreen()),
      GoRoute(path: Routes.scan, builder: (_, _) => const ScanScreen()),
      GoRoute(path: Routes.confirm, builder: (_, _) => const ConfirmScreen()),
      GoRoute(path: Routes.choice, builder: (_, _) => const ChoiceScreen()),
      GoRoute(path: Routes.result, builder: (_, _) => const ResultScreen()),
      GoRoute(path: Routes.careTeam, builder: (_, _) => const CareTeamScreen()),
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: '/invite/:code',
        builder: (_, s) => CareTeamScreen(inviteCode: s.pathParameters['code']),
      ),
    ],
    errorBuilder: (_, _) => const HomeShell(initialTab: 0),
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Navigation helpers used by screens.
extension NavX on BuildContext {
  void goHome([int tab = 0]) => go('${Routes.home}?tab=$tab');
}
