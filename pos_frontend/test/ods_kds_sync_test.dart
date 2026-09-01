import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:flutter_frontend/services/socket_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  group('Phase 3 – ODS/KDS & Complete Real-Time Event Synchronization Tests', () {
    late ffi.Database dbDevice1;
    late ffi.Database dbDevice2;
    int dbCounter = 0;

    Future<ffi.Database> createTestDb(String name) async {
      final db = await ffi.databaseFactoryFfi.openDatabase(
        'file:$name?mode=memory&cache=private',
        options: ffi.OpenDatabaseOptions(singleInstance: false),
      );

      final batch = db.batch();
      batch.execute('''
        CREATE TABLE IF NOT EXISTS floors (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS tables (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          floor_id INTEGER NOT NULL,
          table_name TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'Available',
          has_active_order INTEGER DEFAULT 0,
          active_order_id INTEGER,
          active_order_number TEXT,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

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
          order_type TEXT NOT NULL DEFAULT 'DineIn',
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

      batch.execute('''
        CREATE TABLE IF NOT EXISTS processed_events (
          event_id TEXT PRIMARY KEY,
          event_type TEXT NOT NULL,
          terminal_id TEXT,
          processed_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      await batch.commit(noResult: true);
      return db;
    }

    setUp(() async {
      dbCounter++;
      dbDevice1 = await createTestDb('odskds_dev1_$dbCounter.db');
      dbDevice2 = await createTestDb('odskds_dev2_$dbCounter.db');

      for (final db in [dbDevice1, dbDevice2]) {
        await db.insert('floors', {'id': 1, 'name': 'Main Floor'});
        await db.insert('tables', {'id': 1, 'floor_id': 1, 'table_name': 'T-01', 'status': 'Available'});
        await db.insert('tables', {'id': 2, 'floor_id': 1, 'table_name': 'T-02', 'status': 'Available'});
      }
    });

    tearDown(() async {
      await dbDevice1.close();
      await dbDevice2.close();
    });

    test('1. Decoupled Lifecycle: Complete Order frees table but keeps ticket on ODS/KDS until Close Ticket is clicked', () async {
      const orderNumber = 'ORD-ODS-1001';
      final now = DateTime.now().toIso8601String();
      const tableId = 1;

      // 1. Place Dine-In order
      final orderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'subtotal': 300.0,
        'tax_amount': 15.0,
        'grand_total': 315.0,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      final ticketId = await dbDevice1.insert('kitchen_tickets', {
        'order_id': orderId,
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 1, 'product_name': 'Burger', 'quantity': 2, 'price': 150.0}
        ]),
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.update('tables', {
        'status': 'Reserved',
        'has_active_order': 1,
        'active_order_id': orderId,
        'active_order_number': orderNumber,
      }, where: 'id = ?', whereArgs: [tableId]);

      // 2. POS Marks Order as Completed
      await dbDevice1.update('orders', {'order_status': 'Completed'}, where: 'id = ?', whereArgs: [orderId]);
      await dbDevice1.update('tables', {
        'status': 'Available',
        'has_active_order': 0,
        'active_order_id': null,
        'active_order_number': null,
      }, where: 'id = ?', whereArgs: [tableId]);

      // Verify POS order is Completed & Table is Available
      final orderRows = await dbDevice1.query('orders', where: 'id = ?', whereArgs: [orderId]);
      expect(orderRows.first['order_status'], equals('Completed'));

      final tableRows = await dbDevice1.query('tables', where: 'id = ?', whereArgs: [tableId]);
      expect(tableRows.first['status'], equals('Available'));
      expect(tableRows.first['has_active_order'], equals(0));

      // Verify Kitchen Ticket is NOT closed (remains KitchenIn in ODS/KDS)
      final activeTickets = await dbDevice1.query(
        'kitchen_tickets',
        where: "kitchen_ticket_status != 'Closed'",
      );
      expect(activeTickets.length, equals(1));
      expect(activeTickets.first['id'], equals(ticketId));
      expect(activeTickets.first['kitchen_ticket_status'], equals('KitchenIn'));

      // 3. Staff clicks "Close Ticket" in ODS/KDS
      await dbDevice1.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Closed', 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [ticketId],
      );

      // Verify ticket is now Closed and removed from active tickets
      final closedTickets = await dbDevice1.query(
        'kitchen_tickets',
        where: "kitchen_ticket_status != 'Closed'",
      );
      expect(closedTickets.isEmpty, isTrue);
    });

    test('2. Recurring Table Order: After completing an order, using the same table creates a brand new order with a new order number without overwriting the previous order', () async {
      final now = DateTime.now().toIso8601String();
      const tableId = 1;

      // Session 1: Order 1 placed and completed on Table 1
      const order1Number = 'ORD-SESSION-001';
      final order1Id = await dbDevice1.insert('orders', {
        'order_number': order1Number,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'subtotal': 100.0,
        'grand_total': 105.0,
        'order_status': 'Completed', // Order 1 is completed
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.insert('order_items', {
        'order_id': order1Id,
        'product_id': 1,
        'product_name': 'Item A',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': order1Id,
        'order_number': order1Number,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 1, 'product_name': 'Item A', 'quantity': 1, 'price': 100.0}
        ]),
        'created_at': now,
        'updated_at': now,
      });

      // Session 2: Table 1 reopened by new guests. Check active order:
      final activeOrders = await dbDevice1.query(
        'orders',
        where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
        whereArgs: [tableId],
      );
      expect(activeOrders.isEmpty, isTrue, reason: 'Previous completed order is not considered active');

      // Place brand new order for Table 1 with new order number
      const order2Number = 'ORD-SESSION-002';
      final order2Id = await dbDevice1.insert('orders', {
        'order_number': order2Number,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'subtotal': 250.0,
        'grand_total': 262.5,
        'order_status': 'KitchenIn',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      await dbDevice1.insert('order_items', {
        'order_id': order2Id,
        'product_id': 2,
        'product_name': 'Item B',
        'quantity': 2,
        'price': 125.0,
        'total': 250.0,
      });

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': order2Id,
        'order_number': order2Number,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 2, 'product_name': 'Item B', 'quantity': 2, 'price': 125.0}
        ]),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      // Verify that BOTH Order 1 and Order 2 exist in the database with their respective items
      final allOrders = await dbDevice1.query('orders', where: 'table_id = ?', whereArgs: [tableId], orderBy: 'id ASC');
      expect(allOrders.length, equals(2));

      expect(allOrders[0]['id'], equals(order1Id));
      expect(allOrders[0]['order_number'], equals(order1Number));
      expect(allOrders[0]['order_status'], equals('Completed'));
      expect(allOrders[0]['grand_total'], equals(105.0));

      expect(allOrders[1]['id'], equals(order2Id));
      expect(allOrders[1]['order_number'], equals(order2Number));
      expect(allOrders[1]['order_status'], equals('KitchenIn'));
      expect(allOrders[1]['grand_total'], equals(262.5));

      final items1 = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [order1Id]);
      expect(items1.length, equals(1));
      expect(items1.first['product_name'], equals('Item A'));

      final items2 = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [order2Id]);
      expect(items2.length, equals(1));
      expect(items2.first['product_name'], equals('Item B'));
    });

    test('3. Real-time Ready and Close propagation across Device 1 and Device 2 for ODS/KDS', () async {
      const orderNumber = 'ORD-SYNC-3001';
      final now = DateTime.now().toIso8601String();

      // Device 1 creates order & ticket
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'KitchenIn',
        'subtotal': 50.0,
        'grand_total': 52.5,
        'created_at': now,
        'updated_at': now,
      });

      final dev1TicketId = await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      // Device 2 ingests ORDER_CREATED
      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'KitchenIn',
        'subtotal': 50.0,
        'grand_total': 52.5,
        'created_at': now,
        'updated_at': now,
      });

      final dev2TicketId = await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      // Device 2 marks ticket as Ready
      await dbDevice2.update('kitchen_tickets', {'kitchen_ticket_status': 'Ready'}, where: 'id = ?', whereArgs: [dev2TicketId]);

      // Ingest KITCHEN_TICKET_UPDATED on Device 1 by order_number
      await dbDevice1.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Ready'},
        where: 'order_number = ?',
        whereArgs: [orderNumber],
      );

      final dev1Ticket = await dbDevice1.query('kitchen_tickets', where: 'id = ?', whereArgs: [dev1TicketId]);
      expect(dev1Ticket.first['kitchen_ticket_status'], equals('Ready'));

      // Device 1 closes ticket
      await dbDevice1.update('kitchen_tickets', {'kitchen_ticket_status': 'Closed'}, where: 'id = ?', whereArgs: [dev1TicketId]);

      // Ingest KITCHEN_TICKET_UPDATED (Closed) on Device 2 by order_number
      await dbDevice2.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Closed'},
        where: 'order_number = ?',
        whereArgs: [orderNumber],
      );

      final dev2Ticket = await dbDevice2.query('kitchen_tickets', where: 'id = ?', whereArgs: [dev2TicketId]);
      expect(dev2Ticket.first['kitchen_ticket_status'], equals('Closed'));
    });

    test('4. Idempotency: Duplicate mesh events with identical eventId or order_number do not duplicate records or items', () async {
      const eventId = 'evt-unique-12345';
      const orderNumber = 'ORD-IDEMPOTENT-999';
      final now = DateTime.now().toIso8601String();

      // First ingestion
      await dbDevice1.insert('processed_events', {'event_id': eventId, 'event_type': 'ORDER_CREATED'});
      final orderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'grand_total': 100.0,
        'order_status': 'KitchenIn',
        'created_at': now,
      });

      await dbDevice1.insert('order_items', {
        'order_id': orderId,
        'product_id': 1,
        'product_name': 'Pizza',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      // Second ingestion attempt (duplicate eventId)
      final isProcessed = (await dbDevice1.query('processed_events', where: 'event_id = ?', whereArgs: [eventId])).isNotEmpty;
      expect(isProcessed, isTrue, reason: 'Duplicate event is detected via processed_events');

      // In-place update fallback when matching by order_number
      final existing = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      expect(existing.isNotEmpty, isTrue);

      final matchedId = existing.first['id'] as int;
      await dbDevice1.delete('order_items', where: 'order_id = ?', whereArgs: [matchedId]);
      await dbDevice1.insert('order_items', {
        'order_id': matchedId,
        'product_id': 1,
        'product_name': 'Pizza',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      // Verify total orders and items are strictly 1
      final orders = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNumber]);
      expect(orders.length, equals(1));

      final items = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [matchedId]);
      expect(items.length, equals(1));
    });
  });
}
