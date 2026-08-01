import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/screens/settings_screen.dart';
import 'package:flutter_frontend/services/settings_service.dart';

/// Reads a Save button's enabled state — the card's "is anything pending?" flag.
bool _isEnabled(WidgetTester tester, String label) {
  final button = tester.widget<ElevatedButton>(
    find.widgetWithText(ElevatedButton, label),
  );
  return button.onPressed != null;
}

Future<void> _pumpSettings(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1400, 1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    // No backend in tests: the HTTP calls fail fast and each service falls back
    // to its local cache, which is exactly the offline path we want covered.
    SharedPreferences.setMockInitialValues({
      SettingsService.prefGridColumnsKey: 4,
      SettingsService.prefTaxKey: 5.0,
    });
  });

  testWidgets('every configuration card renders with its own Save button',
      (tester) async {
    await _pumpSettings(tester);

    expect(find.text('Product Grid Layout Settings'), findsOneWidget);
    expect(find.text('Floor & Table Management'), findsOneWidget);
    expect(find.text('Tax Percentage Settings'), findsOneWidget);

    expect(find.widgetWithText(ElevatedButton, 'Save Grid Layout'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Save Tax Rate'), findsOneWidget);
  });

  testWidgets('Save buttons stay disabled until that card is edited',
      (tester) async {
    await _pumpSettings(tester);

    expect(_isEnabled(tester, 'Save Grid Layout'), isFalse);
    expect(_isEnabled(tester, 'Save Tax Rate'), isFalse);

    await tester.tap(find.text('6 per row'));
    await tester.pump();

    // Only the edited card arms its Save button.
    expect(_isEnabled(tester, 'Save Grid Layout'), isTrue);
    expect(_isEnabled(tester, 'Save Tax Rate'), isFalse);
  });

  testWidgets('grid selection is not persisted until Save is pressed',
      (tester) async {
    await _pumpSettings(tester);

    await tester.tap(find.text('7 per row'));
    await tester.pump();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(SettingsService.prefGridColumnsKey), 4);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Grid Layout'));
    await tester.pumpAndSettle();

    expect(prefs.getInt(SettingsService.prefGridColumnsKey), 7);
    expect(find.textContaining('Product grid saved'), findsOneWidget);
    // Saved, so nothing is pending any more.
    expect(_isEnabled(tester, 'Save Grid Layout'), isFalse);
  });

  testWidgets('editing the tax field arms only the tax card', (tester) async {
    await _pumpSettings(tester);

    await tester.enterText(find.byType(TextFormField).first, '9.0');
    await tester.pump();

    expect(_isEnabled(tester, 'Save Tax Rate'), isTrue);
    expect(_isEnabled(tester, 'Save Grid Layout'), isFalse);
  });

  testWidgets('an out-of-range tax rate is rejected with an inline error',
      (tester) async {
    await _pumpSettings(tester);

    await tester.enterText(find.byType(TextFormField).first, '150');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Tax Rate'));
    await tester.pumpAndSettle();

    expect(find.textContaining('between 0 and 100'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(SettingsService.prefTaxKey), 5.0);
  });
}
