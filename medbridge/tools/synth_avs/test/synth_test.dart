import 'dart:convert';
import 'dart:math';

import 'package:synth_avs/synth_avs.dart';
import 'package:test/test.dart';

void main() {
  test('the same seed gives the same corpus', () {
    String dump(int seed) => jsonEncode([
      for (final p in generateCorpus(seed: seed, patients: 10))
        for (final c in p.cases) c.toJson(),
    ]);
    expect(dump(7), dump(7));
    expect(dump(7), isNot(dump(8)));
  });

  test('every case survives a JSON round trip', () {
    for (final p in generateCorpus(seed: 1, patients: 5)) {
      for (final c in p.cases) {
        final back = EvalCase.fromJson(
          jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>,
        );
        expect(jsonEncode(back.toJson()), jsonEncode(c.toJson()));
      }
    }
  });

  test('truth matches the printed page', () {
    for (final p in generateCorpus(seed: 3, patients: 20)) {
      final page = p.avs.cleanLines.join('\n');
      expect(p.avs.truth.first.action, 'stop');
      for (final t in p.avs.truth) {
        expect(page, contains(t.strength));
      }
      for (final b in p.bottles) {
        expect(b.onPlan, p.avs.truth.any((t) => t.ing == b.ing));
        expect(b.frames, isNotEmpty);
      }
    }
  });

  test('zero noise leaves text unchanged; noise changes it', () {
    const s = 'LISINOPRIL 10 MG TABLET';
    expect(ocrNoise(s, Random(1), 0), s);
    expect(ocrNoise(s * 5, Random(1), 0.3), isNot(s * 5));
  });

  test('renderers produce a PNG and a PDF', () async {
    final p = generateCorpus(seed: 2, patients: 1).single;
    final png = renderLabelPng(p.bottles.first.frames.first, Random(1));
    expect(png.sublist(1, 4), utf8.encode('PNG'));
    final pdf = await renderAvsPdf(p.avs.cleanLines);
    expect(utf8.decode(pdf.sublist(0, 5)), '%PDF-');
  });
}
