import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/screens/analytics_dashboard_screen.dart';
import 'package:flutter_frontend/screens/product_analysis_screen.dart';
import 'package:flutter_frontend/screens/category_analysis_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exception.toString().contains('google_fonts') ||
          details.exception.toString().contains('Failed to load font')) {
        return;
      }
      FlutterError.presentError(details);
    };

    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
    });
  });

  group('Analysis Screens Mobile UI Tests', () {
    testWidgets('Font setup', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Column(
          children: [
            Text('w800', style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
            Text('w700', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
            Text('w600', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
            Text('w500', style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
            Text('w400', style: GoogleFonts.inter(fontWeight: FontWeight.w400)),
          ],
        ),
      ));
      tester.takeException();
    });

    testWidgets('AnalyticsDashboardScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AnalyticsDashboardScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();

      expect(find.text('Analytics Dashboard'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Product Analysis'), findsOneWidget);
      expect(find.text('Category Analysis'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('AnalyticsDashboardScreen renders correctly on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AnalyticsDashboardScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();

      expect(find.text('Analytics Dashboard'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Product Analysis'), findsOneWidget);
      expect(find.text('Category Analysis'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProductAnalysisScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProductAnalysisScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();

      expect(find.text('Product Analysis'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('CategoryAnalysisScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CategoryAnalysisScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();

      expect(find.text('Category Analysis'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
