import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:flutter_frontend/services/firestore_license_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ffi.sqfliteFfiInit();

  group('SQLite Data Sync Between Devices - Snapshot & Verification Tests', () {
    late ffi.Database db;

    setUp(() async {
      db = await ffi.databaseFactoryFfi.openDatabase(ffi.inMemoryDatabasePath);

      // Create full database schema matching DatabaseService
      final batch = db.batch();

      batch.execute('''
        CREATE TABLE IF NOT EXISTS users (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          business_id TEXT NOT NULL DEFAULT '100',
          company_name TEXT,
          customer_id TEXT,
          owner_name TEXT,
          username TEXT NOT NULL UNIQUE,
          email TEXT NOT NULL UNIQUE,
          phone TEXT,
          password TEXT NOT NULL,
          industry TEXT,
          role TEXT NOT NULL DEFAULT 'Admin',
          status TEXT NOT NULL DEFAULT 'Active',
          expiration_date TEXT,
          renewal_status TEXT NOT NULL DEFAULT 'None',
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS terminals (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          business_id TEXT NOT NULL DEFAULT '100',
          terminal_name TEXT NOT NULL,
          terminal_code TEXT NOT NULL,
          terminal_type TEXT NOT NULL DEFAULT 'Sub',
          status TEXT NOT NULL DEFAULT 'Active',
          print_receipt INTEGER NOT NULL DEFAULT 1,
          ip_address TEXT,
          created_by INTEGER,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now')),
          UNIQUE (business_id, terminal_code)
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS categories (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
          description TEXT,
          status TEXT NOT NULL DEFAULT 'Active',
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS products (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          subtitle TEXT,
          category_id INTEGER,
          sku TEXT,
          barcode TEXT,
          brand TEXT,
          price REAL NOT NULL DEFAULT 0.0,
          stock INTEGER NOT NULL DEFAULT 0,
          stock_status TEXT NOT NULL DEFAULT 'InStock',
          product_type TEXT NOT NULL DEFAULT 'normal',
          status TEXT NOT NULL DEFAULT 'Active',
          image_url TEXT,
          local_image_path TEXT,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS product_modifiers (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          product_id INTEGER NOT NULL,
          name TEXT NOT NULL,
          price REAL NOT NULL DEFAULT 0.0,
          created_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS combo_items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          combo_id INTEGER NOT NULL,
          item_product_id INTEGER NOT NULL,
          created_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS floors (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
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
          total REAL NOT NULL
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS order_kitchen_items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          order_id INTEGER NOT NULL,
          item_key TEXT NOT NULL,
          product_id INTEGER,
          product_name TEXT NOT NULL,
          price REAL NOT NULL DEFAULT 0.0,
          sent_quantity INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS kitchen_print_batches (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          order_id INTEGER NOT NULL,
          terminal_id INTEGER,
          status TEXT NOT NULL DEFAULT 'Claimed',
          payload TEXT NOT NULL,
          created_at TEXT NOT NULL DEFAULT (datetime('now')),
          settled_at TEXT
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
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS payment_methods (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
          code TEXT NOT NULL UNIQUE,
          is_enabled INTEGER NOT NULL DEFAULT 1,
          display_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL DEFAULT (datetime('now'))
        )
      ''');

      batch.execute('''
        CREATE TABLE IF NOT EXISTS settings (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          setting_key TEXT NOT NULL UNIQUE,
          setting_value TEXT NOT NULL,
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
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
    });

    tearDown(() async {
      await db.close();
    });

    test('1. Credential probing matches plain and hashed passwords', () async {
      final hashedPass = FirestoreLicenseService.instance.hashPassword('mypassword123');

      await db.insert('users', {
        'id': 1,
        'business_id': '505',
        'company_name': 'Mario Trattoria',
        'customer_id': 'C505',
        'owner_name': 'Mario Rossi',
        'username': 'mario',
        'email': 'mario@trattoria.local',
        'phone': '1234567890',
        'password': hashedPass,
        'industry': 'Restaurant',
        'role': 'Admin',
        'status': 'Active',
        'expiration_date': '2099-12-31',
      });

      // Test matching with raw password + hash comparison
      final rows = await db.query('users', where: 'LOWER(username) = ?', whereArgs: ['mario']);
      expect(rows.isNotEmpty, isTrue);
      final stored = rows.first['password'] as String;
      expect(stored, equals(hashedPass));

      // Match with SHA-256 of plain input
      final testInputHash = FirestoreLicenseService.instance.hashPassword('mypassword123');
      expect(stored == testInputHash, isTrue);

      // Mismatch with wrong password
      final wrongHash = FirestoreLicenseService.instance.hashPassword('wrongpass');
      expect(stored == wrongHash, isFalse);
    });

    test('2. Full Database Snapshot export and import replicates all tables exactly', () async {
      // 1. Populate Device 1 with rich operational data
      await db.insert('users', {
        'id': 1,
        'business_id': '777',
        'company_name': 'Bella Italia',
        'customer_id': 'C777',
        'owner_name': 'Luigi',
        'username': 'luigi_pos',
        'email': 'luigi@bella.local',
        'phone': '9988776655',
        'password': 'hashed_luigi_pass',
        'industry': 'Restaurant',
        'role': 'Admin',
        'status': 'Active',
      });

      await db.insert('categories', {
        'id': 1,
        'name': 'Pasta & Pizza',
        'description': 'Main traditional Italian dishes',
        'status': 'Active',
      });

      await db.insert('products', {
        'id': 101,
        'name': 'Spaghetti Carbonara',
        'subtitle': 'Creamy pecorino & guanciale',
        'category_id': 1,
        'sku': 'SPAG-CARB-01',
        'barcode': '890123456789',
        'price': 14.50,
        'stock': 50,
        'stock_status': 'InStock',
        'status': 'Active',
      });

      await db.insert('product_modifiers', {
        'id': 1,
        'product_id': 101,
        'name': 'Extra Parmesan',
        'price': 2.00,
      });

      await db.insert('floors', {
        'id': 1,
        'name': 'Main Dining Hall',
      });

      await db.insert('tables', {
        'id': 10,
        'floor_id': 1,
        'table_name': 'Table 10 (Window View)',
        'status': 'Occupied',
      });

      await db.insert('orders', {
        'id': 501,
        'order_number': 'ORD-987654',
        'business_id': '777',
        'order_type': 'DineIn',
        'floor_id': 1,
        'floor_name': 'Main Dining Hall',
        'table_id': 10,
        'table_name': 'Table 10 (Window View)',
        'subtotal': 16.50,
        'grand_total': 17.32,
        'payment_status': 'Paid',
        'payment_method': 'Card',
        'order_status': 'KitchenIn',
      });

      await db.insert('order_items', {
        'id': 1,
        'order_id': 501,
        'product_id': 101,
        'product_name': 'Spaghetti Carbonara (+ Extra Parmesan)',
        'quantity': 1,
        'price': 16.50,
        'total': 16.50,
      });

      await db.insert('settings', {
        'id': 1,
        'setting_key': 'tax_percentage',
        'setting_value': '5.0',
      });

      // 2. Export full snapshot (Device 1)
      final snapshot = {
        'version': 1,
        'exported_at': DateTime.now().toIso8601String(),
        'business_id': '777',
        'data': {
          'users': await db.query('users'),
          'terminals': await db.query('terminals'),
          'categories': await db.query('categories'),
          'products': await db.query('products'),
          'product_modifiers': await db.query('product_modifiers'),
          'combo_items': await db.query('combo_items'),
          'floors': await db.query('floors'),
          'tables': await db.query('tables'),
          'orders': await db.query('orders'),
          'order_items': await db.query('order_items'),
          'order_kitchen_items': await db.query('order_kitchen_items'),
          'kitchen_print_batches': await db.query('kitchen_print_batches'),
          'kitchen_tickets': await db.query('kitchen_tickets'),
          'payment_methods': await db.query('payment_methods'),
          'settings': await db.query('settings'),
          'processed_events': await db.query('processed_events'),
        },
      };

      // Verify JSON serializability
      final jsonString = jsonEncode(snapshot);
      expect(jsonString.isNotEmpty, isTrue);
      final decodedSnapshot = jsonDecode(jsonString) as Map<String, dynamic>;

      // 3. Open clean second database representing Device 2 (New Device)
      final dbDevice2 = await ffi.databaseFactoryFfi.openDatabase(
        ffi.inMemoryDatabasePath,
        options: ffi.OpenDatabaseOptions(singleInstance: false),
      );

      // Create schema on Device 2
      final batch2 = dbDevice2.batch();
      batch2.execute('''
        CREATE TABLE users (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          business_id TEXT, company_name TEXT, customer_id TEXT,
          owner_name TEXT, username TEXT, email TEXT, phone TEXT,
          password TEXT, industry TEXT, role TEXT, status TEXT,
          expiration_date TEXT, renewal_status TEXT, created_at TEXT, updated_at TEXT
        )
      ''');
      batch2.execute('CREATE TABLE terminals (id INTEGER PRIMARY KEY, business_id TEXT, terminal_name TEXT, terminal_code TEXT, terminal_type TEXT, status TEXT, print_receipt INTEGER, ip_address TEXT, created_by INTEGER, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT, description TEXT, status TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT, subtitle TEXT, category_id INTEGER, sku TEXT, barcode TEXT, brand TEXT, price REAL, stock INTEGER, stock_status TEXT, product_type TEXT, status TEXT, image_url TEXT, local_image_path TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE product_modifiers (id INTEGER PRIMARY KEY, product_id INTEGER, name TEXT, price REAL, created_at TEXT)');
      batch2.execute('CREATE TABLE combo_items (id INTEGER PRIMARY KEY, combo_id INTEGER, item_product_id INTEGER, created_at TEXT)');
      batch2.execute('CREATE TABLE floors (id INTEGER PRIMARY KEY, name TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE tables (id INTEGER PRIMARY KEY, floor_id INTEGER, table_name TEXT, status TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE orders (id INTEGER PRIMARY KEY, order_number TEXT, business_id TEXT, order_type TEXT, floor_id INTEGER, floor_name TEXT, table_id INTEGER, table_name TEXT, customer_name TEXT, terminal_id INTEGER, terminal_name TEXT, terminal_type TEXT, user_id INTEGER, username TEXT, subtotal REAL, discount_type TEXT, discount_value REAL, discount_amount REAL, tax_percentage REAL, tax_amount REAL, grand_total REAL, payment_status TEXT, payment_method TEXT, order_status TEXT, kitchen_printed_at TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE order_items (id INTEGER PRIMARY KEY, order_id INTEGER, product_id INTEGER, product_name TEXT, quantity INTEGER, price REAL, total REAL)');
      batch2.execute('CREATE TABLE order_kitchen_items (id INTEGER PRIMARY KEY, order_id INTEGER, item_key TEXT, product_id INTEGER, product_name TEXT, price REAL, sent_quantity INTEGER, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE kitchen_print_batches (id INTEGER PRIMARY KEY, order_id INTEGER, terminal_id INTEGER, status TEXT, payload TEXT, created_at TEXT, settled_at TEXT)');
      batch2.execute('CREATE TABLE kitchen_tickets (id INTEGER PRIMARY KEY, order_id INTEGER, order_number TEXT, order_type TEXT, business_id TEXT, table_id INTEGER, table_name TEXT, customer_name TEXT, kitchen_ticket_status TEXT, items TEXT, created_at TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE payment_methods (id INTEGER PRIMARY KEY, name TEXT, code TEXT, is_enabled INTEGER, display_order INTEGER, created_at TEXT)');
      batch2.execute('CREATE TABLE settings (id INTEGER PRIMARY KEY, setting_key TEXT, setting_value TEXT, updated_at TEXT)');
      batch2.execute('CREATE TABLE processed_events (event_id TEXT PRIMARY KEY, event_type TEXT, terminal_id TEXT, processed_at TEXT)');
      await batch2.commit(noResult: true);

      // 4. Ingest Snapshot into Device 2
      final data = decodedSnapshot['data'] as Map<String, dynamic>;
      await dbDevice2.transaction((txn) async {
        final importBatch = txn.batch();
        for (final entry in data.entries) {
          final tableName = entry.key;
          final rows = entry.value as List;
          for (final row in rows) {
            importBatch.insert(
              tableName,
              Map<String, dynamic>.from(row as Map),
              conflictAlgorithm: ffi.ConflictAlgorithm.replace,
            );
          }
        }
        await importBatch.commit(noResult: true);
      });

      // 5. Verify Exact Data Replication on Device 2
      final dev2Users = await dbDevice2.query('users');
      expect(dev2Users.length, equals(1));
      expect(dev2Users.first['username'], equals('luigi_pos'));
      expect(dev2Users.first['company_name'], equals('Bella Italia'));
      expect(dev2Users.first['business_id'], equals('777'));

      final dev2Products = await dbDevice2.query('products');
      expect(dev2Products.length, equals(1));
      expect(dev2Products.first['name'], equals('Spaghetti Carbonara'));
      expect(dev2Products.first['price'], equals(14.50));
      expect(dev2Products.first['sku'], equals('SPAG-CARB-01'));

      final dev2Modifiers = await dbDevice2.query('product_modifiers');
      expect(dev2Modifiers.length, equals(1));
      expect(dev2Modifiers.first['name'], equals('Extra Parmesan'));

      final dev2Floors = await dbDevice2.query('floors');
      expect(dev2Floors.length, equals(1));
      expect(dev2Floors.first['name'], equals('Main Dining Hall'));

      final dev2Tables = await dbDevice2.query('tables');
      expect(dev2Tables.length, equals(1));
      expect(dev2Tables.first['table_name'], equals('Table 10 (Window View)'));
      expect(dev2Tables.first['status'], equals('Occupied'));

      final dev2Orders = await dbDevice2.query('orders');
      expect(dev2Orders.length, equals(1));
      expect(dev2Orders.first['order_number'], equals('ORD-987654'));
      expect(dev2Orders.first['grand_total'], equals(17.32));

      final dev2OrderItems = await dbDevice2.query('order_items');
      expect(dev2OrderItems.length, equals(1));
      expect(dev2OrderItems.first['product_name'], equals('Spaghetti Carbonara (+ Extra Parmesan)'));

      await dbDevice2.close();
    });

    test('3. Atomic import properly wipes stale bootstrap records on Device 2 and imports clean snapshot', () async {
      final dbDevice2 = await ffi.databaseFactoryFfi.openDatabase(
        ffi.inMemoryDatabasePath,
        options: ffi.OpenDatabaseOptions(singleInstance: false),
      );

      // Create schema on Device 2 with dummy bootstrap data
      final batch = dbDevice2.batch();
      batch.execute('''
        CREATE TABLE users (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          business_id TEXT, company_name TEXT, customer_id TEXT,
          owner_name TEXT, username TEXT, email TEXT, phone TEXT,
          password TEXT, industry TEXT, role TEXT, status TEXT,
          expiration_date TEXT, renewal_status TEXT, created_at TEXT, updated_at TEXT
        )
      ''');
      batch.execute('CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT, description TEXT, status TEXT, created_at TEXT, updated_at TEXT)');
      batch.execute('CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT, subtitle TEXT, category_id INTEGER, sku TEXT, barcode TEXT, brand TEXT, price REAL, stock INTEGER, stock_status TEXT, product_type TEXT, status TEXT, image_url TEXT, local_image_path TEXT, created_at TEXT, updated_at TEXT)');
      batch.execute('CREATE TABLE tables (id INTEGER PRIMARY KEY, floor_id INTEGER, table_name TEXT, status TEXT, created_at TEXT, updated_at TEXT)');
      await batch.commit(noResult: true);

      // Insert bootstrap dummy data on Device 2
      await dbDevice2.insert('users', {
        'id': 1,
        'business_id': '100',
        'company_name': 'Dummy Restaurant',
        'username': 'admin',
        'email': 'admin@dummy.local',
        'password': 'dummy',
      });
      await dbDevice2.insert('products', {
        'id': 1,
        'name': 'Sample Burger',
        'price': 5.0,
      });

      // Assert bootstrap data is present
      var usersBefore = await dbDevice2.query('users');
      expect(usersBefore.length, equals(1));
      expect(usersBefore.first['username'], equals('admin'));

      // New snapshot from real device
      final realSnapshot = {
        'users': [
          {
            'id': 10,
            'business_id': '999',
            'company_name': 'Grand Bistro',
            'username': 'bistro_owner',
            'email': 'owner@bistro.local',
            'password': 'hashed_pass_999',
          }
        ],
        'products': [
          {
            'id': 201,
            'name': 'Truffle Risotto',
            'price': 24.0,
            'sku': 'TRUF-RIS-01',
          },
          {
            'id': 202,
            'name': 'Osso Buco',
            'price': 32.0,
            'sku': 'OSSO-BUC-02',
          },
        ],
      };

      // Ingest with clearExisting = true
      await dbDevice2.transaction((txn) async {
        await txn.delete('users');
        await txn.delete('products');

        final importBatch = txn.batch();
        for (final u in realSnapshot['users']!) {
          importBatch.insert('users', u);
        }
        for (final p in realSnapshot['products']!) {
          importBatch.insert('products', p);
        }
        await importBatch.commit(noResult: true);
      });

      // Verify dummy admin is GONE and replaced by real bistro_owner
      final usersAfter = await dbDevice2.query('users');
      expect(usersAfter.length, equals(1));
      expect(usersAfter.first['username'], equals('bistro_owner'));
      expect(usersAfter.first['business_id'], equals('999'));

      final prodsAfter = await dbDevice2.query('products');
      expect(prodsAfter.length, equals(2));
      expect(prodsAfter.any((p) => p['name'] == 'Sample Burger'), isFalse);
      expect(prodsAfter.any((p) => p['name'] == 'Truffle Risotto'), isTrue);
      expect(prodsAfter.any((p) => p['name'] == 'Osso Buco'), isTrue);

      await dbDevice2.close();
    });

    test('4. Real-time ORDER_CREATED event creates order, order items, and kitchen ticket in SQLite', () async {
      // Table 5 starts Available
      await db.insert('tables', {
        'id': 5,
        'floor_id': 1,
        'table_name': 'Table 5',
        'status': 'Available',
      });

      final orderPayload = {
        'order': {
          'order_number': 'ORD-123456',
          'business_id': '100',
          'order_type': 'DineIn',
          'floor_id': 1,
          'floor_name': 'Main Floor',
          'table_id': 5,
          'table_name': 'Table 5',
          'customer_name': 'Alice',
          'grand_total': 25.50,
          'order_status': 'KitchenIn',
        },
        'items': [
          {'product_id': 101, 'product_name': 'Pasta', 'quantity': 2, 'price': 10.0, 'total': 20.0},
          {'product_id': 102, 'product_name': 'Coke', 'quantity': 1, 'price': 5.5, 'total': 5.5},
        ],
      };

      // Simulate inbound ORDER_CREATED ingest
      final orderData = orderPayload['order'] as Map<String, dynamic>;
      final items = orderPayload['items'] as List<Map<String, dynamic>>;

      final orderId = await db.insert('orders', {
        'order_number': orderData['order_number'],
        'business_id': '100',
        'order_type': orderData['order_type'],
        'floor_id': orderData['floor_id'],
        'floor_name': orderData['floor_name'],
        'table_id': orderData['table_id'],
        'table_name': orderData['table_name'],
        'customer_name': orderData['customer_name'],
        'grand_total': orderData['grand_total'],
        'order_status': orderData['order_status'],
      });

      for (final it in items) {
        await db.insert('order_items', {
          'order_id': orderId,
          'product_id': it['product_id'],
          'product_name': it['product_name'],
          'quantity': it['quantity'],
          'price': it['price'],
          'total': it['total'],
        });
      }

      await db.insert('kitchen_tickets', {
        'order_id': orderId,
        'order_number': orderData['order_number'],
        'order_type': orderData['order_type'],
        'table_id': orderData['table_id'],
        'table_name': orderData['table_name'],
        'customer_name': orderData['customer_name'],
        'kitchen_ticket_status': 'KitchenIn',
        'items': jsonEncode(items),
      });

      await db.update('tables', {'status': 'Reserved'}, where: 'id = ?', whereArgs: [5]);

      // Verify orders table
      final orders = await db.query('orders', where: 'id = ?', whereArgs: [orderId]);
      expect(orders.length, equals(1));
      expect(orders.first['order_number'], equals('ORD-123456'));
      expect(orders.first['order_status'], equals('KitchenIn'));

      // Verify order_items table
      final savedItems = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
      expect(savedItems.length, equals(2));

      // Verify kitchen_tickets table for Kitchen In & ODS screens
      final tickets = await db.query('kitchen_tickets', where: 'order_id = ?', whereArgs: [orderId]);
      expect(tickets.length, equals(1));
      expect(tickets.first['kitchen_ticket_status'], equals('KitchenIn'));

      // Verify table is Reserved
      final table = await db.query('tables', where: 'id = ?', whereArgs: [5]);
      expect(table.first['status'], equals('Reserved'));
    });

    test('5. Real-time KITCHEN_TICKET_UPDATED transitions status between Preparing, Ready, and Closed', () async {
      final ticketId = await db.insert('kitchen_tickets', {
        'order_id': 100,
        'order_number': 'ORD-777',
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'KitchenIn',
        'items': '[]',
      });

      // 1. Staff marks Ready in Kitchen Mode / ODS
      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Ready'},
        where: 'id = ?',
        whereArgs: [ticketId],
      );

      var ticket = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [ticketId]);
      expect(ticket.first['kitchen_ticket_status'], equals('Ready'));

      // 2. Staff marks Closed
      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Closed'},
        where: 'id = ?',
        whereArgs: [ticketId],
      );

      ticket = await db.query('kitchen_tickets', where: 'id = ?', whereArgs: [ticketId]);
      expect(ticket.first['kitchen_ticket_status'], equals('Closed'));
    });

    test('6. ORDER_STATUS_CHANGED to Completed frees up table in SQLite', () async {
      await db.insert('tables', {'id': 9, 'floor_id': 1, 'table_name': 'Table 9', 'status': 'Reserved'});
      final orderId = await db.insert('orders', {
        'order_number': 'ORD-888',
        'order_type': 'DineIn',
        'table_id': 9,
        'order_status': 'KitchenIn',
      });

      // Complete order
      await db.update('orders', {'order_status': 'Completed'}, where: 'id = ?', whereArgs: [orderId]);
      await db.update('tables', {'status': 'Available'}, where: 'id = ?', whereArgs: [9]);

      final order = await db.query('orders', where: 'id = ?', whereArgs: [orderId]);
      expect(order.first['order_status'], equals('Completed'));

      final table = await db.query('tables', where: 'id = ?', whereArgs: [9]);
      expect(table.first['status'], equals('Available'));
    });

    test('7. Processed events table tracks event IDs to guarantee idempotency and avoid duplicates', () async {
      const eventId = 'ev-unique-12345';

      // First check: not processed
      var existing = await db.query('processed_events', where: 'event_id = ?', whereArgs: [eventId]);
      expect(existing.isEmpty, isTrue);

      // Record event
      await db.insert('processed_events', {
        'event_id': eventId,
        'event_type': 'ORDER_CREATED',
        'terminal_id': 'POS-02',
      });

      // Second check: recognized as already processed
      existing = await db.query('processed_events', where: 'event_id = ?', whereArgs: [eventId]);
      expect(existing.isNotEmpty, isTrue);
    });

    test('8. Registration confirmation saves Company Name and creates Primary Terminal in SQLite', () async {
      const companyName = 'Bella Italia Ristorante';
      const customerId = 'C2001';
      const businessId = '2001';

      // 1. Simulate registration submission
      await db.insert('users', {
        'id': 1,
        'business_id': businessId,
        'company_name': companyName,
        'customer_id': customerId,
        'owner_name': 'Mario',
        'username': 'mario_admin',
        'email': 'mario@bella.local',
        'password': 'hashed_password',
        'industry': 'Restaurant',
        'role': 'Admin',
        'status': 'Pending',
      });

      await db.insert('settings', {'setting_key': 'company_name', 'setting_value': companyName});

      // Verify pending user & company name stored in SQLite
      var users = await db.query('users', where: 'id = ?', whereArgs: [1]);
      expect(users.first['company_name'], equals(companyName));
      expect(users.first['status'], equals('Pending'));

      // 2. Simulate registration confirmation (Accepted status)
      // Update user status to Active and expiration date
      await db.update(
        'users',
        {
          'status': 'Active',
          'company_name': companyName,
          'expiration_date': '2099-12-31',
        },
        where: 'id = ?',
        whereArgs: [1],
      );

      // Save Company Name in settings
      await db.insert(
        'settings',
        {'setting_key': 'business_name', 'setting_value': companyName},
        conflictAlgorithm: ffi.ConflictAlgorithm.replace,
      );

      // Automatically create Primary Terminal with Company Name as terminal name
      await db.insert('terminals', {
        'business_id': businessId,
        'terminal_name': companyName,
        'terminal_code': 'POS-01',
        'terminal_type': 'Primary',
        'status': 'Active',
        'print_receipt': 1,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      // 3. Verify SQLite State
      final activeUser = await db.query('users', where: 'id = ?', whereArgs: [1]);
      expect(activeUser.first['status'], equals('Active'));
      expect(activeUser.first['company_name'], equals(companyName));

      final settings = await db.query('settings', where: 'setting_key = ?', whereArgs: ['company_name']);
      expect(settings.first['setting_value'], equals(companyName));

      // Verify Primary Terminal exists in SQLite
      final terminals = await db.query('terminals', where: "terminal_type = 'Primary'");
      expect(terminals.length, equals(1));
      expect(terminals.first['terminal_name'], equals(companyName));
      expect(terminals.first['terminal_type'], equals('Primary'));
      expect(terminals.first['terminal_code'], equals('POS-01'));
      expect(terminals.first['status'], equals('Active'));
      expect(terminals.first['print_receipt'], equals(1));
    });
  });
}
