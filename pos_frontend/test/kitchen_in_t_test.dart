import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/screens/kitchen_in_t_screen.dart';
import 'package:flutter_frontend/services/order_service.dart';

Future<void> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1500, 950);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: KitchenInTScreen())),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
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
        order_type TEXT NOT NULL DEFAULT 'QuickSale',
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
        payment_status TEXT DEFAULT 'Paid',
        payment_method TEXT NOT NULL DEFAULT 'Cash',
        order_status TEXT NOT NULL DEFAULT 'Pending',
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

    batch.execute('''
      CREATE TABLE IF NOT EXISTS kitchen_tickets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        order_number TEXT NOT NULL,
        order_type TEXT NOT NULL DEFAULT 'QuickSale',
        business_id TEXT NOT NULL DEFAULT '100',
        table_id INTEGER,
        table_name TEXT,
        customer_name TEXT,
        kitchen_ticket_status TEXT NOT NULL DEFAULT 'KitchenIn',
        items TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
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
    await db.delete('kitchen_tickets');
    await db.delete('orders');

    // Seed test Quick Sale order
    final now = DateTime.now().toUtc().toIso8601String();
    final orderId = await db.insert('orders', {
      'id': 501,
      'order_number': 'ORD-500001',
      'order_type': 'QuickSale',
      'order_status': 'Pending',
      'terminal_type': 'Sub',
      'terminal_name': 'Waiter Handheld',
      'customer_name': 'Walk-in Ravi',
      'subtotal': 420.0,
      'discount_type': 'percentage',
      'discount_value': 10.0,
      'discount_amount': 42.0,
      'tax_percentage': 5.0,
      'tax_amount': 18.9,
      'grand_total': 396.9,
      'created_at': now,
      'updated_at': now,
    });

    await db.insert('order_items', {
      'order_id': orderId,
      'product_id': 7,
      'product_name': 'Combo A\n> Burger\n> Fries',
      'quantity': 3,
      'price': 100.0,
      'total': 300.0,
    });

    await db.insert('order_items', {
      'order_id': orderId,
      'product_id': 9,
      'product_name': 'Latte\n• Extra shot (x2)',
      'quantity': 2,
      'price': 60.0,
      'total': 120.0,
    });

    await db.insert('kitchen_tickets', {
      'id': 701,
      'order_id': orderId,
      'order_number': 'ORD-500001',
      'order_type': 'QuickSale',
      'kitchen_ticket_status': 'KitchenIn',
      'items': jsonEncode([
        {'product_id': 7, 'product_name': 'Combo A', 'quantity': 3, 'price': 100.0},
        {'product_id': 9, 'product_name': 'Latte', 'quantity': 2, 'price': 60.0},
      ]),
      'created_at': now,
      'updated_at': now,
    });
  });

  group('Kitchen In (T) Screen SQLite Tests', () {
    testWidgets('a new order arrives violet with both buttons', (tester) async {
      await _pump(tester);

      expect(find.text('ORD-500001'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Kitchen In'), findsOneWidget);
      expect(
        find.widgetWithText(ElevatedButton, 'Complete Order'),
        findsOneWidget,
      );
    });

    testWidgets('order items are hidden by default and expand/collapse on dropdown tap', (tester) async {
      await _pump(tester);

      // Initially items are hidden
      expect(find.text('Combo A'), findsNothing);
      expect(find.text('Latte'), findsNothing);
      expect(find.text('₹396.90'), findsOneWidget); // grand total is visible in main order info

      // Tap the dropdown icon to expand
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pump(const Duration(milliseconds: 200));

      // Now items, modifiers and sub-prices are visible
      expect(find.text('Combo A'), findsOneWidget);
      expect(find.text('Latte'), findsOneWidget);
      expect(find.text('> Burger'), findsOneWidget);
      expect(find.text('> Fries'), findsOneWidget);
      expect(find.text('• Extra shot (x2)'), findsOneWidget);

      // Tap again to collapse
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pump(const Duration(milliseconds: 200));

      // Items are hidden again
      expect(find.text('Combo A'), findsNothing);
      expect(find.text('Latte'), findsNothing);
    });

    testWidgets('carries the customer and the handheld that rang it', (tester) async {
      await _pump(tester);

      expect(find.text('Quick Sale'), findsOneWidget);
      expect(find.text('Walk-in Ravi'), findsOneWidget);
      expect(find.text('Waiter Handheld'), findsOneWidget);
    });

    testWidgets('Kitchen In moves violet to orange and drops that button', (tester) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Kitchen In'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify DB update
      final rows = await db.query('orders', where: 'id = ?', whereArgs: [501]);
      expect(rows.first['order_status'], equals(OrderService.statusKitchenIn));

      // The card stays on the board, now orange, and the move is no longer offered
      expect(find.text('ORD-500001'), findsOneWidget);
      expect(find.text('New'), findsNothing);
      expect(find.text('Kitchen In'), findsOneWidget); // the status badge
      expect(find.widgetWithText(ElevatedButton, 'Kitchen In'), findsNothing);
      expect(
        find.widgetWithText(ElevatedButton, 'Complete Order'),
        findsOneWidget,
      );
    });

    testWidgets('Complete Order completes it and clears the board', (tester) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete Order'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final rows = await db.query('orders', where: 'id = ?', whereArgs: [501]);
      expect(rows.first['order_status'], equals(OrderService.statusCompleted));

      expect(find.text('ORD-500001'), findsNothing);
      expect(find.text('No Quick Sale Tickets'), findsOneWidget);
    });

    testWidgets('an order already in the kitchen starts orange', (tester) async {
      await db.update('orders', {'order_status': OrderService.statusKitchenIn}, where: 'id = ?', whereArgs: [501]);
      await _pump(tester);

      expect(find.text('ORD-500001'), findsOneWidget);
      expect(find.text('New'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Kitchen In'), findsNothing);
    });

    testWidgets('renders without overflow', (tester) async {
      await _pump(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
