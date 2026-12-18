import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_core/med_core.dart' as core;
import 'package:med_ui/med_ui.dart';
import 'package:medbridge/core/app_settings.dart';
import 'package:medbridge/core/label_ocr/label_ocr.dart' as web_ocr;
import 'package:medbridge/core/services.dart';
import 'package:medbridge/core/services/device_services.dart';
import 'package:medbridge/data/app_data.dart';
import 'package:medbridge/features/bottle_scan/scan_flow_notifier.dart';
import 'package:medbridge/features/bottle_scan/scan_screen.dart';
import 'package:medbridge/features/home/device_sync.dart';
import 'package:medbridge/features/plan_capture/capture_screen.dart';

import 'support/fake_device_services.dart';

class _SilentHaptics implements HapticsService {
  @override
  Future<void> tick() async {}
  @override
  Future<void> success() async {}
  @override
  Future<void> warning() async {}
}

/// Stands in for the browser's photo reader.
class _FakeLabelOcr implements web_ocr.LabelOcr {
  _FakeLabelOcr(this._next);
  final web_ocr.OcrOutcome _next;
  bool? cameraOnly;
  int? maxSidePx;

  @override
  bool get available => true;

  @override
  Future<web_ocr.OcrOutcome> pickAndRead({
    void Function()? onPicked,
    void Function(double? progress)? onProgress,
    bool cameraOnly = true,
    int maxSidePx = 1600,
  }) async {
    this.cameraOnly = cameraOnly;
    this.maxSidePx = maxSidePx;
    if (_next is! web_ocr.OcrCancelled) onPicked?.call();
    return _next;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester t,
  Widget screen,
  FakeDevices devices, {
  web_ocr.LabelOcr? webOcr,
}) async {
  final container = ProviderContainer.test(
    overrides: [
      ...devices.overrides,
      if (webOcr != null) web_ocr.labelOcrProvider.overrideWithValue(webOcr),
      hapticsProvider.overrideWithValue(_SilentHaptics()),
      corePlanProvider.overrideWithValue(null),
      initialSettingsProvider.overrideWithValue(
        const AppSettings(lang: core.Lang.en, onboarded: true),
      ),
    ],
  );
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildMedTheme(MedThemeVariant.light),
        localizationsDelegates: medLocalizationsDelegates,
        supportedLocales: MedL10n.supportedLocales,
        home: screen,
      ),
    ),
  );
  await t.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('papers: the browser build offers typing only', (t) async {
    await _pump(t, const CaptureScreen(), FakeDevices());
    expect(find.text('Scan pages with the camera'), findsNothing);
    expect(find.text('Add page'), findsOneWidget);
  });

  testWidgets('papers: in the browser a page photo fills the text box', (
    t,
  ) async {
    final ocr = _FakeLabelOcr(
      const web_ocr.OcrRead([
        'DISCHARGE MEDICATIONS',
        'CONTINUE',
        'metformin 500 mg',
      ]),
    );
    await _pump(t, const CaptureScreen(), FakeDevices(), webOcr: ocr);
    await t.tap(find.text('Take or upload a photo of a page'));
    await t.pumpAndSettle();
    expect(ocr.cameraOnly, isFalse, reason: 'phones offer camera or a file');
    expect(ocr.maxSidePx, greaterThan(1600));
    expect(find.textContaining('metformin 500 mg'), findsOneWidget);
    expect(find.text('Add page'), findsOneWidget);
  });

  testWidgets('papers: an unreadable page photo says what to try', (t) async {
    await _pump(
      t,
      const CaptureScreen(),
      FakeDevices(),
      webOcr: _FakeLabelOcr(const web_ocr.OcrFailed()),
    );
    await t.tap(find.text('Take or upload a photo of a page'));
    await t.pumpAndSettle();
    expect(find.textContaining("Couldn't read the page"), findsOneWidget);
  });

  testWidgets('papers: a refused camera says how to fix it, inline', (
    t,
  ) async {
    final devices = FakeDevices(
      docScan: FakeDocScan(next: const CaptureUnavailable('permission_denied')),
    );
    await _pump(t, const CaptureScreen(), devices);
    await t.tap(find.text('Scan pages with the camera'));
    await t.pumpAndSettle();
    expect(find.textContaining('camera is turned off'), findsOneWidget);
  });

  testWidgets('bottle: photos count up, then Read the label', (t) async {
    final devices = FakeDevices(
      camera: FakeBottleCamera(
        shots: const [
          Captured([CapturedImage('b1')]),
        ],
      ),
      ocr: FakeOcr({
        'b1': ['atorvastatin 40 mg tablet'],
      }),
    );
    final c = await _pump(t, const ScanScreen(), devices);
    expect(find.text('Read the label'), findsNothing);
    await t.tap(find.text('Take a photo of the label'));
    await t.pumpAndSettle();
    expect(find.text('1 photo read'), findsOneWidget);
    expect(find.text('Turn the bottle, take another photo'), findsOneWidget);
    expect(find.text('Read the label'), findsOneWidget);
    expect(c.read(scanFlowProvider).frames, hasLength(1));
  });

  testWidgets('bottle: backing out of the camera says nothing', (t) async {
    final devices = FakeDevices(camera: FakeBottleCamera());
    await _pump(t, const ScanScreen(), devices);
    await t.tap(find.text('Take a photo of the label'));
    await t.pumpAndSettle();
    expect(find.textContaining("couldn't"), findsNothing);
    expect(find.text('Read the label'), findsNothing);
  });

  test('reminder status starts unknown', () {
    final c = ProviderContainer.test();
    expect(c.read(reminderStatusProvider), isNull);
  });
}
