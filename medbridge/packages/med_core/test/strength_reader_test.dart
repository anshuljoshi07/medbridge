import 'package:med_core/med_core.dart';
import 'package:test/test.dart';

void main() {
  group('Strength.tryParse never reads part of a garbled number', () {
    test('a number glued to a letter is not a strength', () {
      expect(Strength.tryParse('sertraline l00 mg tablet'), isNull);
      expect(Strength.tryParse('amlodipine l0 mg'), isNull);
    });

    test('a zero strength is unreadable', () {
      expect(Strength.tryParse('0 mg'), isNull);
      expect(Strength.tryParse('tamsulosin 0.4 mg')?.display, '0.4 mg');
    });

    test('ordinary strengths still read', () {
      expect(Strength.tryParse('losartan 50 mg tablet')?.display, '50 mg');
      expect(Strength.tryParse('50mg')?.display, '50 mg');
      expect(Strength.tryParse('10/12.5 mg')?.display, '10 mg / 12.5 mg');
    });
  });

  group('readStrength', () {
    test('a clean strength is not marked repaired', () {
      final r = readStrength('atorvastatin 40 mg tablet');
      expect(r.strength?.display, '40 mg');
      expect(r.repaired, isFalse);
    });

    test('digit look-alikes are undone and marked repaired', () {
      for (final (text, want) in [
        ('sertraline l00 mg tablet', '100 mg'),
        ('atorvastatin 4O mg tablet', '40 mg'),
        ('prednisone 1O mg', '10 mg'),
        ('METOPROLOL 5O MG TAB', '50 mg'),
      ]) {
        final r = readStrength(text);
        expect(r.strength?.display, want, reason: text);
        expect(r.repaired, isTrue, reason: text);
      }
    });

    test('a strength in grams is doubtful (a dropped m)', () {
      final r = readStrength('atorvastatin 20 g tablet');
      expect(r.strength?.display, '20 g');
      expect(r.repaired, isTrue);
    });

    test('a word with no real digit is not guessed at', () {
      expect(readStrength('lO mg').strength, isNull);
      expect(readStrength('no strength here').strength, isNull);
    });

    test('a repaired AVS strength is highlighted, never pre-filled', () {
      final lx = Lexicon.fromTsv('1\tIN\tsertraline\tsertraline\tN06AB\n');
      final draft = parseAvs(
        const [
          OcrLine('CONTINUE taking these medications'),
          OcrLine('sertraline l00 mg tablet'),
          OcrLine('Take 1 tab PO daily'),
        ],
        lx,
        ShippedRules.avsRules,
        ShippedRules.sigRules,
        ShippedRules.ruleSet.config,
      );
      final item = draft.items.single;
      expect(item.strength?.display, '100 mg');
      expect(
        confBand(item.conf, ShippedRules.ruleSet.config),
        ConfBand.highlight,
      );
    });
  });

  group('missed AVS headers never silently move a medicine', () {
    final lx = Lexicon.fromTsv(
      '1\tIN\twarfarin\twarfarin\tB01AA\n'
      '2\tIN\tspironolactone\tspironolactone\tC03DA\n'
      '3\tIN\tpantoprazole\tpantoprazole\tA02BC\n',
    );
    PlanDraft parse(List<String> lines) => parseAvs(
      [for (final l in lines) OcrLine(l)],
      lx,
      ShippedRules.avsRules,
      ShippedRules.sigRules,
      ShippedRules.ruleSet.config,
    );

    test('a digit-garbled header is still recognized', () {
      final d = parse([
        'H0LD these medications',
        'warfarin 5 mg tablet',
        'Take 1 tab PO daily',
      ]);
      expect(d.items.single.action, PlanAction.hold);
    });

    test('a medicine after Allergies is not filed as an allergy', () {
      final d = parse([
        'Allergies: Sulfa',
        'XQZT taklng hese medlcation',
        'spironolactone 25 mg tablet',
        'xqzrdllol 6.25 mg talet',
      ]);
      expect(d.allergies, {'sulfa', ...d.allergies.where((a) => a != 'sulfa')});
      expect(d.allergies.any((a) => a.contains('mg')), isFalse);
      expect(d.allergies, isNot(contains(startsWith('spironolactone'))));
      expect(
        d.unrecognized.map((l) => l.text),
        contains(startsWith('spironolactone')),
      );
    });

    test('items after an unreadable header-like line are highlighted', () {
      final d = parse([
        'CONTINUE taking these medications',
        'pantoprazole 40 mg tablet',
        'Take 1 tab PO daily',
        'XQZT talng these medicatl0ns',
        'warfarin 5 mg tablet',
      ]);
      final config = ShippedRules.ruleSet.config;
      expect(confBand(d.items.first.conf, config), ConfBand.prefill);
      expect(confBand(d.items.last.conf, config), isNot(ConfBand.prefill));
    });
  });

  test('a salt word after a damaged drug name is never pre-filled', () {
    final lx = Lexicon.fromTsv(
      '1\tIN\tmetoprolol\tmetoprolol\tC07AB\n'
      '2\tIN\tsuccinate\tsuccinate\t\n',
    );
    final d = parseLabel(
      [
        for (var i = 0; i < 3; i++)
          const OcrFrame([OcrLine('XYZQPROLOL SUCCINATE ER 25 MG TABLET')]),
      ],
      lx,
      null,
      ShippedRules.ruleSet,
      ShippedRules.sigRules,
    );
    expect(
      confBand(d.conf, ShippedRules.ruleSet.config),
      isNot(ConfBand.prefill),
    );
  });

  test('frames vote on the corrected spelling of a word', () {
    final vote = voteFrames([
      for (final name in [
        'METOPROLOL',
        'METOPR0LOL',
        'METOPROL0L',
        'MET0PROLOL',
      ])
        OcrFrame([OcrLine('$name SUCCINATE ER 50 MG TABLET')]),
    ]);
    expect(vote.lines.single, startsWith('metoprolol succinate'));
  });
}
