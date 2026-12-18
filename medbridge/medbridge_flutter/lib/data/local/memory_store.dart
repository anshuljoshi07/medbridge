import 'dart:async';

import 'local_store.dart';

/// A [LocalStore] kept in memory: used on the web (where nothing is kept
/// on the device after the tab closes) and in tests.
class MemoryLocalStore implements LocalStore {
  final Map<(CacheKind, String), String> _docs = {};
  final List<OutboxEntry> _outbox = [];
  final StreamController<List<OutboxEntry>> _changes =
      StreamController.broadcast();
  int _nextId = 1;

  @override
  Future<String?> read(CacheKind kind, String scope) async =>
      _docs[(kind, scope)];

  @override
  Future<void> write(
    CacheKind kind,
    String scope,
    String json, {
    required int fetchedAtUtcMs,
  }) async => _docs[(kind, scope)] = json;

  @override
  Future<int> enqueue(
    OutboxOp op,
    String payloadJson, {
    required int createdAtUtcMs,
  }) async {
    final id = _nextId++;
    _outbox.add(
      OutboxEntry(
        id: id,
        op: op,
        payloadJson: payloadJson,
        createdAtUtcMs: createdAtUtcMs,
        tries: 0,
      ),
    );
    _emit();
    return id;
  }

  @override
  Future<List<OutboxEntry>> pending() async => List.unmodifiable(_outbox);

  @override
  Stream<List<OutboxEntry>> watchPending() async* {
    yield List.unmodifiable(_outbox);
    yield* _changes.stream;
  }

  @override
  Future<void> remove(int id) async {
    _outbox.removeWhere((e) => e.id == id);
    _emit();
  }

  @override
  Future<void> bumpTries(int id) async {
    final i = _outbox.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final e = _outbox[i];
    _outbox[i] = OutboxEntry(
      id: e.id,
      op: e.op,
      payloadJson: e.payloadJson,
      createdAtUtcMs: e.createdAtUtcMs,
      tries: e.tries + 1,
    );
    _emit();
  }

  @override
  Future<void> wipe() async {
    _docs.clear();
    _outbox.clear();
    _emit();
  }

  @override
  Future<void> close() => _changes.close();

  void _emit() => _changes.add(List.unmodifiable(_outbox));
}
