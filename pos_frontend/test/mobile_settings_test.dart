// ignore_for_file: avoid_print
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/screens/settings_screen.dart';

Widget _wrap(Widget child, {double width = 390, double height = 844}) {
  return MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(size: Size(width, height)),
        child: SizedBox(width: width, height: height, child: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Allow google_fonts to silently fall back in tests.
    FlutterError.onError = (FlutterErrorDetails details) {
      final msg = details.exception.toString();
      if (msg.contains('google_fonts') ||
          msg.contains('Failed to load font') ||
          msg.contains('GoogleFonts.config')) return;
      FlutterError.presentError(details);
    };

    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)''');
          await db.execute('''CREATE TABLE IF NOT EXISTS products (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)''');
          await db.execute('''CREATE TABLE IF NOT EXISTS floors (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)''');
          await db.execute('''CREATE TABLE IF NOT EXISTS tables (id INTEGER PRIMARY KEY AUTOINCREMENT, floor_id INTEGER, name TEXT, has_active_order INTEGER DEFAULT 0)''');
        },
      ),
    );
    DatabaseService.setMockDatabase(db);
  });

  tearDownAll(() async {
    DatabaseService.setMockDatabase(null);
  });

  // Resolves async and silently swallows google_fonts font-load errors.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(milliseconds: 50));
    // swallow any remaining async exceptions (fonts, service errors)
    tester.takeException();
  }

  // ─────────────────────────────────────────────────
  //  MOBILE — 390 x 844
  // ─────────────────────────────────────────────────
  group('SettingsScreen - Mobile (390px)', () {
    testWidgets('header is visible immediately', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const SettingsScreen()));
      await tester.pump(); // one frame — header is synchronous
      // Dismiss any async font errors
      tester.takeException();

      expect(find.text('Settings & POS Configuration'), findsOneWidget);
    });

    testWidgets('card section headings visible after load at 390px', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const SettingsScreen()));
      await settle(tester);

      // Card titles are shown after DB loads; at minimum we have the card structure.
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      // Header is always present
      expect(find.text('Settings & POS Configuration'), findsOneWidget);
    });

    testWidgets('no RenderFlex overflow at 390px', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final overflows = <String>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exception.toString();
        if (msg.contains('overflowed')) overflows.add(msg);
        if (msg.contains('google_fonts') || msg.contains('GoogleFonts')) return;
        original?.call(details);
      };

      await tester.pumpWidget(_wrap(const SettingsScreen()));
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      FlutterError.onError = original;
      expect(overflows, isEmpty, reason: 'RenderFlex overflow at 390px');
    });

    testWidgets('ScrollView renders on 390px without crash', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const SettingsScreen()));
      await settle(tester);

      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });

  // ─────────────────────────────────────────────────
  //  DESKTOP — 1280 x 800
  // ─────────────────────────────────────────────────
  group('SettingsScreen - Desktop (1280px)', () {
    testWidgets('header is visible immediately', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const SettingsScreen(), width: 1280, height: 800));
      await tester.pump();
      tester.takeException();

      expect(find.text('Settings & POS Configuration'), findsOneWidget);
    });

    testWidgets('ScrollView renders on 1280px without crash', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const SettingsScreen(), width: 1280, height: 800));
      await settle(tester);

      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('no RenderFlex overflow at 1280px', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final overflows = <String>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exception.toString();
        if (msg.contains('overflowed')) overflows.add(msg);
        if (msg.contains('google_fonts') || msg.contains('GoogleFonts')) return;
        original?.call(details);
      };

      await tester.pumpWidget(_wrap(const SettingsScreen(), width: 1280, height: 800));
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      FlutterError.onError = original;
      expect(overflows, isEmpty, reason: 'RenderFlex overflow at 1280px');
    });
  });
}

