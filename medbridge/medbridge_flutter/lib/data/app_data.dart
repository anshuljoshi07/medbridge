import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:med_core/med_core.dart' as core;
import 'package:medbridge_client/medbridge_client.dart';

import 'adapters.dart';
import 'local/local_store.dart';
import 'med_repository.dart';
import 'sync.dart';

/// Who is signed in (null until loaded or when signed out).
class MeNotifier extends AsyncNotifier<MeView?> {
  @override
  Future<MeView?> build() => cachedRead(
    ref,
    CacheKind.me,
    'last',
    () => ref.read(repositoryProvider).me(),
  );

  Future<void> register(String role, String firstName, String lang) async {
    state = await AsyncValue.guard(
      () => ref.read(repositoryProvider).register(role, firstName, lang),
    );
  }
}

final meProvider = AsyncNotifierProvider<MeNotifier, MeView?>(MeNotifier.new);

/// The patient being viewed: own profile, or (caregiver mode) a linked one.
class ActivePatient {
  const ActivePatient({
    required this.name,
    this.patientId,
    this.isCaregiver = false,
  });

  /// `null` means "my own profile" (the server resolves it).
  final int? patientId;
  final String name;
  final bool isCaregiver;
}

/// Caregiver's chosen patient when linked to more than one.
class SelectedPatientNotifier extends Notifier<int?> {
  @override
  int? build() => null;
  void select(int? id) => state = id;
}

final selectedPatientProvider = NotifierProvider<SelectedPatientNotifier, int?>(
  SelectedPatientNotifier.new,
);

final activePatientProvider = Provider<ActivePatient?>((ref) {
  final me = ref.watch(meProvider).value;
  if (me == null) return null;
  if (me.patient != null) return ActivePatient(name: me.patient!.firstName);
  if (me.linkedPatients.isEmpty) return null;
  final chosen = ref.watch(selectedPatientProvider);
  final p = me.linkedPatients.firstWhere(
    (x) => x.id == chosen,
    orElse: () => me.linkedPatients.first,
  );
  return ActivePatient(patientId: p.id, name: p.firstName, isCaregiver: true);
});

/// The newest plan for the active patient (the saved copy when offline).
final planProvider = FutureProvider<PlanView?>((ref) {
  final ap = ref.watch(activePatientProvider);
  if (ap == null) return null;
  return cachedRead(
    ref,
    CacheKind.plan,
    patientScope(ap.patientId),
    () => ref.read(repositoryProvider).plan(patientId: ap.patientId),
  );
});

/// The plan as med_core sees it (for closed-set scans and sig rendering).
final corePlanProvider = Provider<core.Plan?>((ref) {
  final v = ref.watch(planProvider).value;
  return v == null ? null : planToCore(v);
});

final historyProvider = FutureProvider<List<ScanHistoryEntry>>((ref) {
  final ap = ref.watch(activePatientProvider);
  if (ap == null) return const [];
  return cachedRead(
    ref,
    CacheKind.history,
    patientScope(ap.patientId),
    () => ref.read(repositoryProvider).history(patientId: ap.patientId),
  );
});

/// The schedule as last read from the server (or the saved copy).
final scheduleFromServerProvider = FutureProvider<List<ScheduleView>>((ref) {
  final ap = ref.watch(activePatientProvider);
  if (ap == null) return const [];
  return cachedRead(
    ref,
    CacheKind.schedule,
    patientScope(ap.patientId),
    () => ref.read(repositoryProvider).schedule(patientId: ap.patientId),
  );
});

/// The schedule with doses logged on this phone but not yet sent.
final scheduleProvider = FutureProvider<List<ScheduleView>>((ref) async {
  final views = await ref.watch(scheduleFromServerProvider.future);
  final outbox = await ref.watch(outboxProvider.future);
  return applyPendingDoses(views, [
    for (final e in outbox)
      if (e.op == OutboxOp.logDose) PendingDose.fromEntry(e),
  ]);
});

/// Standing "I don't plan to take this" declines (F12), by plan item id.
final declinesProvider = FutureProvider<Map<int, MedDecline>>((ref) async {
  final ap = ref.watch(activePatientProvider);
  if (ap == null) return const {};
  final list = await ref
      .read(repositoryProvider)
      .declines(patientId: ap.patientId);
  return {for (final d in list) d.planItemId: d};
});

/// Questions as last read from the server (or the saved copy).
final questionsFromServerProvider = FutureProvider<List<Question>>((ref) {
  final ap = ref.watch(activePatientProvider);
  if (ap == null) return const [];
  return cachedRead(
    ref,
    CacheKind.questions,
    patientScope(ap.patientId),
    () => ref.read(repositoryProvider).questions(patientId: ap.patientId),
  );
});

/// Server questions plus ones written on this phone and not yet sent
/// (those have no id; the list shows them as "Saved on this phone").
final questionsProvider = FutureProvider<List<Question>>((ref) async {
  final sent = await ref.watch(questionsFromServerProvider.future);
  final outbox = await ref.watch(outboxProvider.future);
  final ap = ref.watch(activePatientProvider);
  final me = ref.watch(meProvider).value;
  final patientId = ap?.patientId ?? me?.patient?.id ?? 0;
  return [
    for (final e in outbox.reversed)
      if (e.op == OutboxOp.addQuestion)
        if (PendingQuestion.fromEntry(e) case final q
            when q.patientId == ap?.patientId)
          Question(
            patientId: patientId,
            text: q.text,
            source: (ap?.isCaregiver ?? false) ? 'caregiver' : 'patient',
            status: QuestionStatus.open,
            createdAt: q.createdUtc,
          ),
    ...sent,
  ];
});

final linksProvider = FutureProvider<List<CareLink>>(
  (ref) => cachedRead(
    ref,
    CacheKind.links,
    'self',
    () => ref.read(repositoryProvider).links(),
  ),
);

/// Sends writes saved on the phone; screens re-read after each send.
final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(
    ref,
    onSynced: () => ref
      ..invalidate(scheduleFromServerProvider)
      ..invalidate(questionsFromServerProvider),
  ),
);

/// Re-fetches everything that depends on the server after a write.
/// Also sends anything waiting in the outbox.
void refreshAll(WidgetRef ref) {
  ref
    ..invalidate(planProvider)
    ..invalidate(historyProvider)
    ..invalidate(scheduleFromServerProvider)
    ..invalidate(declinesProvider)
    ..invalidate(questionsFromServerProvider);
  unawaited(ref.read(syncServiceProvider).flush());
}
