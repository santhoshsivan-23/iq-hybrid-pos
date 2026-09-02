import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/order_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  late ffi.Database db;

  setUpAll(() async {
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
    await db.delete('order_items');
    await db.delete('kitchen_tickets');
    await db.delete('orders');
  });

  group('ODS Bidirectional Status Transition & Exact Order Update Tests', () {
    test('1. Preparing -> Ready transition updates only the specific ticket', () async {
      // Create 2 tickets in Preparing (KitchenIn)
      final t1 = await db.insert('kitchen_tickets', {
        'id': 101,
        'order_id': 1,
        'order_number': 'ORD-000101',
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([{'product_name': 'Burger', 'quantity': 1, 'price': 10.0}]),
      });

      final t2 = await db.insert('kitchen_tickets', {
        'id': 102,
        'order_id': 2,
        'order_number': 'ORD-000102',
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([{'product_name': 'Pizza', 'quantity': 2, 'price': 15.0}]),
      });

      // Mark only ticket 101 as Ready
      final res = await OrderService.instance.markTicketReady(t1, orderNumber: 'ORD-000101');
      expect(res['success'], isTrue);

      // Verify ticket 101 is Ready, while ticket 102 remains KitchenIn
      final rows1 = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [t1]);
      final rows2 = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [t2]);

      expect(rows1.first['kitchen_ticket_status'], equals('Ready'));
      expect(rows2.first['kitchen_ticket_status'], equals('KitchenIn'));
    });

    test('2. Ready -> Preparing transition moves only the clicked Ready ticket back to Preparing', () async {
      final t1 = await db.insert('kitchen_tickets', {
        'id': 201,
        'order_id': 11,
        'order_number': 'ORD-000201',
        'order_type': 'DineIn',
        'table_name': 'Table 4',
        'kitchen_ticket_status': 'Ready',
        'items': jsonEncode([{'product_name': 'Pasta', 'quantity': 1, 'price': 12.0}]),
      });

      final t2 = await db.insert('kitchen_tickets', {
        'id': 202,
        'order_id': 12,
        'order_number': 'ORD-000202',
        'order_type': 'DineIn',
        'table_name': 'Table 5',
        'kitchen_ticket_status': 'Ready',
        'items': jsonEncode([{'product_name': 'Salad', 'quantity': 1, 'price': 8.0}]),
      });

      // Move only ticket 201 back to Preparing
      final res = await OrderService.instance.markTicketPreparing(t1, orderNumber: 'ORD-000201');
      expect(res['success'], isTrue);

      final rows1 = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [t1]);
      final rows2 = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [t2]);

      expect(rows1.first['kitchen_ticket_status'], equals('KitchenIn'));
      expect(rows2.first['kitchen_ticket_status'], equals('Ready'));
    });

    test('3. getKitchenTickets safely hydrates items, grand_total, and table_name without null cast errors', () async {
      await db.insert('orders', {
        'id': 301,
        'order_number': 'ORD-000301',
        'order_type': 'DineIn',
        'table_id': 10,
        'table_name': 'VIP Table',
        'customer_name': 'John Doe',
        'grand_total': 150.0,
      });

      await db.insert('order_items', {
        'order_id': 301,
        'product_id': 1,
        'product_name': 'Steak Special',
        'quantity': 2,
        'price': 75.0,
        'total': 150.0,
      });

      // Insert kitchen ticket with empty items string and null grand_total
      await db.insert('kitchen_tickets', {
        'id': 301,
        'order_id': 301,
        'order_number': 'ORD-000301',
        'order_type': 'DineIn',
        'kitchen_ticket_status': 'KitchenIn',
        'items': '',
      });

      final res = await OrderService.instance.getKitchenTickets(status: 'KitchenIn');
      expect(res['success'], isTrue);
      final tickets = res['tickets'] as List<Map<String, dynamic>>;
      expect(tickets.length, equals(1));

      final ticket = tickets.first;
      expect(ticket['table_name'], equals('VIP Table'));
      expect(ticket['customer_name'], equals('John Doe'));
      expect(ticket['grand_total'], equals(150.0));
      expect(ticket['items'], isA<List>());
      expect((ticket['items'] as List).length, equals(1));
      expect((ticket['items'] as List).first['product_name'], equals('Steak Special'));
    });
  });
}
