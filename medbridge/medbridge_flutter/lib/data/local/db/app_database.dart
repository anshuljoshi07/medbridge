// The phone's SQLite schema (A9.3). Drift is imported only under
// lib/data/local/; the rest of the app sees LocalStore and value types.
import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// One cached server read per (kind, scope), stored whole as JSON.
@DataClassName('CachedDocRow')
class CachedDocs extends Table {
  TextColumn get kind => text()();
  TextColumn get scope => text()();
  TextColumn get json => text()();
  IntColumn get fetchedAtUtcMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {kind, scope};

  @override
  List<String> get customConstraints => const [
    "CHECK (kind IN ('me', 'plan', 'schedule', 'history', 'questions', "
        "'links'))",
    'CHECK (fetched_at_utc_ms >= 0)',
  ];

  @override
  bool get isStrict => true;
}

/// `SyncOutbox(id, op, payloadJson, createdAt, tries)`: writes made on the
/// phone, sent to the server oldest first.
@DataClassName('OutboxRow')
class SyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get op => text()();
  TextColumn get payloadJson => text()();
  IntColumn get createdAtUtcMs => integer()();
  IntColumn get tries => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => const [
    "CHECK (op IN ('logDose', 'addQuestion'))",
    'CHECK (tries >= 0)',
    'CHECK (created_at_utc_ms >= 0)',
  ];

  @override
  bool get isStrict => true;
}

@DriftDatabase(tables: [CachedDocs, SyncOutbox])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
