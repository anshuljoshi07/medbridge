import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

/// Opens the encrypted database file at [file] with a 32-byte key given as
/// 64 hex characters (A11: "SQLCipher DB; key in Keychain / Keystore").
///
/// The build uses SQLite3MultipleCiphers (see the `hooks:` section of the
/// workspace pubspec). Opening fails loudly if plain SQLite was loaded
/// instead, so the file is never written unencrypted.
QueryExecutor openEncrypted(File file, String keyHex) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex)) {
    throw ArgumentError('database key must be 64 lowercase hex characters');
  }
  return NativeDatabase.createInBackground(
    file,
    setup: (Database raw) {
      // The key must come before anything else touches the file.
      raw.execute("PRAGMA hexkey = '$keyHex';");
      final cipher = raw.select('PRAGMA cipher;');
      if (cipher.isEmpty || '${cipher.first.values.first}'.isEmpty) {
        throw StateError('SQLite without encryption was loaded; refusing');
      }
      // Fails here, not later, when the key does not match the file.
      raw
        ..select('SELECT count(*) FROM sqlite_master;')
        // Per-connection settings: set on every open.
        ..execute('PRAGMA journal_mode = WAL;')
        ..execute('PRAGMA synchronous = FULL;')
        ..execute('PRAGMA foreign_keys = ON;')
        ..execute('PRAGMA busy_timeout = 5000;');
    },
  );
}
