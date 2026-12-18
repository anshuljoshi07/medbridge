import 'package:drift/drift.dart';

import 'db/app_database.dart';
import 'local_store.dart';

/// [LocalStore] over the encrypted SQLite file. Each method is one
/// statement or one transaction; watched outbox reads re-emit after commit.
class DriftLocalStore implements LocalStore {
  DriftLocalStore(this._db);
  final AppDatabase _db;

  @override
  Future<String?> read(CacheKind kind, String scope) async {
    final row =
        await (_db.select(_db.cachedDocs)..where(
              (t) => t.kind.equals(kind.name) & t.scope.equals(scope),
            ))
            .getSingleOrNull();
    return row?.json;
  }

  @override
  Future<void> write(
    CacheKind kind,
    String scope,
    String json, {
    required int fetchedAtUtcMs,
  }) => _db
      .into(_db.cachedDocs)
      .insertOnConflictUpdate(
        CachedDocsCompanion.insert(
          kind: kind.name,
          scope: scope,
          json: json,
          fetchedAtUtcMs: fetchedAtUtcMs,
        ),
      );

  @override
  Future<int> enqueue(
    OutboxOp op,
    String payloadJson, {
    required int createdAtUtcMs,
  }) => _db
      .into(_db.syncOutbox)
      .insert(
        SyncOutboxCompanion.insert(
          op: op.name,
          payloadJson: payloadJson,
          createdAtUtcMs: createdAtUtcMs,
        ),
      );

  SimpleSelectStatement<$SyncOutboxTable, OutboxRow> get _pendingQuery =>
      _db.select(_db.syncOutbox)..orderBy([(t) => OrderingTerm.asc(t.id)]);

  @override
  Future<List<OutboxEntry>> pending() async =>
      (await _pendingQuery.get()).map(_toEntry).toList();

  @override
  Stream<List<OutboxEntry>> watchPending() =>
      _pendingQuery.watch().map((rows) => rows.map(_toEntry).toList());

  @override
  Future<void> remove(int id) =>
      (_db.delete(_db.syncOutbox)..where((t) => t.id.equals(id))).go();

  @override
  Future<void> bumpTries(int id) => _db.customUpdate(
    'UPDATE sync_outbox SET tries = tries + 1 WHERE id = ?',
    variables: [Variable.withInt(id)],
    updates: {_db.syncOutbox},
  );

  @override
  Future<void> wipe() => _db.transaction(() async {
    await _db.delete(_db.cachedDocs).go();
    await _db.delete(_db.syncOutbox).go();
  });

  @override
  Future<void> close() => _db.close();

  static OutboxEntry _toEntry(OutboxRow r) => OutboxEntry(
    id: r.id,
    op: OutboxOp.values.byName(r.op),
    payloadJson: r.payloadJson,
    createdAtUtcMs: r.createdAtUtcMs,
    tries: r.tries,
  );
}
