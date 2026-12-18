import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:medbridge_client/medbridge_client.dart';

import '../core/providers.dart';
import 'local/local_store.dart';
import 'med_repository.dart';

/// Whether the last server call got through. Drives the offline note; it
/// never blocks anything (A13 "Offline is normal").
class OnlineNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool online) {
    if (state != online) state = online;
  }
}

final onlineProvider = NotifierProvider<OnlineNotifier, bool>(
  OnlineNotifier.new,
);

/// True when [e] means "no connection" rather than "the server said no".
bool isOffline(Object e) => e is ServerpodClientNetworkException;

final _protocol = Protocol();

/// Server first; on success the result is saved on the phone. With no
/// connection, the saved copy is returned instead (or the error, when
/// nothing was ever saved).
Future<T> cachedRead<T>(
  Ref ref,
  CacheKind kind,
  String scope,
  Future<T> Function() fetch,
) async {
  final store = ref.read(localStoreProvider);
  try {
    final value = await fetch();
    ref.read(onlineProvider.notifier).set(true);
    await store.write(
      kind,
      scope,
      SerializationManager.encode(value),
      fetchedAtUtcMs: ref.read(clockProvider).now().millisecondsSinceEpoch,
    );
    return value;
  } on Object catch (e) {
    if (!isOffline(e)) rethrow;
    ref.read(onlineProvider.notifier).set(false);
    final saved = await store.read(kind, scope);
    if (saved == null) rethrow;
    return _protocol.decode<T>(saved);
  }
}

/// Cache scope for one patient's data: own profile or a linked patient.
String patientScope(int? patientId) =>
    patientId == null ? 'self' : 'p:$patientId';

/// A dose logged on this phone and not yet confirmed by the server.
class PendingDose {
  const PendingDose(this.scheduleId, this.dueUtc, this.state, this.loggedUtc);
  final int scheduleId;
  final DateTime dueUtc;
  final DoseState state;
  final DateTime loggedUtc;

  String toJson() => jsonEncode({
    'scheduleId': scheduleId,
    'dueAtUtcMs': dueUtc.millisecondsSinceEpoch,
    'state': state.name,
  });

  static PendingDose fromEntry(OutboxEntry e) {
    final m = jsonDecode(e.payloadJson) as Map<String, Object?>;
    return PendingDose(
      m['scheduleId']! as int,
      DateTime.fromMillisecondsSinceEpoch(m['dueAtUtcMs']! as int, isUtc: true),
      DoseState.values.byName(m['state']! as String),
      DateTime.fromMillisecondsSinceEpoch(e.createdAtUtcMs, isUtc: true),
    );
  }
}

/// A question written on this phone and not yet sent.
class PendingQuestion {
  const PendingQuestion(this.text, this.patientId, this.createdUtc);
  final String text;
  final int? patientId;
  final DateTime createdUtc;

  String toJson() => jsonEncode({'text': text, 'patientId': patientId});

  static PendingQuestion fromEntry(OutboxEntry e) {
    final m = jsonDecode(e.payloadJson) as Map<String, Object?>;
    return PendingQuestion(
      m['text']! as String,
      m['patientId'] as int?,
      DateTime.fromMillisecondsSinceEpoch(e.createdAtUtcMs, isUtc: true),
    );
  }
}

/// The schedule as the patient should see it: the server's copy with this
/// phone's unsent doses laid over it (derived on read, never stored).
List<ScheduleView> applyPendingDoses(
  List<ScheduleView> views,
  List<PendingDose> pending,
) {
  if (pending.isEmpty) return views;
  return [
    for (final v in views)
      () {
        final mine = pending.where((p) => p.scheduleId == v.schedule.id);
        if (mine.isEmpty) return v;
        final events = [...v.events];
        for (final p in mine) {
          final event = DoseEvent(
            scheduleId: p.scheduleId,
            dueAt: p.dueUtc,
            state: p.state,
            loggedAt: p.loggedUtc,
          );
          final i = events.indexWhere(
            (e) => e.dueAt.toUtc().isAtSameMomentAs(p.dueUtc),
          );
          if (i < 0) {
            events.add(event);
          } else {
            events[i] = event.copyWith(id: events[i].id);
          }
        }
        return v.copyWith(events: events);
      }(),
  ];
}

/// Writes made on the phone, oldest first.
final outboxProvider = StreamProvider<List<OutboxEntry>>(
  (ref) => ref.watch(localStoreProvider).watchPending(),
);

/// Sends the outbox. Every write is saved on the phone first, so a dose
/// logged with no signal is kept and sent later, in order.
class SyncService {
  SyncService(this._ref, {required this.onSynced});
  final Ref _ref;

  /// Called after something was sent, so screens re-read the server.
  final void Function() onSynced;
  Future<void>? _running;

  LocalStore get _store => _ref.read(localStoreProvider);
  int get _nowMs => _ref.read(clockProvider).now().millisecondsSinceEpoch;

  /// Saves a Taken / Skip on the phone, then tries to send it.
  Future<void> logDose(int scheduleId, DateTime dueUtc, DoseState s) async {
    final now = DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true);
    await _store.enqueue(
      OutboxOp.logDose,
      PendingDose(scheduleId, dueUtc.toUtc(), s, now).toJson(),
      createdAtUtcMs: _nowMs,
    );
    unawaited(flush());
  }

  /// Saves a question on the phone, then tries to send it.
  Future<void> addQuestion(String text, {int? patientId}) async {
    await _store.enqueue(
      OutboxOp.addQuestion,
      PendingQuestion(
        text,
        patientId,
        DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ).toJson(),
      createdAtUtcMs: _nowMs,
    );
    unawaited(flush());
  }

  /// Sends what is waiting. Stops at the first network failure (the rest
  /// would fail too); a request the server rejects is kept and counted,
  /// never silently dropped.
  ///
  /// One pass runs at a time. A request that arrives while a pass is
  /// running (a write saved mid-send) gets one more pass after it.
  Future<void> flush() {
    final running = _running;
    if (running != null) {
      return _again ??= running.then((_) {
        _again = null;
        return flush();
      });
    }
    return _running = _flush().whenComplete(() => _running = null);
  }

  Future<void>? _again;

  Future<void> _flush() async {
    final repo = _ref.read(repositoryProvider);
    var sent = 0;
    for (final e in await _store.pending()) {
      try {
        switch (e.op) {
          case OutboxOp.logDose:
            final p = PendingDose.fromEntry(e);
            await repo.logDose(p.scheduleId, p.dueUtc, p.state);
          case OutboxOp.addQuestion:
            final q = PendingQuestion.fromEntry(e);
            await repo.addQuestion(q.text, patientId: q.patientId);
        }
        await _store.remove(e.id);
        sent++;
        _ref.read(onlineProvider.notifier).set(true);
      } on Object catch (err) {
        if (isOffline(err)) {
          _ref.read(onlineProvider.notifier).set(false);
          break;
        }
        debugPrint('Outbox ${e.op.name} rejected: ${err.runtimeType}');
        await _store.bumpTries(e.id);
      }
    }
    if (sent > 0) onSynced();
  }
}
