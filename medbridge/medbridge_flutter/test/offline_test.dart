import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medbridge/core/providers.dart';
import 'package:medbridge/data/app_data.dart';
import 'package:medbridge/data/local/local_store.dart';
import 'package:medbridge/data/local/memory_store.dart';
import 'package:medbridge/data/med_repository.dart';
import 'package:medbridge/data/sync.dart';
import 'package:medbridge_client/medbridge_client.dart';

const _offline = ServerpodClientNetworkException('no route to host');
final _now = DateTime.utc(2026, 12, 18, 9);
final _due = DateTime.utc(2026, 12, 18, 8);

ScheduleView _view(int id, {List<DoseEvent> events = const []}) => ScheduleView(
  schedule: DoseSchedule(
    id: id,
    planItemId: id,
    slotsJson: '["morning"]',
    prn: false,
    active: true,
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
  events: events,
);

/// A server that can be switched off, and can refuse one kind of write.
class _Server extends MedRepository {
  _Server() : super(Client('http://localhost:8080/'));
  bool online = true;
  bool rejectDoses = false;
  final logged = <(int, DateTime, DoseState)>[];
  final asked = <(String, int?)>[];
  List<ScheduleView> views = [_view(1), _view(2)];
  List<Question> server = [];

  void _check() {
    if (!online) throw _offline;
  }

  @override
  Future<MeView> me() async {
    _check();
    return MeView(
      patient: Patient(
        id: 5,
        userId: UuidValue.fromString('00000000-0000-4000-8000-000000000001'),
        firstName: 'Ana',
        lang: 'es',
        utcOffsetMin: 0,
        allergiesJson: '[]',
      ),
      roles: const ['patient'],
      linkedPatients: const [],
    );
  }

  @override
  Future<PlanView?> plan({int? patientId}) async {
    _check();
    return PlanView(
      plan: DischargePlan(id: 1, patientId: 5, status: PlanStatus.verified),
      items: [views.first.item],
    );
  }

  @override
  Future<List<ScheduleView>> schedule({int? patientId}) async {
    _check();
    return views;
  }

  @override
  Future<List<ScanHistoryEntry>> history({int? patientId}) async {
    _check();
    return const [];
  }

  @override
  Future<List<Question>> questions({int? patientId}) async {
    _check();
    return server;
  }

  @override
  Future<List<CareLink>> links() async {
    _check();
    return const [];
  }

  @override
  Future<DoseEvent> logDose(int scheduleId, DateTime dueAt, DoseState s) async {
    _check();
    if (rejectDoses) {
      throw AccessDeniedException(message: 'Not your schedule.');
    }
    logged.add((scheduleId, dueAt, s));
    return DoseEvent(scheduleId: scheduleId, dueAt: dueAt, state: s);
  }

  @override
  Future<Question> addQuestion(String text, {int? patientId}) async {
    _check();
    asked.add((text, patientId));
    final q = Question(
      id: server.length + 1,
      patientId: 5,
      text: text,
      source: 'patient',
      status: QuestionStatus.open,
      createdAt: _now,
    );
    server = [...server, q];
    return q;
  }
}

void main() {
  late _Server server;
  late MemoryLocalStore store;
  late ProviderContainer c;

  setUp(() {
    server = _Server();
    store = MemoryLocalStore();
    c = ProviderContainer.test(
      // As in bootstrap(): no silent retries.
      retry: (_, _) => null,
      overrides: [
        repositoryProvider.overrideWithValue(server),
        localStoreProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(Clock.fixed(_now)),
      ],
    );
  });

  /// Reads everything once online, so the phone has saved copies.
  Future<void> warmUp() async {
    await c.read(meProvider.future);
    await c.read(planProvider.future);
    await c.read(scheduleProvider.future);
    await c.read(historyProvider.future);
    await c.read(questionsProvider.future);
    await c.read(linksProvider.future);
  }

  /// A cold start with no connection: everything is re-read from scratch.
  void restartOffline() {
    server.online = false;
    c
      ..invalidate(meProvider)
      ..invalidate(planProvider)
      ..invalidate(scheduleFromServerProvider)
      ..invalidate(historyProvider)
      ..invalidate(questionsFromServerProvider)
      ..invalidate(linksProvider);
  }

  test('every screen\'s data comes back from the saved copy offline', () async {
    await warmUp();
    restartOffline();
    expect((await c.read(meProvider.future))!.patient!.firstName, 'Ana');
    expect((await c.read(planProvider.future))!.items.single.name, 'med1');
    expect(await c.read(scheduleProvider.future), hasLength(2));
    expect(await c.read(historyProvider.future), isEmpty);
    expect(await c.read(questionsProvider.future), isEmpty);
    expect(await c.read(linksProvider.future), isEmpty);
    expect(c.read(onlineProvider), isFalse);
  });

  test('offline with nothing saved shows the no-connection error', () async {
    server.online = false;
    await expectLater(
      c.read(meProvider.future),
      throwsA(isA<ServerpodClientNetworkException>()),
    );
  });

  test('a dose logged offline shows at once and is sent later', () async {
    await warmUp();
    restartOffline();
    await c.read(syncServiceProvider).logDose(1, _due, DoseState.taken);

    final shown = await c.read(scheduleProvider.future);
    expect(shown.first.events.single.state, DoseState.taken);
    expect(server.logged, isEmpty);
    expect(await store.pending(), hasLength(1));

    server.online = true;
    await c.read(syncServiceProvider).flush();
    expect(server.logged, [(1, _due, DoseState.taken)]);
    expect(await store.pending(), isEmpty);
    expect(c.read(onlineProvider), isTrue);
  });

  test('a later Skip replaces an earlier Taken for the same dose', () {
    final views = applyPendingDoses(
      [
        _view(
          1,
          events: [
            DoseEvent(
              id: 9,
              scheduleId: 1,
              dueAt: _due,
              state: DoseState.taken,
            ),
          ],
        ),
      ],
      [PendingDose(1, _due, DoseState.skipped, _now)],
    );
    final e = views.single.events.single;
    expect(e.state, DoseState.skipped);
    expect(e.id, 9);
  });

  test('writes are sent oldest first, and stop at the first network '
      'failure', () async {
    server.online = false;
    final sync = c.read(syncServiceProvider);
    await sync.logDose(1, _due, DoseState.taken);
    await sync.logDose(2, _due, DoseState.skipped);
    await sync.flush();
    expect((await store.pending()).map((e) => e.tries), [0, 0]);

    server.online = true;
    await sync.flush();
    expect(server.logged.map((l) => l.$1), [1, 2]);
  });

  test(
    'a write the server refuses is kept and counted, never dropped',
    () async {
      server.rejectDoses = true;
      final sync = c.read(syncServiceProvider);
      await sync.logDose(1, _due, DoseState.taken);
      await sync.addQuestion('Can I take this with food?');
      await sync.flush();

      final left = await store.pending();
      expect(left.single.op, OutboxOp.logDose);
      expect(left.single.tries, greaterThanOrEqualTo(1));
      expect(server.asked.single.$1, 'Can I take this with food?');
    },
  );

  test('a question written offline is listed as not sent yet', () async {
    await warmUp();
    restartOffline();
    await c.read(syncServiceProvider).addQuestion('Is this the same pill?');

    final list = await c.read(questionsProvider.future);
    expect(list.single.text, 'Is this the same pill?');
    expect(list.single.id, isNull);

    server.online = true;
    await c.read(syncServiceProvider).flush();
    c.invalidate(questionsFromServerProvider);
    final after = await c.read(questionsProvider.future);
    expect(after.single.id, 1);
  });
}
