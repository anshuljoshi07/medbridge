import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:med_core/med_core.dart' as core;
import 'package:medbridge/core/app_settings.dart';
import 'package:medbridge/core/providers.dart';
import 'package:medbridge/core/services/camera_outcome.dart';
import 'package:medbridge/core/services/device_services.dart';
import 'package:medbridge/data/adapters.dart';
import 'package:medbridge/data/app_data.dart';
import 'package:medbridge/data/med_repository.dart';
import 'package:medbridge/features/bottle_scan/scan_flow_notifier.dart';
import 'package:medbridge/features/home/device_sync.dart';
import 'package:medbridge/features/plan_capture/plan_capture_notifier.dart';
import 'package:medbridge/features/today/today_model.dart';
import 'package:medbridge_client/medbridge_client.dart';

import 'support/fake_device_services.dart';

/// Records what the device layer sends to the server; no network.
class RecordingRepository extends MedRepository {
  RecordingRepository({this.resolving = const {}, this.offline = false})
    : super(Client('http://localhost:8080/'));

  /// NDCs that RxNorm knows.
  final Set<String> resolving;
  final bool offline;
  final registered = <(String, String)>[];
  final unregistered = <String>[];
  final submitted = <ScanInput>[];
  bool signedOut = false;

  @override
  Future<void> registerPush(String token, String platform) async =>
      registered.add((token, platform));

  @override
  Future<void> unregisterPush(String token) async => unregistered.add(token);

  @override
  Future<void> signOut() async => signedOut = true;

  @override
  Future<List<RxHit>> rxByNdc(String ndc11) async {
    if (offline) throw Exception('offline');
    return resolving.contains(ndc11)
        ? [RxHit(rxcui: '1', name: 'x', tty: 'SCD')]
        : const [];
  }

  @override
  Future<ReconOutcome> submitScan(ScanInput input) async {
    submitted.add(input);
    throw Exception('offline'); // falls back to the on-device reconcile
  }
}

ScheduleView _view(
  int id,
  List<String> slots, {
  bool prn = false,
  bool active = true,
  DateTime? suspendedUntil,
  List<DateTime> logged = const [],
}) => ScheduleView(
  schedule: DoseSchedule(
    id: id,
    planItemId: id,
    slotsJson: '[${slots.map((s) => '"$s"').join(',')}]',
    prn: prn,
    active: active,
    suspendedUntil: suspendedUntil,
  ),
  item: PlanItemRow(
    id: id,
    planId: 1,
    itemKey: 'i$id',
    action: 'keep',
    name: 'med$id',
    ingsJson: '["med$id"]',
    strength: '10 mg',
    form: 'tablet',
    sigRaw: '',
    src: '',
    conf: 0.95,
  ),
  events: [
    for (final t in logged)
      DoseEvent(scheduleId: id, dueAt: t, state: DoseState.taken),
  ],
);

ProviderContainer _container(FakeDevices devices, MedRepository repo) =>
    ProviderContainer.test(
      overrides: [
        ...devices.overrides,
        repositoryProvider.overrideWithValue(repo),
        corePlanProvider.overrideWithValue(null),
        initialSettingsProvider.overrideWithValue(
          const AppSettings(lang: core.Lang.es, onboarded: true),
        ),
        clockProvider.overrideWithValue(
          Clock.fixed(DateTime.utc(2026, 3, 10, 9)),
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('remindersFor', () {
    // 09:00 UTC on 10 March, patient at UTC+0.
    final now = DateTime.utc(2026, 3, 10, 9);
    List<Reminder> plan(List<ScheduleView> v) => remindersFor(
      v,
      nowUtc: now,
      utcOffsetMin: 0,
      title: 'Medicine time',
      body: 'Open MedBridge',
    );

    test('one reminder per due moment, future only, over two days', () {
      final r = plan([
        _view(1, ['morning', 'evening']),
        _view(2, ['evening']),
      ]);
      expect(r.map((x) => x.atUtc), [
        DateTime.utc(2026, 3, 10, 18), // today's 08:00 has passed
        DateTime.utc(2026, 3, 11, 8),
        DateTime.utc(2026, 3, 11, 18),
      ]);
    });

    test('skips logged, PRN, inactive and held doses', () {
      final r = plan([
        _view(1, ['evening'], logged: [DateTime.utc(2026, 3, 10, 18)]),
        _view(2, ['noon'], prn: true),
        _view(3, ['bedtime'], active: false),
        _view(4, ['afternoon'], suspendedUntil: DateTime.utc(2026, 3, 11, 15)),
      ]);
      expect(r.map((x) => x.atUtc), [DateTime.utc(2026, 3, 11, 18)]);
    });

    test('ids are stable across resyncs and the text has no drug name', () {
      final a = plan([
        _view(1, ['evening']),
      ]);
      final b = plan([
        _view(1, ['evening']),
      ]);
      expect(a.map((x) => x.id), b.map((x) => x.id));
      for (final x in a) {
        expect('${x.title} ${x.body}', isNot(contains('med1')));
      }
    });

    test('uses the patient offset for the local day', () {
      // UTC-6: local 08:00 is 14:00 UTC.
      final r = remindersFor(
        [
          _view(1, ['morning']),
        ],
        nowUtc: now,
        utcOffsetMin: -360,
        title: 't',
        body: 'b',
      );
      expect(r.first.atUtc, DateTime.utc(2026, 3, 10, 14));
    });
  });

  group('barcode NDC candidates', () {
    test('UPC-A, also when read as EAN-13', () {
      expect(ndcCandidatesFromBarcode('300710155237'), contains('00071015523'));
      expect(
        ndcCandidatesFromBarcode('0300710155237'),
        contains('00071015523'),
      );
    });

    test('a pharmacy-internal or bad code gives none', () {
      expect(ndcCandidatesFromBarcode('123456'), isEmpty);
      expect(ndcCandidatesFromBarcode('300710155230'), isEmpty); // bad check
    });
  });

  group('scanning papers', () {
    test('reads every page and deletes every photo', () async {
      final devices = FakeDevices(
        docScan: FakeDocScan(
          next: const Captured([CapturedImage('p1'), CapturedImage('p2')]),
        ),
        ocr: FakeOcr({
          'p1': ['START taking these medications', 'losartan 50 mg tablet'],
          'p2': ['Take 1 tab PO daily'],
        }),
      );
      final c = _container(devices, RecordingRepository());
      final outcome = await c.read(planCaptureProvider.notifier).scanPages();
      expect(outcome, CameraOutcome.read);
      expect(c.read(planCaptureProvider).pages, 2);
      expect(c.read(planCaptureProvider).draft, isNotNull);
      expect(devices.docScan.discarded, ['p1', 'p2']);
    });

    test('no words read: says so, still deletes the photo', () async {
      final devices = FakeDevices(
        docScan: FakeDocScan(next: const Captured([CapturedImage('blank')])),
      );
      final c = _container(devices, RecordingRepository());
      expect(
        await c.read(planCaptureProvider.notifier).scanPages(),
        CameraOutcome.noText,
      );
      expect(devices.docScan.discarded, ['blank']);
      expect(c.read(planCaptureProvider).pages, 0);
    });

    test('cancel and a refused permission are told apart', () async {
      final scan = FakeDocScan();
      final c = _container(FakeDevices(docScan: scan), RecordingRepository());
      final n = c.read(planCaptureProvider.notifier);
      expect(await n.scanPages(), CameraOutcome.cancelled);
      scan.next = const CaptureUnavailable('permission_denied');
      expect(await n.scanPages(), CameraOutcome.blocked);
      scan.next = const CaptureUnavailable('failed');
      expect(await n.scanPages(), CameraOutcome.failed);
    });
  });

  group('scanning a bottle', () {
    test('barcode once, OCR per photo, NDC sent with the scan', () async {
      final devices = FakeDevices(
        camera: FakeBottleCamera(
          shots: const [
            Captured([CapturedImage('b1')]),
            Captured([CapturedImage('b2')]),
          ],
        ),
        barcode: FakeBarcode({'b1': '300710155237'}),
        ocr: FakeOcr({
          'b1': ['atorvastatin 40 mg tablet'],
          'b2': ['Take 1 tablet by mouth at bedtime'],
        }),
      );
      final repo = RecordingRepository(resolving: {'00071015523'});
      final c = _container(devices, repo);
      final n = c.read(scanFlowProvider.notifier);
      expect(await n.capturePhoto(), CameraOutcome.read);
      expect(await n.capturePhoto(), CameraOutcome.read);
      expect(devices.barcode.reads, 1); // resolved on the first photo
      expect(devices.camera.discarded, ['b1', 'b2']);
      expect(c.read(scanFlowProvider).frames, hasLength(2));

      final draft = await n.readFrames();
      expect(draft.name, contains('atorvastatin'));
      await n.submit(confirmed: true);
      expect(repo.submitted.single.ndc11, '00071015523');
    });

    test('offline or ambiguous NDC: no NDC, OCR still reads', () async {
      final devices = FakeDevices(
        camera: FakeBottleCamera(
          shots: const [
            Captured([CapturedImage('b1')]),
          ],
        ),
        barcode: FakeBarcode({'b1': '300710155237'}),
        ocr: FakeOcr({
          'b1': ['atorvastatin 40 mg tablet'],
        }),
      );
      final c = _container(devices, RecordingRepository(offline: true));
      expect(
        await c.read(scanFlowProvider.notifier).capturePhoto(),
        CameraOutcome.read,
      );
      expect(c.read(scanFlowProvider).ndc11, isNull);
    });

    test('an unreadable photo is deleted and reported', () async {
      final devices = FakeDevices(
        camera: FakeBottleCamera(
          shots: const [
            Captured([CapturedImage('dark')]),
            CaptureUnavailable('permission_denied'),
          ],
        ),
      );
      final c = _container(devices, RecordingRepository());
      final n = c.read(scanFlowProvider.notifier);
      expect(await n.capturePhoto(), CameraOutcome.noText);
      expect(devices.camera.discarded, ['dark']);
      expect(await n.capturePhoto(), CameraOutcome.blocked);
      expect(c.read(scanFlowProvider).frames, isEmpty);
    });
  });

  group('device sync', () {
    test('own plan: reminders in the chosen language', () async {
      final devices = FakeDevices();
      final c = _container(devices, RecordingRepository());
      final r = await c.read(deviceSyncProvider).syncReminders([
        _view(1, ['evening']),
      ], ownPlan: true);
      expect(r, isA<RemindersScheduled>());
      expect(devices.reminders.pending, hasLength(2));
      expect(devices.reminders.pending.first.title, 'Hora de sus medicinas');
    });

    test("a caregiver's view schedules nothing on this phone", () async {
      final devices = FakeDevices();
      final c = _container(devices, RecordingRepository());
      await c.read(deviceSyncProvider).syncReminders([
        _view(1, ['evening']),
      ], ownPlan: false);
      expect(devices.reminders.pending, isEmpty);
      expect(devices.reminders.syncs, 1); // still cleared old ones
    });

    test('blocked reminders are remembered for the Today notice', () async {
      final devices = FakeDevices(reminders: FakeReminders(blocked: true));
      final c = _container(devices, RecordingRepository());
      await c.read(deviceSyncProvider).syncReminders([
        _view(1, ['evening']),
      ], ownPlan: true);
      expect(
        c.read(reminderStatusProvider),
        isA<RemindersBlocked>().having(
          (b) => b.code,
          'code',
          'permission_denied',
        ),
      );
    });

    test(
      'push: register, re-register on rotation, unregister on sign-out',
      () async {
        final push = FakePush(result: const PushToken('t1', 'android'));
        final devices = FakeDevices(push: push);
        final repo = RecordingRepository();
        final c = _container(devices, repo);
        final sync = c.read(deviceSyncProvider);
        await sync.registerPush();
        push.refreshes.add('t2');
        await pumpEventQueue();
        expect(repo.registered, [('t1', 'android'), ('t2', 'android')]);

        await sync.signOut();
        expect(devices.reminders.cleared, isTrue);
        expect(repo.unregistered, ['t2']);
        expect(repo.signedOut, isTrue);
      },
    );

    test('push not configured: nothing registered, no error', () async {
      final repo = RecordingRepository();
      final c = _container(FakeDevices(), repo);
      final r = await c.read(deviceSyncProvider).registerPush();
      expect(r, isA<PushUnavailable>());
      expect(repo.registered, isEmpty);
      await c.read(deviceSyncProvider).signOut();
      expect(repo.unregistered, isEmpty);
      expect(repo.signedOut, isTrue);
    });
  });
}
