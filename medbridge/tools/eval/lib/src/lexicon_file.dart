import 'dart:io';
import 'dart:isolate';

import 'package:med_core/med_core.dart';

/// Loads the RxNorm lexicon shipped in med_core's assets.
Future<Lexicon> loadShippedLexicon() async {
  final lib = await Isolate.resolvePackageUri(
    Uri.parse('package:med_core/med_core.dart'),
  );
  if (lib == null) throw StateError('med_core is not resolvable');
  final tsv = File.fromUri(lib.resolve('../assets/lexicon.tsv'));
  return Lexicon.fromTsv(await tsv.readAsString());
}
