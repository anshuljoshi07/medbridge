import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:synth_avs/synth_avs.dart';

/// Writes a synthetic eval set: one JSON per case, plus printable AVS PDFs
/// and label PNGs with `--images`.
///
///   dart run tools/synth_avs/bin/synth_avs.dart --out build/synth --images
Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('seed', defaultsTo: '2026', help: 'Random seed.')
    ..addOption('patients', defaultsTo: '200', help: 'Synthetic patients.')
    ..addOption('out', defaultsTo: 'build/synth', help: 'Output folder.')
    ..addFlag('images', help: 'Also render AVS PDF/PNG and label PNGs.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults opts;
  try {
    opts = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (opts.flag('help')) {
    stdout.writeln(
      'synth_avs: synthetic AVS + label eval set\n\n${parser.usage}',
    );
    return;
  }
  final seed = int.tryParse(opts.option('seed')!);
  final count = int.tryParse(opts.option('patients')!);
  if (seed == null || count == null || count < 1) {
    stderr.writeln('--seed and --patients must be whole numbers.');
    exit(64);
  }
  final out = Directory(opts.option('out')!);
  final cases = Directory(p.join(out.path, 'cases'))
    ..createSync(recursive: true);
  final images = opts.flag('images');
  final rnd = Random(seed);
  const json = JsonEncoder.withIndent(' ');
  var written = 0;
  for (final patient in generateCorpus(seed: seed, patients: count)) {
    for (final c in patient.cases) {
      File(
        p.join(cases.path, '${c.id}.json'),
      ).writeAsStringSync(json.convert(c.toJson()));
      written++;
    }
    if (!images) continue;
    final dir = Directory(p.join(out.path, 'print'))
      ..createSync(recursive: true);
    final avs = patient.avs;
    File(
      p.join(dir.path, '${avs.id}.pdf'),
    ).writeAsBytesSync(await renderAvsPdf(avs.cleanLines));
    File(
      p.join(dir.path, '${avs.id}.png'),
    ).writeAsBytesSync(renderAvsPng(avs.cleanLines, rnd));
    for (final b in patient.bottles) {
      final widest = b.frames.reduce((a, f) => f.length > a.length ? f : a);
      File(
        p.join(dir.path, '${b.id}.png'),
      ).writeAsBytesSync(renderLabelPng(widest, rnd));
    }
  }
  stdout.writeln(
    'Wrote $written cases for $count synthetic patients to ${out.path}',
  );
}
