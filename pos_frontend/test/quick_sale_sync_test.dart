import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:flutter_frontend/services/socket_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  group('Phase 1 – Quick Sale Real-Time IP Synchronization Tests', () {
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
      dbDevice1 = await createTestDb('dev1_$dbCounter.db');
      dbDevice2 = await createTestDb('dev2_$dbCounter.db');
    });

    tearDown(() async {
      await dbDevice1.close();
      await dbDevice2.close();
    });

    test('1. Device 1 creates Quick Sale order -> Device 2 ingests by order_number without duplicates', () async {
      const orderNumber = 'ORD-QS-1001';
      final now = DateTime.now().toIso8601String();

      // Device 1 inserts order
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'customer_name': 'Alice',
        'subtotal': 100.0,
        'tax_amount': 5.0,
        'grand_total': 105.0,
        'order_status': 'Pending',
        'payment_status': 'Paid',
        'payment_method': 'Cash',
        'created_at': now,
        'updated_at': now,
      });

      await dbDevice1.insert('order_items', {
        'order_id': dev1OrderId,
        'product_id': 10,
        'product_name': 'Burger',
        'quantity': 2,
        'price': 50.0,
        'total': 100.0,
      });

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode([{'product_id': 10, 'product_name': 'Burger', 'quantity': 2, 'price': 50.0}]),
        'created_at': now,
        'updated_at': now,
      });

      // Simulate ORDER_CREATED event sent over network to Device 2
      final eventPayload = {
        'order': {
          'id': dev1OrderId,
          'order_number': orderNumber,
          'order_type': 'QuickSale',
          'customer_name': 'Alice',
          'subtotal': 100.0,
          'tax_amount': 5.0,
          'grand_total': 105.0,
          'order_status': 'Pending',
          'payment_status': 'Paid',
          'payment_method': 'Cash',
          'created_at': now,
        },
        'items': [
          {'product_id': 10, 'product_name': 'Burger', 'quantity': 2, 'price': 50.0, 'total': 100.0}
        ],
      };

      // Device 2 processes ORDER_CREATED
      final orderData = eventPayload['order'] as Map<String, dynamic>;
      final items = eventPayload['items'] as List<dynamic>;

      // Device 2 checks for existing order by order_number
      final existing = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      expect(existing.isEmpty, isTrue);

      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': orderData['order_type'],
        'customer_name': orderData['customer_name'],
        'subtotal': orderData['subtotal'],
        'tax_amount': orderData['tax_amount'],
        'grand_total': orderData['grand_total'],
        'order_status': orderData['order_status'],
        'payment_status': orderData['payment_status'],
        'payment_method': orderData['payment_method'],
        'created_at': orderData['created_at'],
        'updated_at': now,
      });

      for (final it in items) {
        await dbDevice2.insert('order_items', {
          'order_id': dev2OrderId,
          'product_id': it['product_id'],
          'product_name': it['product_name'],
          'quantity': it['quantity'],
          'price': it['price'],
          'total': it['total'],
        });
      }

      await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode(items),
        'created_at': now,
        'updated_at': now,
      });

      // Verify Device 2 has the exact order
      final dev2Orders = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber]);
      expect(dev2Orders.length, equals(1));
      expect(dev2Orders.first['order_number'], equals(orderNumber));
      expect(dev2Orders.first['order_status'], equals('Pending'));
      expect(dev2Orders.first['grand_total'], equals(105.0));

      final dev2Items = await dbDevice2.query('order_items', where: 'order_id = ?', whereArgs: [dev2OrderId]);
      expect(dev2Items.length, equals(1));
      expect(dev2Items.first['product_name'], equals('Burger'));
    });

    test('2. Status transition Pending -> KitchenIn on Device 2 synchronizes back to Device 1 using order_number (cross-device ID mismatch test)', () async {
      const orderNumber = 'ORD-QS-2002';
      final now = DateTime.now().toIso8601String();

      // Seed Device 1 with dummy prior orders so IDs differ
      await dbDevice1.insert('orders', {'order_number': 'ORD-DUMMY-1', 'order_type': 'QuickSale'});
      await dbDevice1.insert('orders', {'order_number': 'ORD-DUMMY-2', 'order_type': 'QuickSale'});
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'Pending',
        'created_at': now,
        'updated_at': now,
      }); // id = 3 on Device 1

      await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      // Seed Device 2 with single order (id = 1 on Device 2)
      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'Pending',
        'created_at': now,
        'updated_at': now,
      }); // id = 1 on Device 2

      await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      expect(dev1OrderId, isNot(equals(dev2OrderId)), reason: 'Device 1 and Device 2 have different row IDs for the same order');

      // Device 2 moves order to KitchenIn
      const newStatus = 'KitchenIn';
      await dbDevice2.update('orders', {'order_status': newStatus}, where: 'id = ?', whereArgs: [dev2OrderId]);

      // Broadcast payload from Device 2 includes order_number
      final broadcastPayload = {
        'order_id': dev2OrderId, // 1
        'order_number': orderNumber, // 'ORD-QS-2002'
        'order_status': newStatus,
      };

      // Device 1 receives ORDER_STATUS_CHANGED and resolves by order_number
      final targetOrderNumber = broadcastPayload['order_number'] as String;
      final dev1Matched = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [targetOrderNumber], limit: 1);
      expect(dev1Matched.isNotEmpty, isTrue);

      final localOrderId = dev1Matched.first['id'] as int;
      expect(localOrderId, equals(dev1OrderId)); // Resolves correctly to 3 on Device 1!

      await dbDevice1.update('orders', {'order_status': newStatus}, where: 'id = ?', whereArgs: [localOrderId]);

      // Verify Device 1 order status is updated to KitchenIn
      final dev1Updated = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNumber]);
      expect(dev1Updated.first['order_status'], equals('KitchenIn'));
    });

    test('3. Status transition KitchenIn -> Completed closes ticket and updates status across devices', () async {
      const orderNumber = 'ORD-QS-3003';
      final now = DateTime.now().toIso8601String();

      // Setup on Device 1
      final dev1OrderId = await dbDevice1.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });
      await dbDevice1.insert('kitchen_tickets', {
        'order_id': dev1OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      // Setup on Device 2
      final dev2OrderId = await dbDevice2.insert('orders', {
        'order_number': orderNumber,
        'order_type': 'QuickSale',
        'order_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });
      await dbDevice2.insert('kitchen_tickets', {
        'order_id': dev2OrderId,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
        'updated_at': now,
      });

      // Device 1 completes order
      const completedStatus = 'Completed';
      await dbDevice1.update('orders', {'order_status': completedStatus}, where: 'id = ?', whereArgs: [dev1OrderId]);
      await dbDevice1.update('kitchen_tickets', {'kitchen_ticket_status': 'Closed'}, where: 'order_id = ?', whereArgs: [dev1OrderId]);

      // Device 2 receives ORDER_STATUS_CHANGED
      final dev2Matched = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber], limit: 1);
      final dev2LocalId = dev2Matched.first['id'] as int;

      await dbDevice2.update('orders', {'order_status': completedStatus}, where: 'id = ?', whereArgs: [dev2LocalId]);
      await dbDevice2.update('kitchen_tickets', {'kitchen_ticket_status': 'Closed'}, where: 'order_id = ?', whereArgs: [dev2LocalId]);

      // Verify both devices have Completed order and Closed ticket
      final dev1Order = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNumber]);
      final dev1Ticket = await dbDevice1.query('kitchen_tickets', where: 'order_number = ?', whereArgs: [orderNumber]);
      expect(dev1Order.first['order_status'], equals('Completed'));
      expect(dev1Ticket.first['kitchen_ticket_status'], equals('Closed'));

      final dev2Order = await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNumber]);
      final dev2Ticket = await dbDevice2.query('kitchen_tickets', where: 'order_number = ?', whereArgs: [orderNumber]);
      expect(dev2Order.first['order_status'], equals('Completed'));
      expect(dev2Ticket.first['kitchen_ticket_status'], equals('Closed'));
    });

    test('4. KITCHEN_TICKET_UPDATED synchronizes Ready state across devices using order_number', () async {
      const orderNumber = 'ORD-QS-4004';
      final now = DateTime.now().toIso8601String();

      await dbDevice1.insert('kitchen_tickets', {
        'id': 101,
        'order_id': 1,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
      });

      await dbDevice2.insert('kitchen_tickets', {
        'id': 505, // different local ticket id on Device 2
        'order_id': 8,
        'order_number': orderNumber,
        'kitchen_ticket_status': 'KitchenIn',
        'created_at': now,
      });

      // Device 1 marks ticket as Ready
      final broadcastPayload = {
        'ticket_id': 101,
        'order_id': 1,
        'order_number': orderNumber,
        'status': 'Ready',
      };

      // Device 2 matches by order_number
      final dev2TicketRows = await dbDevice2.query('kitchen_tickets', where: 'order_number = ?', whereArgs: [broadcastPayload['order_number']], limit: 1);
      expect(dev2TicketRows.isNotEmpty, isTrue);

      final localTicketId = dev2TicketRows.first['id'] as int;
      expect(localTicketId, equals(505));

      await dbDevice2.update('kitchen_tickets', {'kitchen_ticket_status': 'Ready'}, where: 'id = ?', whereArgs: [localTicketId]);

      final dev2UpdatedTicket = await dbDevice2.query('kitchen_tickets', where: 'id = ?', whereArgs: [505]);
      expect(dev2UpdatedTicket.first['kitchen_ticket_status'], equals('Ready'));
    });

    test('5. SocketService dispatches OrderEvent and triggers live subscribers', () async {
      final orderEvents = <OrderEvent>[];
      final sub = SocketService.instance.onOrderChanged.listen((e) => orderEvents.add(e));

      final orderEvent = OrderEvent(
        orderId: 99,
        orderNumber: 'ORD-TEST-99',
        terminalId: 1,
        terminalName: 'Counter',
        terminalType: 'Primary',
        orderType: 'QuickSale',
        orderStatus: 'KitchenIn',
        tableId: null,
        tableName: null,
        customerName: 'Bob',
        username: 'Admin',
        itemCount: 3,
        grandTotal: 45.0,
        receivedAt: DateTime.now(),
      );

      SocketService.instance.dispatchOrderChanged(orderEvent);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(orderEvents.length, equals(1));
      expect(orderEvents.first.orderNumber, equals('ORD-TEST-99'));
      expect(orderEvents.first.orderStatus, equals('KitchenIn'));

      await sub.cancel();
    });
  });
}
