import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a cached copy holds. Each is one server read, saved whole so the
/// app can show it again with no connection (A9.3 "fully usable offline").
enum CacheKind { me, plan, schedule, history, questions, links }

/// A write made on this phone that the server has not confirmed yet.
enum OutboxOp { logDose, addQuestion }

/// One row of `SyncOutbox(id, op, payloadJson, createdAt, tries)` (A9.3).
class OutboxEntry {
  const OutboxEntry({
    required this.id,
    required this.op,
    required this.payloadJson,
    required this.createdAtUtcMs,
    required this.tries,
  });

  final int id;
  final OutboxOp op;
  final String payloadJson;
  final int createdAtUtcMs;

  /// Failed send attempts so far (network failures are not counted).
  final int tries;
}

/// The phone's own store: cached server reads plus the outbox of writes
/// waiting to be sent. On phones it is an encrypted SQLite file whose key
/// lives in the Keychain / Keystore; on the web it lives in memory only.
///
/// Holds patient data, so [wipe] runs on sign-out.
abstract interface class LocalStore {
  /// The cached JSON for [kind] and [scope], or null if none was saved.
  Future<String?> read(CacheKind kind, String scope);

  /// Replaces the cached JSON for [kind] and [scope].
  Future<void> write(
    CacheKind kind,
    String scope,
    String json, {
    required int fetchedAtUtcMs,
  });

  /// Saves a write for later sending; resolves once it is stored.
  Future<int> enqueue(
    OutboxOp op,
    String payloadJson, {
    required int createdAtUtcMs,
  });

  /// Writes not yet confirmed by the server, oldest first.
  Future<List<OutboxEntry>> pending();

  /// [pending], re-emitted after every outbox change.
  Stream<List<OutboxEntry>> watchPending();

  /// Drops an entry the server has confirmed.
  Future<void> remove(int id);

  /// Records a failed (non-network) send attempt.
  Future<void> bumpTries(int id);

  /// Deletes every cached copy and outbox entry.
  Future<void> wipe();

  Future<void> close();
}

/// Overridden in `bootstrap()` with the opened store; tests use
/// `MemoryLocalStore`.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw UnimplementedError('override localStoreProvider in bootstrap'),
);
