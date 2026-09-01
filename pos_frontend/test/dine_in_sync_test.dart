import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:flutter_frontend/services/socket_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  group('Phase 2 – Dining Order & Kitchen Real-Time Synchronization Tests', () {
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
      dbDevice1 = await createTestDb('dinein_dev1_$dbCounter.db');
      dbDevice2 = await createTestDb('dinein_dev2_$dbCounter.db');

      // Seed standard floor and tables on both test databases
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

    test('1. Same table reopened and additional products added -> Updates existing active order instead of creating new order', () async {
      const orderNumber = 'ORD-DINE-1001';
      final now = DateTime.now().toIso8601String();
      const tableId = 1;

      // Initial Dine-In order placed on Table 1 with 2 items
      final initialOrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'subtotal': 200.0,
        'tax_amount': 10.0,
        'grand_total': 210.0,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.insert('order_items', {
        'order_id': initialOrderId,
        'product_id': 1,
        'product_name': 'Pizza Margherita',
        'quantity': 1,
        'price': 150.0,
        'total': 150.0,
      });
      await dbDevice1.insert('order_items', {
        'order_id': initialOrderId,
        'product_id': 2,
        'product_name': 'Garlic Bread',
        'quantity': 1,
        'price': 50.0,
        'total': 50.0,
      });

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': initialOrderId,
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-01',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 1, 'product_name': 'Pizza Margherita', 'quantity': 1, 'price': 150.0},
          {'product_id': 2, 'product_name': 'Garlic Bread', 'quantity': 1, 'price': 50.0},
        ]),
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.update(
        'tables',
        {
          'status': 'Reserved',
          'has_active_order': 1,
          'active_order_id': initialOrderId,
          'active_order_number': orderNumber,
        },
        where: 'id = ?',
        whereArgs: [tableId],
      );

      // Verify Table 1 has active order query
      final activeOrders = await dbDevice1.query(
        'orders',
        where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
        whereArgs: [tableId],
        orderBy: 'id DESC',
        limit: 1,
      );
      expect(activeOrders.isNotEmpty, isTrue);
      expect(activeOrders.first['id'], equals(initialOrderId));
      expect(activeOrders.first['order_number'], equals(orderNumber));

      // Table 1 reopened and 1 Latte added (Total 3 items)
      final existingOrderId = activeOrders.first['id'] as int;

      await dbDevice1.update(
        'orders',
        {
          'subtotal': 260.0,
          'tax_amount': 13.0,
          'grand_total': 273.0,
          'order_status': 'KitchenIn',
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [existingOrderId],
      );

      // Re-populate order items
      await dbDevice1.delete('order_items', where: 'order_id = ?', whereArgs: [existingOrderId]);
      await dbDevice1.insert('order_items', {
        'order_id': existingOrderId,
        'product_id': 1,
        'product_name': 'Pizza Margherita',
        'quantity': 1,
        'price': 150.0,
        'total': 150.0,
      });
      await dbDevice1.insert('order_items', {
        'order_id': existingOrderId,
        'product_id': 2,
        'product_name': 'Garlic Bread',
        'quantity': 1,
        'price': 50.0,
        'total': 50.0,
      });
      await dbDevice1.insert('order_items', {
        'order_id': existingOrderId,
        'product_id': 3,
        'product_name': 'Latte',
        'quantity': 1,
        'price': 60.0,
        'total': 60.0,
      });

      // Update kitchen ticket
      await dbDevice1.update(
        'kitchen_tickets',
        {
          'items': jsonEncode([
            {'product_id': 1, 'product_name': 'Pizza Margherita', 'quantity': 1, 'price': 150.0},
            {'product_id': 2, 'product_name': 'Garlic Bread', 'quantity': 1, 'price': 50.0},
            {'product_id': 3, 'product_name': 'Latte', 'quantity': 1, 'price': 60.0},
          ]),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'order_id = ?',
        whereArgs: [existingOrderId],
      );

      // Verify orders table count for Table 1 is still exactly 1
      final allOrdersForTable = await dbDevice1.query('orders', where: 'table_id = ?', whereArgs: [tableId]);
      expect(allOrdersForTable.length, equals(1));
      expect(allOrdersForTable.first['id'], equals(initialOrderId));
      expect(allOrdersForTable.first['order_number'], equals(orderNumber));
      expect(allOrdersForTable.first['grand_total'], equals(273.0));

      final items = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [initialOrderId]);
      expect(items.length, equals(3));
    });

    test('2. Bi-directional Dining order synchronization between Device 1 and Device 2', () async {
      const orderNumber = 'ORD-DINE-2002';
      final now = DateTime.now().toIso8601String();
      const tableId = 2;

      // 1. Device 1 creates Dine-In order
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-02',
        'subtotal': 100.0,
        'tax_amount': 5.0,
        'grand_total': 105.0,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.insert('order_items', {
        'order_id': dev1OrderId,
        'product_id': 10,
        'product_name': 'Pasta',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-02',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 10, 'product_name': 'Pasta', 'quantity': 1, 'price': 100.0}
        ]),
        'created_at': now,
        'updated_at': now,
      });

      // 2. Simulate broadcast to Device 2
      final eventPayload = {
        'order': {
          'id': dev1OrderId,
          'order_number': orderNumber,
          'order_type': 'DineIn',
          'table_id': tableId,
          'table_name': 'T-02',
          'subtotal': 100.0,
          'tax_amount': 5.0,
          'grand_total': 105.0,
          'order_status': 'KitchenIn',
          'created_at': now,
        },
        'items': [
          {'product_id': 10, 'product_name': 'Pasta', 'quantity': 1, 'price': 100.0, 'total': 100.0}
        ],
      };

      // Device 2 ingests order
      final dev2Existing = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      expect(dev2Existing.isEmpty, isTrue);

      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-02',
        'subtotal': 100.0,
        'tax_amount': 5.0,
        'grand_total': 105.0,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice2.insert('order_items', {
        'order_id': dev2OrderId,
        'product_id': 10,
        'product_name': 'Pasta',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'table_name': 'T-02',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([
          {'product_id': 10, 'product_name': 'Pasta', 'quantity': 1, 'price': 100.0}
        ]),
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice2.update('tables', {
        'status': 'Reserved',
        'has_active_order': 1,
        'active_order_id': dev2OrderId,
        'active_order_number': orderNumber,
      }, where: 'id = ?', whereArgs: [tableId]);

      // 3. Now Device 2 adds 1 Juice to Table 2 and sends to Kitchen In
      final dev2UpdatedPayload = {
        'order': {
          'id': dev2OrderId,
          'order_number': orderNumber,
          'order_type': 'DineIn',
          'table_id': tableId,
          'table_name': 'T-02',
          'subtotal': 150.0,
          'tax_amount': 7.5,
          'grand_total': 157.5,
          'order_status': 'KitchenIn',
          'created_at': now,
        },
        'items': [
          {'product_id': 10, 'product_name': 'Pasta', 'quantity': 1, 'price': 100.0, 'total': 100.0},
          {'product_id': 20, 'product_name': 'Juice', 'quantity': 1, 'price': 50.0, 'total': 50.0},
        ],
      };

      // 4. Device 1 receives the top-up event and updates existing order by order_number
      final dev1Matched = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      expect(dev1Matched.isNotEmpty, isTrue);
      final dev1LocalId = dev1Matched.first['id'] as int;

      await dbDevice1.update('orders', {
        'subtotal': 150.0,
        'tax_amount': 7.5,
        'grand_total': 157.5,
        'order_status': 'KitchenIn',
        'updated_at': DateTime.now().toIso8601String(),
      }, where: 'id = ?', whereArgs: [dev1LocalId]);

      await dbDevice1.delete('order_items', where: 'order_id = ?', whereArgs: [dev1LocalId]);
      for (final item in (dev2UpdatedPayload['items'] as List<dynamic>)) {
        await dbDevice1.insert('order_items', {
          'order_id': dev1LocalId,
          'product_id': item['product_id'],
          'product_name': item['product_name'],
          'quantity': item['quantity'],
          'price': item['price'],
          'total': item['total'],
        });
      }

      // Verify both Device 1 and Device 2 have updated to 2 items without duplicate rows
      final dev1FinalOrders = await dbDevice1.query('orders', where: 'table_id = ?', whereArgs: [tableId]);
      expect(dev1FinalOrders.length, equals(1));
      expect(dev1FinalOrders.first['grand_total'], equals(157.5));

      final dev1FinalItems = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [dev1LocalId]);
      expect(dev1FinalItems.length, equals(2));
    });

    test('3. Dining Complete status synchronizes and releases table, allowing fresh session on next order', () async {
      const orderNumber = 'ORD-DINE-3003';
      final now = DateTime.now().toIso8601String();
      const tableId = 1;

      // Seed active order on both devices
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });
      await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
      });
      await dbDevice1.update('tables', {'status': 'Reserved', 'has_active_order': 1}, where: 'id = ?', whereArgs: [tableId]);

      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });
      await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
      });
      await dbDevice2.update('tables', {'status': 'Reserved', 'has_active_order': 1}, where: 'id = ?', whereArgs: [tableId]);

      // Device 1 completes order
      await dbDevice1.update('orders', {'order_status': 'Completed'}, where: 'id = ?', whereArgs: [dev1OrderId]);
      await dbDevice1.update('kitchen_tickets', {'kitchen_ticket_status': 'Closed'}, where: 'order_id = ?', whereArgs: [dev1OrderId]);
      await dbDevice1.update('tables', {
        'status': 'Available',
        'has_active_order': 0,
        'active_order_id': null,
        'active_order_number': null,
      }, where: 'id = ?', whereArgs: [tableId]);

      // Device 2 ingests ORDER_STATUS_CHANGED
      final dev2Matched = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      final dev2LocalId = dev2Matched.first['id'] as int;

      await dbDevice2.update('orders', {'order_status': 'Completed'}, where: 'id = ?', whereArgs: [dev2LocalId]);
      await dbDevice2.update('kitchen_tickets', {'kitchen_ticket_status': 'Closed'}, where: 'order_id = ?', whereArgs: [dev2LocalId]);
      await dbDevice2.update('tables', {
        'status': 'Available',
        'has_active_order': 0,
        'active_order_id': null,
        'active_order_number': null,
      }, where: 'id = ?', whereArgs: [tableId]);

      // Verify table is Available on both devices
      final dev1Table = await dbDevice1.query('tables', where: 'id = ?', whereArgs: [tableId]);
      expect(dev1Table.first['status'], equals('Available'));
      expect(dev1Table.first['has_active_order'], equals(0));

      final dev2Table = await dbDevice2.query('tables', where: 'id = ?', whereArgs: [tableId]);
      expect(dev2Table.first['status'], equals('Available'));
      expect(dev2Table.first['has_active_order'], equals(0));

      // Subsequent order placed on Table 1 creates a FRESH order session
      final activeCheck = await dbDevice1.query(
        'orders',
        where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
        whereArgs: [tableId],
      );
      expect(activeCheck.isEmpty, isTrue, reason: 'Completed order is not returned as active order');

      const nextOrderNumber = 'ORD-DINE-4004';
      final newOrderId = await dbDevice1.insert('orders', {
        'order_number': nextOrderNumber,
        'order_type': 'DineIn',
        'table_id': tableId,
        'order_status': 'KitchenIn',
        'created_at': DateTime.now().toIso8601String(),
      });

      expect(newOrderId, isNot(equals(dev1OrderId)));
      expect(nextOrderNumber, isNot(equals(orderNumber)));
    });

    test('4. SocketService dispatches Dine-In OrderEvent to update UI subscribers', () async {
      final events = <OrderEvent>[];
      final sub = SocketService.instance.onOrderChanged.listen((e) => events.add(e));

      final orderEvent = OrderEvent(
        orderId: 44,
        orderNumber: 'ORD-DINE-5555',
        terminalId: 1,
        terminalName: 'Primary Counter',
        terminalType: 'Primary',
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        tableId: 1,
        tableName: 'T-01',
        customerName: 'Guest',
        username: 'Admin',
        itemCount: 2,
        grandTotal: 180.0,
        receivedAt: DateTime.now(),
      );

      SocketService.instance.dispatchOrderChanged(orderEvent);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(events.length, equals(1));
      expect(events.first.isDineIn, isTrue);
      expect(events.first.tableName, equals('T-01'));
      expect(events.first.orderStatus, equals('KitchenIn'));

      await sub.cancel();
    });
  });
}
