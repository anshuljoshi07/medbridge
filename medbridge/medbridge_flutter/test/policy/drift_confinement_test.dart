import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Drift and sqlite3 stay inside lib/data/local/: everything else works with
// LocalStore and value types, so screens never depend on table shapes and
// the web build (no dart:ffi) never pulls them in except via the
// conditional export.
void main() {
  test('package:drift and package:sqlite3 are imported only under '
      'lib/data/local/', () {
    final import = RegExp(
      r'''^\s*(?:import|export)\s+['"](package:(?:drift|sqlite3)/[^'"]*)['"]''',
      multiLine: true,
    );
    final comment = RegExp(r'//[^\n]*');
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/data/local/')) continue;
      final code = f.readAsStringSync().replaceAll(comment, '');
      for (final m in import.allMatches(code)) {
        offenders.add('$path: ${m.group(1)}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Use LocalStore instead of Drift outside lib/data/local/:\n'
          '${offenders.join('\n')}',
    );
  });
}
