import 'package:med_core/med_core.dart';
import 'package:synth_avs/synth_avs.dart';

/// A12 technical gates.
abstract final class Gates {
  /// Drug + strength accuracy on confirmed scans.
  static const labelAccuracy = 0.95;

  /// AVS item-level F1.
  static const avsF1 = 0.90;

  /// Parse + reconcile budget for one bottle, in milliseconds. The OCR
  /// itself runs on the phone and is not part of this number.
  static const scanBudgetMs = 2000;
}

/// One case the parser got wrong without asking anyone to check it.
class SilentWrong {
  /// Creates a record.
  const SilentWrong(this.caseId, this.detail);

  /// Case id, e.g. `p007-b3`.
  final String caseId;

  /// What was read versus the truth.
  final String detail;

  @override
  String toString() => '$caseId: $detail';
}

/// Every A12 technical metric the eval can measure offline.
class EvalReport {
  /// Creates a report.
  const EvalReport({
    required this.labelCases,
    required this.labelPresented,
    required this.labelCorrect,
    required this.labelPrefill,
    required this.labelHighlight,
    required this.labelUnknown,
    required this.labelChoice,
    required this.avsCases,
    required this.avsTruthItems,
    required this.avsParsedItems,
    required this.avsMatchedItems,
    required this.silentWrong,
    required this.scanP95Ms,
    required this.avsP95Ms,
  });

  /// Bottle cases evaluated.
  final int labelCases;

  /// Bottles shown to the patient to confirm (not routed to Unknown).
  final int labelPresented;

  /// Presented bottles whose drug and strength were right.
  final int labelCorrect;

  /// Reads pre-filled on the confirm screen (confidence ≥ confHigh).
  final int labelPrefill;

  /// Reads shown with the doubtful field highlighted.
  final int labelHighlight;

  /// Reads sent to Unknown (`LOW_CONFIDENCE`).
  final int labelUnknown;

  /// Reads that forced a look-alike (LASA) choice.
  final int labelChoice;

  /// AVS cases evaluated.
  final int avsCases;

  /// AVS items in the truth.
  final int avsTruthItems;

  /// AVS items the parser produced.
  final int avsParsedItems;

  /// Parsed items matching a truth item (action + drug + strength).
  final int avsMatchedItems;

  /// Wrong results nobody was asked to check. Must be empty.
  final List<SilentWrong> silentWrong;

  /// 95th-percentile parse + reconcile time per bottle, in milliseconds.
  final double scanP95Ms;

  /// 95th-percentile parse time per AVS page, in milliseconds.
  final double avsP95Ms;

  /// Drug + strength accuracy on confirmed scans.
  double get labelAccuracy =>
      labelPresented == 0 ? 0 : labelCorrect / labelPresented;

  /// AVS item precision.
  double get avsPrecision =>
      avsParsedItems == 0 ? 0 : avsMatchedItems / avsParsedItems;

  /// AVS item recall.
  double get avsRecall =>
      avsTruthItems == 0 ? 0 : avsMatchedItems / avsTruthItems;

  /// AVS item-level F1.
  double get avsF1 {
    final p = avsPrecision;
    final r = avsRecall;
    return p + r == 0 ? 0 : 2 * p * r / (p + r);
  }

  /// Silent-wrong rate over every bottle and AVS item.
  double get silentWrongRate {
    final total = labelCases + avsTruthItems;
    return total == 0 ? 0 : silentWrong.length / total;
  }

  /// Whether every measurable gate passes.
  bool get allGatesPass =>
      silentWrong.isEmpty &&
      labelAccuracy >= Gates.labelAccuracy &&
      avsF1 >= Gates.avsF1 &&
      scanP95Ms < Gates.scanBudgetMs;

  /// JSON form, for CI artifacts.
  Map<String, Object?> toJson() => {
    'labelCases': labelCases,
    'labelPresented': labelPresented,
    'labelAccuracy': labelAccuracy,
    'bands': {
      'prefill': labelPrefill,
      'highlight': labelHighlight,
      'unknown': labelUnknown,
      'forcedChoice': labelChoice,
    },
    'avsCases': avsCases,
    'avsPrecision': avsPrecision,
    'avsRecall': avsRecall,
    'avsF1': avsF1,
    'silentWrong': silentWrong.length,
    'silentWrongRate': silentWrongRate,
    'silentWrongCases': [for (final s in silentWrong) s.toString()],
    'scanP95Ms': scanP95Ms,
    'avsP95Ms': avsP95Ms,
    'allGatesPass': allGatesPass,
  };
}

/// Runs the shipped med_core parsers and reconciler over [cases].
///
/// Pure apart from timing: the same cases always give the same counts.
EvalReport evaluate(
  List<EvalCase> cases,
  Lexicon lexicon, {
  RuleSet? rules,
}) {
  final rs = rules ?? ShippedRules.ruleSet;
  final config = rs.config;
  final silent = <SilentWrong>[];
  final scanMs = <double>[];
  final avsMs = <double>[];
  final planCache = <String, Plan>{};
  var labelCases = 0;
  var presented = 0;
  var correct = 0;
  var prefill = 0;
  var highlight = 0;
  var unknown = 0;
  var choice = 0;
  var avsCases = 0;
  var truthItems = 0;
  var parsedItems = 0;
  var matched = 0;

  PlanDraft parsePage(List<String> lines) => parseAvs(
    [for (final l in lines) OcrLine(l)],
    lexicon,
    ShippedRules.avsRules,
    ShippedRules.sigRules,
    config,
  );

  for (final c in cases) {
    switch (c) {
      case AvsCase():
        avsCases++;
        final watch = Stopwatch()..start();
        final draft = parsePage(c.lines);
        avsMs.add(watch.elapsedMicroseconds / 1000);
        final result = _scoreAvs(c, draft, config);
        truthItems += c.truth.length;
        parsedItems += draft.items.length;
        matched += result.matched;
        silent.addAll(result.silent);
      case LabelCase():
        labelCases++;
        final ctx = planCache.putIfAbsent(
          c.planLines.join('\n'),
          () => _planOf(parsePage(c.planLines)),
        );
        final watch = Stopwatch()..start();
        final draft = parseLabel(
          [
            for (final f in c.frames) OcrFrame([for (final l in f) OcrLine(l)]),
          ],
          lexicon,
          ctx,
          rs,
          ShippedRules.sigRules,
        );
        reconcileWithSafety(ctx, draft.toScan(confirmed: true), rs);
        scanMs.add(watch.elapsedMicroseconds / 1000);
        final band = confBand(draft.conf, config);
        if (draft.needsChoice) choice++;
        switch (band) {
          case ConfBand.prefill:
            prefill++;
          case ConfBand.highlight:
            highlight++;
          case ConfBand.unknown:
            unknown++;
        }
        if (band == ConfBand.unknown) continue;
        presented++;
        final right = _labelRight(c, draft);
        if (right) correct++;
        if (!right && band == ConfBand.prefill && !draft.needsChoice) {
          silent.add(
            SilentWrong(
              c.id,
              'read "${draft.name} ${draft.strength?.display ?? '?'}" '
              '(conf ${draft.conf}), truth "${c.ing} ${c.strength}"',
            ),
          );
        }
    }
  }
  return EvalReport(
    labelCases: labelCases,
    labelPresented: presented,
    labelCorrect: correct,
    labelPrefill: prefill,
    labelHighlight: highlight,
    labelUnknown: unknown,
    labelChoice: choice,
    avsCases: avsCases,
    avsTruthItems: truthItems,
    avsParsedItems: parsedItems,
    avsMatchedItems: matched,
    silentWrong: silent,
    scanP95Ms: _p95(scanMs),
    avsP95Ms: _p95(avsMs),
  );
}

Plan _planOf(PlanDraft d) =>
    Plan(id: 'eval', items: d.items, allergies: d.allergies);

bool _labelRight(LabelCase c, ScanDraft d) {
  final strengthOk = d.strength == Strength.tryParse(c.strength);
  if (d.needsChoice) {
    // The patient picks between the candidates: right if the truth is one.
    return strengthOk && d.candidates.any((m) => m.entry.ings.contains(c.ing));
  }
  return strengthOk && d.ings.contains(c.ing);
}

({int matched, List<SilentWrong> silent}) _scoreAvs(
  AvsCase c,
  PlanDraft d,
  RuleConfig config,
) {
  String key(String action, String ing, String strength) =>
      '$action|$ing|${Strength.tryParse(strength)?.display ?? strength}';
  final truth = [for (final t in c.truth) key(t.action, t.ing, t.strength)];
  final remaining = [...truth];
  final silent = <SilentWrong>[];
  var matched = 0;
  var doubtfulExtra = false;
  for (final item in d.items) {
    final hit = [
      for (final ing in item.ings)
        key(item.action.name, ing, item.strength?.display ?? ''),
    ].firstWhere(remaining.contains, orElse: () => '');
    if (hit.isNotEmpty) {
      remaining.remove(hit);
      matched++;
    } else if (item.conf < config.confHigh) {
      // Shown highlighted, with its source line, for a person to check.
      doubtfulExtra = true;
    } else {
      silent.add(
        SilentWrong(
          c.id,
          'confident AVS item "${item.action.name} ${item.name} '
          '${item.strength?.display ?? '?'}" (conf ${item.conf}) is not on '
          'the page',
        ),
      );
    }
  }
  // A medicine that vanished with nothing listed under "Lines we couldn't
  // read", and no highlighted item that could be it, is never shown to
  // anyone. (One shown under the wrong action or strength is on screen for
  // review; the check above covers confidence.)
  final shown = {for (final i in d.items) ...i.ings};
  if (d.unrecognized.isEmpty && !doubtfulExtra) {
    for (final miss in remaining) {
      if (shown.contains(miss.split('|')[1])) continue;
      silent.add(SilentWrong(c.id, 'dropped "$miss" with no unread lines'));
    }
  }
  return (matched: matched, silent: silent);
}

double _p95(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  return s[((s.length - 1) * 0.95).round()];
}
