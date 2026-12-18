import 'package:med_core/med_core.dart';
import 'package:med_eval/med_eval.dart';
import 'package:synth_avs/synth_avs.dart';
import 'package:test/test.dart';

void main() {
  late Lexicon lexicon;
  setUpAll(() async => lexicon = await loadShippedLexicon());

  test('a small synthetic set has no silent-wrong reads', () {
    final cases = [
      for (final p in generateCorpus(seed: 5, patients: 15)) ...p.cases,
    ];
    final r = evaluate(cases, lexicon);
    expect(r.avsCases, 15);
    expect(r.labelCases, greaterThan(15));
    expect(r.silentWrong, isEmpty);
    expect(r.labelAccuracy, greaterThan(0.9));
  });

  test('a confident wrong bottle read is reported as silent-wrong', () {
    // The label clearly says atorvastatin 40 mg; the truth claims 20 mg.
    const lie = LabelCase(
      id: 'planted',
      noise: 0,
      frames: [
        ['ATORVASTATIN 40 MG TABLET', 'TAKE 1 TABLET BY MOUTH DAILY'],
        ['ATORVASTATIN 40 MG TABLET', 'TAKE 1 TABLET BY MOUTH DAILY'],
      ],
      planLines: [],
      ing: 'atorvastatin',
      strength: '20 mg',
      onPlan: false,
    );
    final r = evaluate([lie], lexicon);
    expect(r.silentWrong.single.caseId, 'planted');
    expect(r.allGatesPass, isFalse);
  });

  test('an AVS medicine filed nowhere is reported as dropped', () {
    const page = AvsCase(
      id: 'dropped',
      noise: 0,
      lines: ['Follow-up appointments'],
      cleanLines: ['Follow-up appointments'],
      truth: [TruthItem(action: 'stop', ing: 'lisinopril', strength: '10 mg')],
    );
    final r = evaluate([page], lexicon);
    expect(r.silentWrong.single.detail, contains('dropped'));
  });
}
