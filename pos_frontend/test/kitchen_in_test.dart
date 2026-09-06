import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/screens/kitchen_in_screen.dart';

Future<void> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1500, 950);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: KitchenInScreen())),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  late ffi.Database db;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    db = await ffi.databaseFactoryFfi.openDatabase(ffi.inMemoryDatabasePath);

    final batch = db.batch();
    batch.execute('''
      CREATE TABLE IF NOT EXISTS orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_number TEXT NOT NULL UNIQUE,
        business_id TEXT NOT NULL DEFAULT '100',
        order_type TEXT NOT NULL DEFAULT 'DineIn',
        floor_id INTEGER,
        floor_name TEXT,
        table_id INTEGER,
        table_name TEXT,
        customer_name TEXT,
        terminal_id INTEGER,
        terminal_name TEXT,
        terminal_type TEXT,
        user_id INTEGER,
        username TEXT,
        subtotal REAL NOT NULL DEFAULT 0.0,
        discount_type TEXT DEFAULT 'none',
        discount_value REAL DEFAULT 0.0,
        discount_amount REAL DEFAULT 0.0,
        tax_percentage REAL DEFAULT 5.0,
        tax_amount REAL DEFAULT 0.0,
        grand_total REAL NOT NULL DEFAULT 0.0,
        payment_status TEXT DEFAULT 'Unpaid',
        payment_method TEXT NOT NULL DEFAULT 'Cash',
        order_status TEXT NOT NULL DEFAULT 'KitchenIn',
        kitchen_printed_at TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    batch.execute('''
      CREATE TABLE IF NOT EXISTS order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        product_id INTEGER,
        product_name TEXT NOT NULL,
        quantity INTEGER NOT NULL DEFAULT 1,
        price REAL NOT NULL,
        total REAL NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');

    await batch.commit(noResult: true);
    DatabaseService.setMockDatabase(db);
  });

  tearDownAll(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await db.delete('order_items');
    await db.delete('orders');

    final now = DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String();
    final orderId = await db.insert('orders', {
      'id': 601,
      'order_number': 'ORD-600001',
      'order_type': 'DineIn',
      'order_status': 'KitchenIn',
      'floor_name': 'First Floor',
      'table_name': 'T-05',
      'table_id': 12,
      'grand_total': 450.0,
      'created_at': now,
      'updated_at': now,
    });

    await db.insert('order_items', {
      'order_id': orderId,
      'product_id': 101,
      'product_name': 'Special Pizza\n> Extra Cheese\n> Olives',
      'quantity': 2,
      'price': 150.0,
      'total': 300.0,
    });

    await db.insert('order_items', {
      'order_id': orderId,
      'product_id': 102,
      'product_name': 'Iced Tea\n• Less Sugar',
      'quantity': 3,
      'price': 50.0,
      'total': 150.0,
    });
  });

  group('Kitchen In Orders', () {
    testWidgets('shows main order details initially with items collapsed', (tester) async {
      await _pump(tester);

      // Main order information is visible
      expect(find.text('ORD-600001'), findsOneWidget);
      expect(find.text('Kitchen In Orders'), findsOneWidget); // top bar title
      expect(find.text('Kitchen In'), findsOneWidget); // card status badge
      expect(find.text('T-05'), findsNWidgets(2)); // header badge + floor/table chip
      expect(find.text('First Floor'), findsOneWidget);
      expect(find.text('12 min ago'), findsOneWidget);
      expect(find.text('₹450.00'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Complete Order'), findsOneWidget);

      // Items are hidden initially
      expect(find.text('Special Pizza'), findsNothing);
      expect(find.text('Iced Tea'), findsNothing);
    });

    testWidgets('expands and collapses item details smoothly when dropdown icon is clicked', (tester) async {
      await _pump(tester);

      // Tap dropdown arrow to expand
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pump(const Duration(milliseconds: 200));

      // Items, modifiers and prices are now visible
      expect(find.text('Special Pizza'), findsOneWidget);
      expect(find.text('> Extra Cheese'), findsOneWidget);
      expect(find.text('> Olives'), findsOneWidget);
      expect(find.text('Iced Tea'), findsOneWidget);
      expect(find.text('• Less Sugar'), findsOneWidget);
      expect(find.text('₹300.00'), findsOneWidget); // 150 x 2
      expect(find.text('₹150.00'), findsOneWidget); // 50 x 3

      // Tap dropdown arrow again to collapse
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pump(const Duration(milliseconds: 200));

      // Items are hidden again
      expect(find.text('Special Pizza'), findsNothing);
      expect(find.text('Iced Tea'), findsNothing);
    });
  });
}
