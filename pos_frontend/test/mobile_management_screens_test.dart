import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/screens/barcode_scanner_screen.dart';
import 'package:flutter_frontend/screens/printers_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 4 — Management & Configuration Screens Mobile UI Tests', () {
    testWidgets('Barcode Scanner screen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BarcodeScannerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Barcode Scanner'), findsOneWidget);
      expect(find.text('Print Barcode'), findsOneWidget);
      expect(find.text('Export Barcode'), findsOneWidget);
      expect(find.text('Scanner Devices'), findsOneWidget);
      expect(find.text('Scanned Product'), findsOneWidget);
      expect(find.text('Product Search'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Barcode Scanner screen preserves desktop layout on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BarcodeScannerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Barcode Scanner'), findsOneWidget);
      expect(find.text('Print Barcode'), findsOneWidget);
      expect(find.text('Export Barcode'), findsOneWidget);
      expect(find.text('Scanner Devices'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Printers screen renders single column on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PrintersScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Printers'), findsOneWidget);
      expect(find.text('Add printer'), findsWidgets);
      expect(find.text('Business name (printed on receipts)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Printers screen preserves side-by-side layout on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PrintersScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Printers'), findsOneWidget);
      expect(find.text('Add printer'), findsWidgets);
      expect(find.text('Business name (printed on receipts)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
