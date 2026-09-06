import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE floors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO floors (id, name) VALUES (1, 'Main Floor')");

        await d.execute('''
          CREATE TABLE tables (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            floor_id INTEGER NOT NULL,
            table_name TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'Available',
            has_active_order INTEGER DEFAULT 0,
            active_order_id INTEGER,
            active_order_number TEXT,
            updated_at TEXT
          )
        ''');
        await d.execute("INSERT INTO tables (id, floor_id, table_name, status, has_active_order, active_order_id, active_order_number) VALUES (10, 1, 'Table 1', 'Reserved', 1, 500, 'ORD-500')");

        await d.execute('''
          CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_number TEXT NOT NULL,
            order_type TEXT NOT NULL,
            table_id INTEGER,
            subtotal REAL NOT NULL,
            grand_total REAL NOT NULL,
            order_status TEXT NOT NULL,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await d.execute("INSERT INTO orders (id, order_number, order_type, table_id, subtotal, grand_total, order_status) VALUES (500, 'ORD-500', 'DineIn', 10, 300.0, 315.0, 'Pending')");

        await d.execute('''
          CREATE TABLE order_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            product_name TEXT NOT NULL,
            quantity INTEGER NOT NULL,
            price REAL NOT NULL,
            total REAL NOT NULL
          )
        ''');
        await d.execute("INSERT INTO order_items (id, order_id, product_name, quantity, price, total) VALUES (1, 500, 'Pizza', 1, 300.0, 300.0)");

        await d.execute('''
          CREATE TABLE order_kitchen_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            item_key TEXT NOT NULL,
            sent_quantity INTEGER DEFAULT 0
          )
        ''');

        await d.execute('''
          CREATE TABLE kitchen_print_batches (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            status TEXT NOT NULL,
            payload TEXT NOT NULL
          )
        ''');
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  tearDown(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  test('deleteOrder deletes order record from SQLite and releases linked active table', () async {
    // Verify order exists before deletion
    final orderResBefore = await db.query('orders', where: 'id = 500');
    expect(orderResBefore, isNotEmpty);

    // Verify table is reserved with active order
    final tableResBefore = await db.query('tables', where: 'id = 10');
    expect(tableResBefore.first['status'], equals('Reserved'));
    expect(tableResBefore.first['has_active_order'], equals(1));

    // Delete order #500
    final result = await OrderService.instance.deleteOrder(500);
    expect(result['success'], isTrue);

    // Verify order record is deleted from SQLite
    final orderResAfter = await db.query('orders', where: 'id = 500');
    expect(orderResAfter, isEmpty);

    // Verify order items are deleted
    final itemsResAfter = await db.query('order_items', where: 'order_id = 500');
    expect(itemsResAfter, isEmpty);

    // Verify table is released and status set back to Available
    final tableResAfter = await db.query('tables', where: 'id = 10');
    expect(tableResAfter.first['status'], equals('Available'));
    expect(tableResAfter.first['has_active_order'], equals(0));
    expect(tableResAfter.first['active_order_id'], isNull);
  });
}
