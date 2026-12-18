import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_ui/med_ui.dart';

// At large text the "Review" label once took the whole row and squeezed the
// message to about one letter per line. Clipped or squeezed text reports no
// overflow, so this asserts the fit: the message keeps most of the width.
void main() {
  for (final locale in const [Locale('en'), Locale('es')]) {
    for (final scale in const [1.0, 2.0, 3.0]) {
      testWidgets('AttentionBanner message keeps its width: '
          '${locale.languageCode} x$scale', (t) async {
        t.view
          ..devicePixelRatio = 3
          ..physicalSize = const Size(360, 800) * 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            theme: buildMedTheme(MedThemeVariant.light),
            locale: locale,
            supportedLocales: MedL10n.supportedLocales,
            localizationsDelegates: medLocalizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AttentionBanner(count: 2, onReview: () {}),
              ),
            ),
          ),
        );
        final card = t.getSize(find.byType(AttentionBanner));
        final l = MedL10n.of(t.element(find.byType(AttentionBanner)));
        final message = t.getSize(find.text(l.needsAttention(2)));
        expect(t.takeException(), isNull);
        expect(
          message.width,
          greaterThan(card.width * 0.5),
          reason: 'message squeezed to ${message.width} of ${card.width}',
        );
        expect(find.text(l.review), findsOneWidget);
      });
    }
  }
}
