import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../drift_store.dart';
import '../local_store.dart';
import 'app_database.dart';
import 'connection.dart';

const _keyName = 'medbridge.localdb.key.v1';
const _fileName = 'medbridge_local.sqlite';

/// Opens the phone's encrypted store. The key is made once with a secure
/// random source and kept in the Keychain / Keystore.
///
/// If the file can't be opened with the stored key (for example the key
/// was lost while the file was restored from a backup), the file is
/// deleted and a fresh one made: it holds copies of server data plus
/// unsent writes, and the copies come back on the next sync.
Future<LocalStore> openLocalStore() async {
  const storage = FlutterSecureStorage();
  var key = await storage.read(key: _keyName);
  if (key == null) {
    key = _newKey();
    await storage.write(key: _keyName, value: key);
  }
  final dir = await getApplicationSupportDirectory();
  final file = File(p.join(dir.path, _fileName));
  try {
    return await _open(file, key);
  } on Object catch (e) {
    debugPrint('Local store unreadable, starting fresh: ${e.runtimeType}');
    for (final suffix in const ['', '-wal', '-shm']) {
      final f = File('${file.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    return _open(file, key);
  }
}

Future<LocalStore> _open(File file, String key) async {
  final db = AppDatabase(openEncrypted(file, key));
  // Touch the database now so a bad key fails here, inside the try.
  await db.customSelect('SELECT 1').get();
  return DriftLocalStore(db);
}

String _newKey() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 32; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
