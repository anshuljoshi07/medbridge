import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:med_eval/med_eval.dart';
import 'package:synth_avs/synth_avs.dart';

/// Prints the A12 technical metrics. Exits 1 if any silent-wrong case is
/// found (with --strict, also if any other gate fails).
///
///   dart run tools/eval/bin/eval.dart                     # synthetic set
///   dart run tools/eval/bin/eval.dart --cases build/synth/cases
Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('seed', defaultsTo: '2026', help: 'Synthetic set seed.')
    ..addOption('patients', defaultsTo: '200', help: 'Synthetic patients.')
    ..addOption(
      'cases',
      help:
          'Folder of case JSON files (e.g. real-photo OCR exports) instead of the synthetic set.',
    )
    ..addOption('json', help: 'Also write the report as JSON to this file.')
    ..addFlag('strict', help: 'Fail on every gate, not only silent-wrong.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults opts;
  try {
    opts = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (opts.flag('help')) {
    stdout.writeln('eval: MedBridge A12 technical metrics\n\n${parser.usage}');
    return;
  }
  final List<EvalCase> cases;
  final String source;
  final dir = opts.option('cases');
  if (dir != null) {
    final files =
        Directory(dir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    cases = [
      for (final f in files)
        EvalCase.fromJson(
          jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
        ),
    ];
    source = '${cases.length} cases from $dir';
  } else {
    final seed = int.tryParse(opts.option('seed')!);
    final count = int.tryParse(opts.option('patients')!);
    if (seed == null || count == null || count < 1) {
      stderr.writeln('--seed and --patients must be whole numbers.');
      exit(64);
    }
    cases = [
      for (final pt in generateCorpus(seed: seed, patients: count)) ...pt.cases,
    ];
    source = 'synthetic set: $count patients, seed $seed';
  }
  final report = evaluate(cases, await loadShippedLexicon());
  stdout.write(_format(report, source));
  final jsonOut = opts.option('json');
  if (jsonOut != null) {
    File(jsonOut)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(report.toJson()),
      );
  }
  final failed =
      report.silentWrong.isNotEmpty ||
      (opts.flag('strict') && !report.allGatesPass);
  exitCode = failed ? 1 : 0;
}

String _pct(double x) => '${(x * 100).toStringAsFixed(1)}%';
String _mark(bool ok) => ok ? 'PASS' : 'FAIL';

String _format(EvalReport r, String source) {
  final b = StringBuffer()
    ..writeln('MedBridge eval (A12 technical metrics) — $source')
    ..writeln()
    ..writeln(
      'Bottles: ${r.labelCases}  (pre-filled ${r.labelPrefill}, '
      'highlighted ${r.labelHighlight}, sent to Unknown ${r.labelUnknown}, '
      'forced look-alike choice ${r.labelChoice})',
    )
    ..writeln(
      '  Drug + strength accuracy on confirmed scans  '
      '${_pct(r.labelAccuracy)}  (gate ≥ ${_pct(Gates.labelAccuracy)})  '
      '${_mark(r.labelAccuracy >= Gates.labelAccuracy)}',
    )
    ..writeln('Discharge summaries: ${r.avsCases}')
    ..writeln(
      '  AVS item F1  ${r.avsF1.toStringAsFixed(3)}  '
      '(precision ${r.avsPrecision.toStringAsFixed(3)}, '
      'recall ${r.avsRecall.toStringAsFixed(3)}; gate ≥ ${Gates.avsF1})  '
      '${_mark(r.avsF1 >= Gates.avsF1)}',
    )
    ..writeln(
      'Silent-wrong  ${r.silentWrong.length}  '
      '(rate ${_pct(r.silentWrongRate)}; gate = 0)  '
      '${_mark(r.silentWrong.isEmpty)}',
    );
  for (final s in r.silentWrong.take(20)) {
    b.writeln('  - $s');
  }
  b
    ..writeln(
      'Parse + reconcile per bottle, p95  '
      '${r.scanP95Ms.toStringAsFixed(1)} ms  '
      '(budget ${Gates.scanBudgetMs} ms; on-device OCR not included)  '
      '${_mark(r.scanP95Ms < Gates.scanBudgetMs)}',
    )
    ..writeln('Parse per AVS page, p95  ${r.avsP95Ms.toStringAsFixed(1)} ms')
    ..writeln()
    ..writeln(
      'Not measurable offline: SUS (usability study with adults 65+) '
      'and the deck metrics (readmissions, comprehension, clinic calls).',
    );
  return b.toString();
}
