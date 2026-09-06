import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/analytics_service.dart';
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
          CREATE TABLE categories (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO categories (id, name) VALUES (1, 'Beverages'), (2, 'Main Course')");

        await d.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            category_id INTEGER,
            name TEXT NOT NULL,
            price REAL NOT NULL
          )
        ''');
        await d.execute("INSERT INTO products (id, category_id, name, price) VALUES (1, 1, 'Cold Coffee', 120.0), (2, 2, 'Veg Supreme Pizza', 380.0)");

        await d.execute('''
          CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_number TEXT NOT NULL,
            order_type TEXT NOT NULL DEFAULT 'QuickSale',
            customer_name TEXT,
            payment_method TEXT DEFAULT 'Cash',
            subtotal REAL NOT NULL,
            tax_amount REAL NOT NULL DEFAULT 0,
            discount_amount REAL NOT NULL DEFAULT 0,
            grand_total REAL NOT NULL,
            order_status TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT
          )
        ''');

        await d.execute('''
          CREATE TABLE order_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            product_id INTEGER,
            product_name TEXT NOT NULL,
            quantity INTEGER NOT NULL,
            price REAL NOT NULL,
            total REAL NOT NULL
          )
        ''');

        // Seed 5 orders across 3 dates:
        // Yesterday: 2026-09-05 (2 orders)
        // Today:     2026-09-06 (2 orders with ISO 'T' timestamps)
        // Tomorrow:  2026-09-07 (1 order)

        // Yesterday 1
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (1, 'ORD-001', 'QuickSale', 120.0, 120.0, 'Completed', '2026-09-05 09:15:00')");
        await d.execute("INSERT INTO order_items (id, order_id, product_id, product_name, quantity, price, total) VALUES (1, 1, 1, 'Cold Coffee', 1, 120.0, 120.0)");

        // Yesterday 2
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (2, 'ORD-002', 'DineIn', 380.0, 380.0, 'Completed', '2026-09-05T23:59:58.123')");
        await d.execute("INSERT INTO order_items (id, order_id, product_id, product_name, quantity, price, total) VALUES (2, 2, 2, 'Veg Supreme Pizza', 1, 380.0, 380.0)");

        // Today 1 (ISO string format DateTime.now().toIso8601String())
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (3, 'ORD-003', 'QuickSale', 240.0, 240.0, 'Completed', '2026-09-06T08:30:15.456789')");
        await d.execute("INSERT INTO order_items (id, order_id, product_id, product_name, quantity, price, total) VALUES (3, 3, 1, 'Cold Coffee', 2, 120.0, 240.0)");

        // Today 2
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (4, 'ORD-004', 'DineIn', 380.0, 380.0, 'Pending', '2026-09-06T18:45:00.999999')");
        await d.execute("INSERT INTO order_items (id, order_id, product_id, product_name, quantity, price, total) VALUES (4, 4, 2, 'Veg Supreme Pizza', 1, 380.0, 380.0)");

        // Tomorrow 1
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (5, 'ORD-005', 'QuickSale', 120.0, 120.0, 'Completed', '2026-09-07T10:00:00.000')");
        await d.execute("INSERT INTO order_items (id, order_id, product_id, product_name, quantity, price, total) VALUES (5, 5, 1, 'Cold Coffee', 1, 120.0, 120.0)");
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  tearDown(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  group('Date Range Data Filtering Enhancement Tests', () {
    test('Single-Day Selection (Start == End) includes all data for that specific day', () async {
      // Query Today only (2026-09-06)
      final res = await OrderService.instance.getOrders(
        startDate: '2026-09-06',
        endDate: '2026-09-06',
      );

      expect(res['success'], isTrue);
      final orders = res['orders'] as List<dynamic>;
      expect(orders.length, equals(2));

      final numbers = orders.map((o) => o['order_number']).toList();
      expect(numbers, containsAll(['ORD-003', 'ORD-004']));
      expect(numbers, isNot(contains('ORD-001')));
      expect(numbers, isNot(contains('ORD-005')));
    });

    test('Multiple-Day Selection (Yesterday to Today) includes all data for both days', () async {
      // Query Yesterday (2026-09-05) to Today (2026-09-06)
      final res = await OrderService.instance.getOrders(
        startDate: '2026-09-05',
        endDate: '2026-09-06',
      );

      expect(res['success'], isTrue);
      final orders = res['orders'] as List<dynamic>;
      expect(orders.length, equals(4));

      final numbers = orders.map((o) => o['order_number']).toList();
      expect(numbers, containsAll(['ORD-001', 'ORD-002', 'ORD-003', 'ORD-004']));
      expect(numbers, isNot(contains('ORD-005')));
    });

    test('OrderService.getOrderStats filters by date range correctly', () async {
      // All time stats
      final allStats = await OrderService.instance.getOrderStats();
      expect(allStats['stats']['all'], equals(5));

      // Range: Yesterday to Today (2026-09-05 to 2026-09-06)
      final rangeStats = await OrderService.instance.getOrderStats(
        startDate: '2026-09-05',
        endDate: '2026-09-06',
      );
      expect(rangeStats['stats']['all'], equals(4));
      expect(rangeStats['stats']['completed'], equals(3)); // ORD-001, ORD-002, ORD-003
      expect(rangeStats['stats']['pending'], equals(1));   // ORD-004

      // Single Day: Today only (2026-09-06)
      final todayStats = await OrderService.instance.getOrderStats(
        startDate: '2026-09-06',
        endDate: '2026-09-06',
      );
      expect(todayStats['stats']['all'], equals(2));
      expect(todayStats['stats']['completed'], equals(1));
      expect(todayStats['stats']['pending'], equals(1));
    });

    test('AnalyticsService.getAnalytics returns inclusive data for selected range', () async {
      final res = await AnalyticsService.instance.getAnalytics(
        startDate: '2026-09-05',
        endDate: '2026-09-06',
      );

      expect(res['success'], isTrue);
      final stats = res['stats'] as Map<String, dynamic>;

      // 4 orders between 2026-09-05 and 2026-09-06
      expect(stats['total_orders'], equals(4));
      expect(stats['completed_orders'], equals(3));
      expect(stats['pending_orders'], equals(1));
      // Total revenue: 120 + 380 + 240 + 380 = 1120.0
      expect(stats['total_revenue'], equals(1120.0));
    });

    test('AnalyticsService.getProductAnalysis returns inclusive product sales for selected range', () async {
      final res = await AnalyticsService.instance.getProductAnalysis(
        fromDate: '2026-09-05',
        toDate: '2026-09-06',
      );

      expect(res['success'], isTrue);
      final products = res['products'] as List<dynamic>;

      // Products sold in 4 orders across 2026-09-05 & 2026-09-06:
      // Cold Coffee: 1 (Yesterday) + 2 (Today) = 3 units
      // Veg Supreme Pizza: 1 (Yesterday) + 1 (Today) = 2 units
      expect(products.length, equals(2));

      final coffee = products.firstWhere((p) => p['name'] == 'Cold Coffee');
      expect(coffee['units_sold'], equals(3));

      final pizza = products.firstWhere((p) => p['name'] == 'Veg Supreme Pizza');
      expect(pizza['units_sold'], equals(2));
    });

    test('AnalyticsService.getCategoryAnalysis returns inclusive category sales for selected range', () async {
      final res = await AnalyticsService.instance.getCategoryAnalysis(
        fromDate: '2026-09-05',
        toDate: '2026-09-06',
      );

      expect(res['success'], isTrue);
      final categories = res['categories'] as List<dynamic>;

      // Categories: Beverages and Main Course
      expect(categories.length, equals(2));

      final beverages = categories.firstWhere((c) => c['name'] == 'Beverages');
      expect(beverages['total_units'], equals(3));

      final mainCourse = categories.firstWhere((c) => c['name'] == 'Main Course');
      expect(mainCourse['total_units'], equals(2));
    });
  });
}
