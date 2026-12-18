import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medbridge/core/privacy/app_switcher_shield.dart';

void main() {
  testWidgets('covers the screen in the app switcher, uncovers on return', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: AppSwitcherShield(child: Text('lisinopril 10 mg')),
      ),
    );
    expect(find.byIcon(Icons.medication), findsNothing);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(find.byIcon(Icons.medication), findsOneWidget);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(find.byIcon(Icons.medication), findsNothing);
  });
}
