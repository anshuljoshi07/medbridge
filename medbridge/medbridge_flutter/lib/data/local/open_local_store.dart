// Picks the encrypted SQLite store on phones and the in-memory one on the
// web (dart:ffi is not available there).
export 'db/open_web.dart' if (dart.library.io) 'db/open_native.dart';
