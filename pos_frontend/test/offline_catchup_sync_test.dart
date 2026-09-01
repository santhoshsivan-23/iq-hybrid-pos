import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  group('Phase 4 – Offline-to-Online Full Data Synchronization Tests', () {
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
        CREATE TABLE IF NOT EXISTS categories (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'Active',
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS products (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          category_id INTEGER,
          product_name TEXT NOT NULL,
          price REAL NOT NULL,
          status TEXT NOT NULL DEFAULT 'Active',
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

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
      dbDevice1 = await createTestDb('offline_dev1_$dbCounter.db');
      dbDevice2 = await createTestDb('offline_dev2_$dbCounter.db');

      for (final db in [dbDevice1, dbDevice2]) {
        await db.insert('floors', {'id': 1, 'name': 'Main Floor'});
        await db.insert('tables', {'id': 1, 'floor_id': 1, 'table_name': 'T-01', 'status': 'Available'});
        await db.insert('tables', {'id': 2, 'floor_id': 1, 'table_name': 'T-02', 'status': 'Available'});
        await db.insert('categories', {'id': 1, 'name': 'Main Dishes'});
        await db.insert('products', {'id': 1, 'category_id': 1, 'product_name': 'Burger', 'price': 150.0});
      }
    });

    tearDown(() async {
      await dbDevice1.close();
      await dbDevice2.close();
    });

    /// Helper to merge catchup data into a target database
    Future<void> mergeCatchupData(ffi.Database targetDb, Map<String, dynamic> data) async {
      final orders = (data['orders'] as List<dynamic>?) ?? [];
      final orderItems = (data['order_items'] as List<dynamic>?) ?? [];
      final kitchenTickets = (data['kitchen_tickets'] as List<dynamic>?) ?? [];
      final tables = (data['tables'] as List<dynamic>?) ?? [];

      final itemsByIncomingOrderId = <dynamic, List<Map<String, dynamic>>>{};
      for (final item in orderItems) {
        final iMap = Map<String, dynamic>.from(item as Map);
        final incomingOrderId = iMap['order_id'];
        itemsByIncomingOrderId.putIfAbsent(incomingOrderId, () => []).add(iMap);
      }

      await targetDb.transaction((txn) async {
        // Tables
        for (final t in tables) {
          final tMap = Map<String, dynamic>.from(t as Map);
          await txn.insert('tables', tMap, conflictAlgorithm: ffi.ConflictAlgorithm.replace);
        }

        // Orders
        for (final o in orders) {
          final oMap = Map<String, dynamic>.from(o as Map);
          final orderNum = oMap['order_number'] as String?;
          if (orderNum == null || orderNum.isEmpty) continue;

          final incomingId = oMap['id'];
          final incomingUpdatedAt = oMap['updated_at'] as String? ?? oMap['created_at'] as String? ?? '';

          final existingOrders = await txn.query('orders', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);

          int localOrderId = 0;
          if (existingOrders.isNotEmpty) {
            final localOrder = existingOrders.first;
            localOrderId = localOrder['id'] as int;
            final localUpdatedAt = localOrder['updated_at'] as String? ?? localOrder['created_at'] as String? ?? '';

            if (incomingUpdatedAt.compareTo(localUpdatedAt) >= 0) {
              final updatePayload = Map<String, dynamic>.from(oMap);
              updatePayload.remove('id');
              await txn.update('orders', updatePayload, where: 'id = ?', whereArgs: [localOrderId]);
              await txn.delete('order_items', where: 'order_id = ?', whereArgs: [localOrderId]);

              final lineItems = itemsByIncomingOrderId[incomingId] ?? [];
              for (final item in lineItems) {
                final itemToInsert = Map<String, dynamic>.from(item);
                itemToInsert.remove('id');
                itemToInsert['order_id'] = localOrderId;
                await txn.insert('order_items', itemToInsert);
              }
            }
          } else {
            final insertPayload = Map<String, dynamic>.from(oMap);
            insertPayload.remove('id');
            localOrderId = await txn.insert('orders', insertPayload);

            final lineItems = itemsByIncomingOrderId[incomingId] ?? [];
            for (final item in lineItems) {
              final itemToInsert = Map<String, dynamic>.from(item);
              itemToInsert.remove('id');
              itemToInsert['order_id'] = localOrderId;
              await txn.insert('order_items', itemToInsert);
            }
          }
        }

        // Kitchen Tickets
        for (final kt in kitchenTickets) {
          final ktMap = Map<String, dynamic>.from(kt as Map);
          final orderNum = ktMap['order_number'] as String?;
          if (orderNum == null || orderNum.isEmpty) continue;

          final existingTickets = await txn.query('kitchen_tickets', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);
          final linkedOrders = await txn.query('orders', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);
          final localOrderId = linkedOrders.isNotEmpty ? linkedOrders.first['id'] as int : 0;

          if (existingTickets.isNotEmpty) {
            final localTicketId = existingTickets.first['id'] as int;
            final updatePayload = Map<String, dynamic>.from(ktMap);
            updatePayload.remove('id');
            if (localOrderId > 0) updatePayload['order_id'] = localOrderId;
            await txn.update('kitchen_tickets', updatePayload, where: 'id = ?', whereArgs: [localTicketId]);
          } else {
            final insertPayload = Map<String, dynamic>.from(ktMap);
            insertPayload.remove('id');
            if (localOrderId > 0) insertPayload['order_id'] = localOrderId;
            await txn.insert('kitchen_tickets', insertPayload);
          }
        }
      });
    }

    test('1. 1-Month Offline Catchup Simulation: Device 1 was offline for 30 days while Device 2 created 50 orders and tickets', () async {
      // Seed 50 orders on Device 2 spanning 30 days
      for (int i = 1; i <= 50; i++) {
        final orderDate = DateTime.now().subtract(Duration(days: 30 - i)).toIso8601String();
        final orderNum = 'ORD-MONTH-${1000 + i}';
        final isDineIn = i % 2 == 0;
        final oId = await dbDevice2.insert('orders', {
          'order_number': orderNum,
          'order_type': isDineIn ? 'DineIn' : 'QuickSale',
          'table_id': isDineIn ? (i % 2) + 1 : null,
          'subtotal': 150.0 * i,
          'tax_amount': 7.5 * i,
          'grand_total': 157.5 * i,
          'order_status': i > 40 ? 'KitchenIn' : 'Completed',
          'created_at': orderDate,
          'updated_at': orderDate,
        });

        await dbDevice2.insert('order_items', {
          'order_id': oId,
          'product_id': 1,
          'product_name': 'Burger',
          'quantity': i,
          'price': 150.0,
          'total': 150.0 * i,
        });

        await dbDevice2.insert('kitchen_tickets', {
          'order_id': oId,
          'order_number': orderNum,
          'order_type': isDineIn ? 'DineIn' : 'QuickSale',
          'kitchen_ticket_status': i > 40 ? 'KitchenIn' : 'Closed',
          'items': jsonEncode([
            {'product_id': 1, 'product_name': 'Burger', 'quantity': i, 'price': 150.0}
          ]),
          'created_at': orderDate,
          'updated_at': orderDate,
        });
      }

      // Verify Device 2 has 50 orders and Device 1 has 0
      final dev2Orders = await dbDevice2.query('orders');
      expect(dev2Orders.length, equals(50));
      final dev1PreOrders = await dbDevice1.query('orders');
      expect(dev1PreOrders.length, equals(0));

      // Device 1 reconnects after 1 month offline and requests catch-up data from Device 2
      final exportOrders = await dbDevice2.query('orders');
      final exportItems = await dbDevice2.query('order_items');
      final exportTickets = await dbDevice2.query('kitchen_tickets');
      final exportTables = await dbDevice2.query('tables');

      final catchupPayload = {
        'orders': exportOrders,
        'order_items': exportItems,
        'kitchen_tickets': exportTickets,
        'tables': exportTables,
      };

      // Device 1 applies catchup
      await mergeCatchupData(dbDevice1, catchupPayload);

      // Verify Device 1 now has all 50 orders, 50 order_items, 50 tickets with 0 duplicates
      final dev1Orders = await dbDevice1.query('orders', orderBy: 'id ASC');
      expect(dev1Orders.length, equals(50));

      final dev1Items = await dbDevice1.query('order_items');
      expect(dev1Items.length, equals(50));

      final dev1Tickets = await dbDevice1.query('kitchen_tickets');
      expect(dev1Tickets.length, equals(50));

      // Verify data integrity for first and last orders
      expect(dev1Orders.first['order_number'], equals('ORD-MONTH-1001'));
      expect(dev1Orders.first['grand_total'], equals(157.5));
      expect(dev1Orders.last['order_number'], equals('ORD-MONTH-1050'));
      expect(dev1Orders.last['grand_total'], equals(157.5 * 50));
    });

    test('2. Bi-directional Offline Merging: Merges offline orders created on both devices without data loss', () async {
      final now = DateTime.now().toIso8601String();

      // Device 1 creates 5 orders while offline
      for (int i = 1; i <= 5; i++) {
        final oId = await dbDevice1.insert('orders', {
          'order_number': 'ORD-DEV1-00$i',
          'order_type': 'QuickSale',
          'grand_total': 100.0 * i,
          'order_status': 'Completed',
          'created_at': now,
          'updated_at': now,
        });
        await dbDevice1.insert('order_items', {
          'order_id': oId,
          'product_id': 1,
          'product_name': 'Burger',
          'quantity': i,
          'price': 100.0,
          'total': 100.0 * i,
        });
      }

      // Device 2 creates 10 orders while offline
      for (int i = 1; i <= 10; i++) {
        final oId = await dbDevice2.insert('orders', {
          'order_number': 'ORD-DEV2-00$i',
          'order_type': 'QuickSale',
          'grand_total': 200.0 * i,
          'order_status': 'Completed',
          'created_at': now,
          'updated_at': now,
        });
        await dbDevice2.insert('order_items', {
          'order_id': oId,
          'product_id': 1,
          'product_name': 'Burger',
          'quantity': i,
          'price': 200.0,
          'total': 200.0 * i,
        });
      }

      // Device 1 merges Device 2's dataset
      final dev2Payload = {
        'orders': await dbDevice2.query('orders'),
        'order_items': await dbDevice2.query('order_items'),
        'kitchen_tickets': await dbDevice2.query('kitchen_tickets'),
        'tables': await dbDevice2.query('tables'),
      };
      await mergeCatchupData(dbDevice1, dev2Payload);

      // Device 2 merges Device 1's dataset
      final dev1Payload = {
        'orders': await dbDevice1.query('orders'),
        'order_items': await dbDevice1.query('order_items'),
        'kitchen_tickets': await dbDevice1.query('kitchen_tickets'),
        'tables': await dbDevice1.query('tables'),
      };
      await mergeCatchupData(dbDevice2, dev1Payload);

      // Verify both Device 1 and Device 2 now contain exactly 15 orders
      final dev1FinalOrders = await dbDevice1.query('orders');
      final dev2FinalOrders = await dbDevice2.query('orders');
      expect(dev1FinalOrders.length, equals(15));
      expect(dev2FinalOrders.length, equals(15));

      final dev1FinalItems = await dbDevice1.query('order_items');
      final dev2FinalItems = await dbDevice2.query('order_items');
      expect(dev1FinalItems.length, equals(15));
      expect(dev2FinalItems.length, equals(15));
    });

    test('3. Conflict Resolution (Last-Write-Wins): Newer state on peer updates existing order cleanly', () async {
      const orderNum = 'ORD-CONFLICT-777';
      final t0 = DateTime.now().subtract(const Duration(hours: 2)).toIso8601String();
      final t1 = DateTime.now().toIso8601String();

      // Device 1 had the order in Pending at T0 with 1 item
      final dev1OId = await dbDevice1.insert('orders', {
        'order_number': orderNum,
        'grand_total': 100.0,
        'order_status': 'Pending',
        'created_at': t0,
        'updated_at': t0,
      });
      await dbDevice1.insert('order_items', {
        'order_id': dev1OId,
        'product_id': 1,
        'product_name': 'Burger',
        'quantity': 1,
        'price': 100.0,
        'total': 100.0,
      });

      // Device 2 updated the order to Completed at T1 with 2 items
      final dev2OId = await dbDevice2.insert('orders', {
        'order_number': orderNum,
        'grand_total': 200.0,
        'order_status': 'Completed',
        'created_at': t0,
        'updated_at': t1,
      });
      await dbDevice2.insert('order_items', {
        'order_id': dev2OId,
        'product_id': 1,
        'product_name': 'Burger',
        'quantity': 2,
        'price': 100.0,
        'total': 200.0,
      });

      // Merge Device 2 state into Device 1
      final payload = {
        'orders': await dbDevice2.query('orders', where: 'order_number = ?', whereArgs: [orderNum]),
        'order_items': await dbDevice2.query('order_items', where: 'order_id = ?', whereArgs: [dev2OId]),
      };
      await mergeCatchupData(dbDevice1, payload);

      // Verify Device 1 order was updated to Completed with 2 items and no duplicate order rows
      final orders = await dbDevice1.query('orders', where: 'order_number = ?', whereArgs: [orderNum]);
      expect(orders.length, equals(1));
      expect(orders.first['order_status'], equals('Completed'));
      expect(orders.first['grand_total'], equals(200.0));

      final items = await dbDevice1.query('order_items', where: 'order_id = ?', whereArgs: [dev1OId]);
      expect(items.length, equals(1));
      expect(items.first['quantity'], equals(2));
      expect(items.first['total'], equals(200.0));
    });

    test('4. Idempotency: Applying the catch-up synchronization multiple times produces identical results', () async {
      final now = DateTime.now().toIso8601String();
      for (int i = 1; i <= 5; i++) {
        final oId = await dbDevice2.insert('orders', {
          'order_number': 'ORD-IDEMP-00$i',
          'grand_total': 50.0 * i,
          'created_at': now,
          'updated_at': now,
        });
        await dbDevice2.insert('order_items', {
          'order_id': oId,
          'product_id': 1,
          'product_name': 'Burger',
          'quantity': 1,
          'price': 50.0 * i,
          'total': 50.0 * i,
        });
      }

      final payload = {
        'orders': await dbDevice2.query('orders'),
        'order_items': await dbDevice2.query('order_items'),
      };

      // Apply pass 1
      await mergeCatchupData(dbDevice1, payload);
      // Apply pass 2 (redundant duplicate)
      await mergeCatchupData(dbDevice1, payload);
      // Apply pass 3 (redundant duplicate)
      await mergeCatchupData(dbDevice1, payload);

      final finalOrders = await dbDevice1.query('orders');
      expect(finalOrders.length, equals(5));

      final finalItems = await dbDevice1.query('order_items');
      expect(finalItems.length, equals(5));
    });
  });
}
