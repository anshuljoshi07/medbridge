import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:med_core/med_core.dart' as core;
import 'package:medbridge/app.dart';
import 'package:medbridge/clinic/data/dashboard_repository.dart';
import 'package:medbridge/core/app_settings.dart';
import 'package:medbridge/core/providers.dart';
import 'package:medbridge/data/med_repository.dart';
import 'package:medbridge_client/medbridge_client.dart';

import '../../support/fake_device_services.dart';
import 'fake_dashboard_repository.dart';

/// Signed in while the fake repository's `auth` is true.
class FakeAuthSession implements AuthSession {
  FakeAuthSession(this._auth);
  final ValueNotifier<bool> _auth;

  @override
  Listenable get changes => _auth;

  @override
  bool get isSignedIn => _auth.value;
}

/// The shared `me()` comes from the fake dashboard; patient data is empty.
class FakeMeRepository extends MedRepository {
  FakeMeRepository(this._dash) : super(Client('http://localhost:8080/'));
  final FakeDashboardRepository _dash;

  @override
  Future<MeView> me() => _dash.me();

  @override
  Future<PlanView?> plan({int? patientId}) async => null;

  @override
  Future<List<ScanHistoryEntry>> history({int? patientId}) async => const [];

  @override
  Future<List<ScheduleView>> schedule({int? patientId}) async => const [];

  @override
  Future<List<Question>> questions({int? patientId}) async => const [];

  @override
  Future<List<CareLink>> links() async => const [];
}

/// Pumps the one app, signed in as [roles], over fakes.
Future<FakeDashboardRepository> pumpApp(
  WidgetTester t, {
  List<String> roles = const ['pharmacist'],
  Size size = const Size(1280, 900),
  bool failMe = false,
  List<MedDecline> declines = const [],
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final repo = FakeDashboardRepository(roles: roles)
    ..failMe = failMe
    ..declines.addAll(declines);
  await t.pumpWidget(
    ProviderScope(
      retry: (_, _) => null, // as in bootstrap()
      overrides: [
        authSessionProvider.overrideWithValue(FakeAuthSession(repo.auth)),
        repositoryProvider.overrideWithValue(FakeMeRepository(repo)),
        dashboardRepositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(
          const AppSettings(lang: core.Lang.en, onboarded: true),
        ),
        ...FakeDevices().overrides,
      ],
      child: const MedBridgeApp(),
    ),
  );
  await t.pumpAndSettle();
  return repo;
}
