// The GitHub Pages build runs the app against the in-browser server
// (packages/med_demo_server). These tests drive the app's own data layer
// against it for each role, so a call the browser server cannot answer
// fails here instead of in front of an audience.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:med_demo_server/med_demo_server.dart';
import 'package:medbridge/clinic/data/dashboard_data.dart';
import 'package:medbridge/core/providers.dart';
import 'package:medbridge/data/app_data.dart';
import 'package:medbridge/data/local/local_store.dart';
import 'package:medbridge/data/local/memory_store.dart';
import 'package:serverpod_auth_core_client/serverpod_auth_core_client.dart'
    as core_auth;
import 'package:serverpod_auth_idp_client/serverpod_auth_idp_client.dart'
    as idp;

class _MemoryStorage implements DemoStorage {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String json) async => value = json;
  @override
  Future<void> clear() async => value = null;
}

class _MemoryAuthStorage implements idp.ClientAuthSuccessStorage {
  idp.AuthSuccess? value;
  @override
  Future<idp.AuthSuccess?> get() async => value;
  @override
  Future<void> set(idp.AuthSuccess? data) async => value = data;
}

/// Signs in with the demo code, the way the sign-in screen does.
Future<DemoClient> _signIn(DemoServer server, String email) async {
  final client = DemoClient(server);
  final session = idp.ClientAuthSessionManager(storage: _MemoryAuthStorage());
  core_auth.ClientAuthSessionManagerExtension(client).authSessionManager =
      session;
  final request = await client.emailIdp.startOtpLogin(email: email);
  final verified = await client.emailIdp.verifyOtpLoginCode(
    otpLoginRequestId: request,
    verificationCode: demoSignInCode,
  );
  final auth = verified.accountExists
      ? await client.emailIdp.finishOtpLogin(otpLoginToken: verified.token)
      : await client.emailIdp.finishOtpRegistration(
          otpLoginToken: verified.token,
        );
  await session.updateSignedInUser(auth);
  return client;
}

void main() {
  final lexicon = File(
    '../packages/med_core/assets/lexicon.tsv',
  ).readAsStringSync();
  late DemoServer server;

  setUp(() => server = DemoServer(_MemoryStorage(), lexiconTsv: lexicon));

  Future<ProviderContainer> asUser(String email) async {
    final client = await _signIn(server, email);
    return ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        clientProvider.overrideWithValue(client),
        localStoreProvider.overrideWithValue(MemoryLocalStore()),
      ],
    );
  }

  test('a demo patient sees their plan, doses and questions', () async {
    final c = await asUser('rdoe@medbridge.test');
    expect(await c.read(meProvider.future), isNotNull);
    expect(await c.read(planProvider.future), isNotNull);
    expect(await c.read(scheduleProvider.future), isNotEmpty);
    await c.read(questionsProvider.future);
    await c.read(historyProvider.future);
    await c.read(linksProvider.future);
  });

  test(
    'the demo pharmacist sees patients, flagged scans and the inbox',
    () async {
      final c = await asUser('pharmacist@medbridge.test');
      expect(await c.read(meProvider.future), isNotNull);
      final patients = await c.read(patientsProvider.future);
      expect(patients, isNotEmpty);
      await c.read(flaggedProvider.future);
      await c.read(inboxProvider.future);
      await c.read(summaryProvider(patients.first.patientId).future);
    },
  );

  test('the demo caregiver is linked to a patient', () async {
    final c = await asUser('caregiver@medbridge.test');
    expect(await c.read(meProvider.future), isNotNull);
    expect(await c.read(linksProvider.future), isNotEmpty);
  });
}
