import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:medbridge/data/local/db/app_database.dart';
import 'package:medbridge/data/local/db/connection.dart';
import 'package:medbridge/data/local/drift_store.dart';
import 'package:medbridge/data/local/local_store.dart';
import 'package:medbridge/data/local/memory_store.dart';

final _key = 'ab' * 32;
final _otherKey = 'cd' * 32;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mb_store_'));
  tearDown(() => dir.deleteSync(recursive: true));

  File dbFile() => File('${dir.path}/t.sqlite');
  DriftLocalStore openDrift([String? key]) =>
      DriftLocalStore(AppDatabase(openEncrypted(dbFile(), key ?? _key)));

  // The same contract for both stores.
  final stores = <String, LocalStore Function()>{
    'drift (encrypted file)': () => openDrift(),
    'memory': MemoryLocalStore.new,
  };
  for (final MapEntry(key: name, value: make) in stores.entries) {
    group(name, () {
      test('cache round-trips and replaces per kind + scope', () async {
        final s = make();
        await s.write(CacheKind.plan, 'self', '{"a":1}', fetchedAtUtcMs: 1);
        await s.write(CacheKind.plan, 'self', '{"a":2}', fetchedAtUtcMs: 2);
        await s.write(CacheKind.plan, 'p:7', '{"b":1}', fetchedAtUtcMs: 2);
        expect(await s.read(CacheKind.plan, 'self'), '{"a":2}');
        expect(await s.read(CacheKind.plan, 'p:7'), '{"b":1}');
        expect(await s.read(CacheKind.schedule, 'self'), isNull);
        await s.close();
      });

      test('outbox keeps order, counts tries, removes', () async {
        final s = make();
        final a = await s.enqueue(OutboxOp.logDose, 'a', createdAtUtcMs: 1);
        final b = await s.enqueue(
          OutboxOp.addQuestion,
          'b',
          createdAtUtcMs: 2,
        );
        await s.bumpTries(a);
        expect([for (final e in await s.pending()) e.payloadJson], ['a', 'b']);
        expect((await s.pending()).first.tries, 1);
        await s.remove(a);
        expect([for (final e in await s.pending()) e.id], [b]);
        await s.close();
      });

      test('watchPending re-emits after a write', () async {
        final s = make();
        final lengths = s.watchPending().map((l) => l.length);
        final expectation = expectLater(lengths, emitsThrough(1));
        await s.enqueue(OutboxOp.logDose, 'x', createdAtUtcMs: 1);
        await expectation;
        await s.close();
      });

      test('wipe removes cached copies and outbox', () async {
        final s = make();
        await s.write(CacheKind.me, 'last', '{}', fetchedAtUtcMs: 1);
        await s.enqueue(OutboxOp.logDose, 'x', createdAtUtcMs: 1);
        await s.wipe();
        expect(await s.read(CacheKind.me, 'last'), isNull);
        expect(await s.pending(), isEmpty);
        await s.close();
      });
    });
  }

  group('encryption at rest', () {
    test('the file has no plain SQLite header and no plain text', () async {
      final s = openDrift();
      await s.write(
        CacheKind.plan,
        'self',
        '{"name":"metoprolol succinate"}',
        fetchedAtUtcMs: 1,
      );
      await s.close();
      final bytes = dbFile().readAsBytesSync();
      expect(
        ascii.decode(bytes.sublist(0, 15), allowInvalid: true),
        isNot('SQLite format 3'),
      );
      expect(latin1.decode(bytes).contains('metoprolol'), isFalse);
    });

    test('the wrong key cannot open it; the right key can', () async {
      final s = openDrift();
      await s.write(CacheKind.me, 'last', '{"x":1}', fetchedAtUtcMs: 1);
      await s.close();

      final wrong = openDrift(_otherKey);
      await expectLater(wrong.read(CacheKind.me, 'last'), throwsA(anything));
      await wrong.close().catchError((Object _) {});

      final right = openDrift();
      expect(await right.read(CacheKind.me, 'last'), '{"x":1}');
      await right.close();
    });

    test('schema rejects an unknown outbox op', () async {
      final db = AppDatabase(openEncrypted(dbFile(), _key));
      await expectLater(
        db.customStatement(
          "INSERT INTO sync_outbox (op, payload_json, created_at_utc_ms) "
          "VALUES ('deleteEverything', '{}', 1)",
        ),
        throwsA(anything),
      );
      await db.close();
    });
  });
}
