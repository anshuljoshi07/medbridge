// Golden lane for the shared widgets (A13 "Done when": light/dark × EN/ES ×
// 1.0/2.0 text scale, StatusCard in all 7 statuses).
//
// Layout and accessibility are gated elsewhere by computed checks
// (status_card_test.dart: no overflow, icon + word in semantics, 48 dp
// targets; contrast_test.dart: colour ratios). These images are a narrow
// net for colour, spacing and icon regressions that those checks can't see.
//
// Text renders in Flutter's block test font (no real glyphs), which is
// mostly stable across operating systems; real-font shaping still needs
// the on-device pass. Edges still rasterize a few percent differently on
// macOS, so the images belong to the Linux CI runner and these tests are
// skipped elsewhere. To re-create them, run the goldens-rebaseline workflow
// and commit its artifact after looking at it. CI only compares, and fails
// if a run changed any committed image.
@Tags(['golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_core/med_core.dart';
import 'package:med_ui/med_ui.dart';

/// The images are made and compared on Linux only (see above).
final bool _offLinux = !Platform.isLinux;

/// Accepts up to [maxDiffPercent] of pixels differing, for small
/// anti-aliasing noise between runs. A changed colour, icon or layout moves
/// far more.
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);
  static const maxDiffPercent = 0.5;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (result.passed || result.diffPercent * 100 <= maxDiffPercent) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

const Map<ReconStatus, Severity> _sev = {
  ReconStatus.keep: Severity.ok,
  ReconStatus.changed: Severity.red,
  ReconStatus.stop: Severity.red,
  ReconStatus.newMed: Severity.info,
  ReconStatus.hold: Severity.amber,
  ReconStatus.duplicate: Severity.red,
  ReconStatus.unknown: Severity.amber,
};

const Map<ReconStatus, String> _reason = {
  ReconStatus.keep: 'MATCH',
  ReconStatus.changed: 'OLD_STRENGTH_BOTTLE',
  ReconStatus.stop: 'PLAN_STOP',
  ReconStatus.newMed: 'NEW_MED',
  ReconStatus.hold: 'PLAN_HOLD',
  ReconStatus.duplicate: 'SAME_CLASS_AS',
  ReconStatus.unknown: 'NOT_ON_PLAN',
};

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  required MedThemeVariant v,
  required Locale locale,
  required double scale,
}) async {
  // A phone-width surface, tall enough that nothing is cut off.
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(390, scale > 1 ? 16000 : 6000);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMedTheme(v),
      locale: locale,
      supportedLocales: MedL10n.supportedLocales,
      localizationsDelegates: medLocalizationsDelegates,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Align(
              alignment: AlignmentDirectional.topStart,
              child: RepaintBoundary(
                key: const ValueKey('golden'),
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  expect(t.takeException(), isNull);
}

class _StatusCards extends StatelessWidget {
  const _StatusCards();
  @override
  Widget build(BuildContext context) {
    final l = MedL10n.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final s in ReconStatus.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: StatusCard(
              status: s,
              sev: _sev[s]!,
              medName: 'metoprolol succinate ER 50 mg',
              message: patientMessage(l, _reason[s]!, const {
                'sig': 'Take 1 tablet by mouth every morning',
                'date': 'your follow-up visit',
                'planMed': 'losartan',
              }),
              sourceLine: 'metoprolol succinate ER 25 mg tablet',
              flags: s == ReconStatus.unknown
                  ? const [SafetyKind.highRisk]
                  : const [],
              onReadAloud: () {},
              onAddQuestion: () {},
            ),
          ),
      ],
    );
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery();
  @override
  Widget build(BuildContext context) {
    final rules = ShippedRules.ruleSet;
    const gap = SizedBox(height: 12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AttentionBanner(count: 2, onReview: () {}),
        gap,
        NextDoseCard(
          timeLabel: '8:00 AM',
          medName: 'losartan',
          doseLabel: 'Take 1 tablet by mouth every morning',
          onTaken: () {},
          onSkip: () {},
        ),
        gap,
        const ProgressRingLabeled(taken: 2, total: 5),
        gap,
        SlotSection(
          slot: DoseSlot.morning,
          children: [
            PillRow(
              medName: 'atorvastatin',
              detail: 'Take 1 tablet by mouth at bedtime',
              state: DoseState.taken,
              onTaken: () {},
              onSkip: () {},
            ),
            PillRow(
              medName: 'metformin',
              detail: 'Take 1 tablet by mouth twice a day',
              state: null,
              onTaken: () {},
              onSkip: () {},
            ),
          ],
        ),
        gap,
        TallManText('hydroxyzine', rules: rules),
        TallManText('hydralazine', rules: rules),
        gap,
        ChoiceCompare(
          a: 'hydroxyzine',
          b: 'hydralazine',
          rules: rules,
          onPick: (_) {},
        ),
        gap,
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SeverityBadge(sev: Severity.red, status: ReconStatus.stop),
            SeverityBadge(sev: Severity.amber, status: ReconStatus.hold),
            SeverityBadge(sev: Severity.ok, status: ReconStatus.keep),
            SeverityBadge(sev: Severity.info, status: ReconStatus.newMed),
          ],
        ),
        gap,
        const SourceQuote(text: 'STOP taking these medications: lisinopril'),
        gap,
        const CaregiverBanner(patientName: 'R. Doe'),
        gap,
        const OfflineNote(),
        gap,
        BigButton(label: 'Scan bottle', icon: Icons.qr_code, onPressed: () {}),
        gap,
        BigButton(label: 'Type it instead', secondary: true, onPressed: () {}),
      ],
    );
  }
}

void main() {
  final base = (goldenFileComparator as LocalFileComparator).basedir;
  setUpAll(() {
    goldenFileComparator = _TolerantComparator(
      base.resolve('goldens_test.dart'),
    );
  });

  // Loop around testWidgets: one test per tuple.
  for (final v in const [MedThemeVariant.light, MedThemeVariant.dark]) {
    for (final locale in const [Locale('en'), Locale('es')]) {
      for (final scale in const [1.0, 2.0]) {
        final id = '${v.name}_${locale.languageCode}_x${scale.toInt()}';
        testWidgets(
          'StatusCard, all 7 statuses: $id',
          skip: _offLinux,
          (t) async {
            await _pump(
              t,
              const _StatusCards(),
              v: v,
              locale: locale,
              scale: scale,
            );
            await expectLater(
              find.byKey(const ValueKey('golden')),
              matchesGoldenFile('goldens/status_cards_$id.png'),
            );
          },
        );
        testWidgets('widget gallery: $id', skip: _offLinux, (
          t,
        ) async {
          await _pump(t, const _Gallery(), v: v, locale: locale, scale: scale);
          await expectLater(
            find.byKey(const ValueKey('golden')),
            matchesGoldenFile('goldens/gallery_$id.png'),
          );
        });
      }
    }
  }
}
