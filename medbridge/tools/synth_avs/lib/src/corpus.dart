import 'dart:math';

import 'package:synth_avs/src/catalog.dart';
import 'package:synth_avs/src/noise.dart';

/// One medicine line of a discharge plan, as the truth the parser must find.
class TruthItem {
  /// Creates a truth item.
  const TruthItem({
    required this.action,
    required this.ing,
    required this.strength,
  });

  /// Reads a truth item from JSON.
  factory TruthItem.fromJson(Map<String, Object?> j) => TruthItem(
    action: j['action']! as String,
    ing: j['ing']! as String,
    strength: j['strength']! as String,
  );

  /// `start`, `change`, `keep`, `hold` or `stop`.
  final String action;

  /// Ingredient (lower case).
  final String ing;

  /// Strength as printed, e.g. `50 mg`.
  final String strength;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'action': action,
    'ing': ing,
    'strength': strength,
  };
}

/// One evaluation case: OCR text plus the truth behind it.
sealed class EvalCase {
  const EvalCase({required this.id, required this.noise});

  /// Reads either kind of case from JSON (`kind`: `avs` or `label`).
  factory EvalCase.fromJson(Map<String, Object?> j) => switch (j['kind']) {
    'avs' => AvsCase.fromJson(j),
    'label' => LabelCase.fromJson(j),
    final k => throw FormatException('Unknown case kind: $k'),
  };

  /// Stable id, e.g. `p007-avs` or `p007-b3`.
  final String id;

  /// Per-character OCR error rate used to make the text (0 for real data).
  final double noise;

  /// JSON form.
  Map<String, Object?> toJson();
}

/// A discharge summary read by OCR.
final class AvsCase extends EvalCase {
  /// Creates an AVS case.
  const AvsCase({
    required super.id,
    required super.noise,
    required this.lines,
    required this.cleanLines,
    required this.truth,
  });

  /// Reads an AVS case from JSON.
  factory AvsCase.fromJson(Map<String, Object?> j) => AvsCase(
    id: j['id']! as String,
    noise: (j['noise'] as num?)?.toDouble() ?? 0,
    lines: _strings(j['lines']),
    cleanLines: _strings(j['cleanLines'] ?? j['lines']),
    truth: [
      for (final t in j['truth']! as List<Object?>)
        TruthItem.fromJson(t! as Map<String, Object?>),
    ],
  );

  /// OCR lines, top to bottom.
  final List<String> lines;

  /// The same page without OCR errors (what was printed).
  final List<String> cleanLines;

  /// Every medicine on the page.
  final List<TruthItem> truth;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'avs',
    'id': id,
    'noise': noise,
    'lines': lines,
    'cleanLines': cleanLines,
    'truth': [for (final t in truth) t.toJson()],
  };
}

/// A pill bottle read by OCR (several camera frames), scanned by a patient
/// whose confirmed plan is [planLines].
final class LabelCase extends EvalCase {
  /// Creates a label case.
  const LabelCase({
    required super.id,
    required super.noise,
    required this.frames,
    required this.planLines,
    required this.ing,
    required this.strength,
    required this.onPlan,
  });

  /// Reads a label case from JSON.
  factory LabelCase.fromJson(Map<String, Object?> j) => LabelCase(
    id: j['id']! as String,
    noise: (j['noise'] as num?)?.toDouble() ?? 0,
    frames: [for (final f in j['frames']! as List<Object?>) _strings(f)],
    planLines: _strings(j['planLines'] ?? const <Object?>[]),
    ing: j['ing']! as String,
    strength: j['strength']! as String,
    onPlan: j['onPlan'] as bool? ?? false,
  );

  /// OCR lines per camera frame.
  final List<List<String>> frames;

  /// The patient's discharge summary as printed (clean), for context.
  final List<String> planLines;

  /// True ingredient on the bottle.
  final String ing;

  /// True strength on the bottle, e.g. `50 mg`.
  final String strength;

  /// Whether the ingredient is on the patient's plan.
  final bool onPlan;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'label',
    'id': id,
    'noise': noise,
    'frames': frames,
    'planLines': planLines,
    'ing': ing,
    'strength': strength,
    'onPlan': onPlan,
  };
}

List<String> _strings(Object? v) => [
  for (final x in v! as List<Object?>) x! as String,
];

/// Everything generated for one synthetic patient.
class SynthPatient {
  /// Creates a patient bundle.
  const SynthPatient({required this.avs, required this.bottles});

  /// The discharge summary.
  final AvsCase avs;

  /// Bottles found at home.
  final List<LabelCase> bottles;

  /// Both kinds of case, AVS first.
  List<EvalCase> get cases => [avs, ...bottles];
}

/// OCR error rates the corpus cycles through: clean scans to rough ones.
const noiseLevels = [0.0, 0.02, 0.05, 0.08, 0.12];

const _actions = ['start', 'change', 'keep', 'hold', 'stop'];

const _headers = {
  'start': ['START taking these medications', 'New medications'],
  'change': ['CHANGE how you take these medications', 'Changed medications'],
  'keep': [
    'CONTINUE taking these medications',
    'Keep taking these medications',
  ],
  'hold': ['HOLD these medications', 'Pause taking these medications'],
  'stop': ['STOP taking these medications', 'Stopped medications'],
};

/// Generates [patients] synthetic patients from [seed]. Same seed, same
/// output, on every machine.
List<SynthPatient> generateCorpus({required int seed, required int patients}) =>
    [for (var i = 0; i < patients; i++) _patient(seed, i)];

SynthPatient _patient(int seed, int index) {
  final rnd = Random(seed * 100003 + index);
  final id = 'p${index.toString().padLeft(3, '0')}';
  final noise = noiseLevels[index % noiseLevels.length];
  final drugs = [...catalog]..shuffle(rnd);
  final count = 3 + rnd.nextInt(5);
  final plan = <(DrugSpec, TruthItem, SigSpec)>[];
  for (var k = 0; k < count; k++) {
    final d = drugs[k];
    final action = k == 0 ? 'stop' : _actions[rnd.nextInt(_actions.length)];
    final value = d.strengths[rnd.nextInt(d.strengths.length)];
    plan.add((
      d,
      TruthItem(action: action, ing: d.ing, strength: d.strengthText(value)),
      sigs[rnd.nextInt(sigs.length)],
    ));
  }
  final clean = _avsLines(plan, rnd, index);
  final avs = AvsCase(
    id: '$id-avs',
    noise: noise,
    lines: [for (final l in clean) ocrNoise(l, rnd, noise)],
    cleanLines: clean,
    truth: [for (final (_, t, _) in plan) t],
  );
  final bottles = <LabelCase>[];
  void bottle(DrugSpec d, String value, SigSpec sig, {required bool onPlan}) {
    final n = bottles.length;
    final frames = _labelFrames(d, value, sig, rnd, noise, n);
    bottles.add(
      LabelCase(
        id: '$id-b$n',
        noise: noise,
        frames: frames,
        planLines: clean,
        ing: d.ing,
        strength: d.strengthText(value),
        onPlan: onPlan,
      ),
    );
  }

  for (final (d, t, sig) in plan) {
    if (t.action == 'start' && rnd.nextBool()) continue; // not filled yet
    // A changed medicine often has the old strength at home.
    final old = d.strengths.where((s) => d.strengthText(s) != t.strength);
    final value = t.action == 'change' && old.isNotEmpty && rnd.nextBool()
        ? old.first
        : t.strength.split(' ').first;
    bottle(d, value, sig, onPlan: true);
  }
  // One or two bottles that are not on the plan.
  for (var k = 0; k < 1 + rnd.nextInt(2); k++) {
    final d = drugs[count + k];
    bottle(
      d,
      d.strengths[rnd.nextInt(d.strengths.length)],
      sigs[rnd.nextInt(sigs.length)],
      onPlan: false,
    );
  }
  return SynthPatient(avs: avs, bottles: bottles);
}

List<String> _avsLines(
  List<(DrugSpec, TruthItem, SigSpec)> plan,
  Random rnd,
  int index,
) {
  final lines = <String>[
    if (rnd.nextBool())
      'Sample General Hospital - After Visit Summary'
    else
      'After Visit Summary',
    'Patient: Test Patient ${index + 1}   Age: ${65 + rnd.nextInt(25)}',
    'Allergies: ${rnd.nextBool() ? 'Penicillin' : 'Sulfa'}',
  ];
  for (final action in _actions) {
    final group = plan.where((e) => e.$2.action == action).toList();
    if (group.isEmpty) continue;
    final variants = _headers[action]!;
    lines.add(variants[rnd.nextInt(variants.length)]);
    for (final (d, t, sig) in group) {
      final form = d.form == UnitForm.capsule ? 'capsule' : 'tablet';
      final short = d.form == UnitForm.capsule ? 'cap' : 'tab';
      lines.add('${d.display} ${t.strength} $form');
      if (action != 'stop') lines.add('Take 1 $short PO ${sig.avs}');
      if (action == 'hold') lines.add('until follow-up');
    }
  }
  lines
    ..add('Follow-up appointments')
    ..add('See your primary care doctor in 1 week');
  return lines;
}

List<List<String>> _labelFrames(
  DrugSpec d,
  String value,
  SigSpec sig,
  Random rnd,
  double noise,
  int n,
) {
  final cap = d.form == UnitForm.capsule;
  final formWord = cap
      ? (rnd.nextBool() ? 'CAPSULE' : 'CAP')
      : (rnd.nextBool() ? 'TABLET' : 'TAB');
  final label = [
    'SAMPLE PHARMACY  555-0100',
    'RX ${4400000 + rnd.nextInt(99999)}',
    '${d.display.toUpperCase()} $value ${d.unit.toUpperCase()} $formWord',
    'TAKE 1 ${cap ? 'CAPSULE' : 'TABLET'} BY MOUTH ${sig.label}',
    'QTY: 30   REFILLS: ${rnd.nextInt(4)}',
    'FILLED: 11/${(n + 1).toString().padLeft(2, '0')}/2026',
    'DR. A. SAMPLE',
  ];
  // Patients rotate the bottle: 1–5 frames, each seeing part of the label.
  final frames = 1 + rnd.nextInt(5);
  return [
    for (var f = 0; f < frames; f++)
      [
        for (final (i, l) in label.indexed)
          // The drug line is in most frames; other lines come and go.
          if ((i == 2 ? 0.85 : 0.7) > rnd.nextDouble()) ocrNoise(l, rnd, noise),
      ],
  ];
}
