import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/analytics_service.dart';
import 'package:sqflite/sqflite.dart';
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
          CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_number TEXT NOT NULL UNIQUE,
            business_id TEXT NOT NULL DEFAULT '100',
            order_type TEXT NOT NULL DEFAULT 'QuickSale',
            customer_name TEXT,
            subtotal REAL NOT NULL DEFAULT 0.0,
            discount_amount REAL DEFAULT 0.0,
            tax_amount REAL DEFAULT 0.0,
            grand_total REAL NOT NULL DEFAULT 0.0,
            payment_method TEXT NOT NULL DEFAULT 'Cash',
            order_status TEXT NOT NULL DEFAULT 'Completed',
            created_at TEXT NOT NULL DEFAULT (datetime('now')),
            updated_at TEXT NOT NULL DEFAULT (datetime('now'))
          )
        ''');

        await d.execute('''
          CREATE TABLE categories (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE
          )
        ''');

        await d.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            category_id INTEGER,
            price REAL NOT NULL DEFAULT 0.0,
            image_url TEXT,
            FOREIGN KEY (category_id) REFERENCES categories(id)
          )
        ''');

        await d.execute('''
          CREATE TABLE order_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            product_id INTEGER,
            product_name TEXT NOT NULL,
            quantity INTEGER NOT NULL DEFAULT 1,
            price REAL NOT NULL,
            total REAL NOT NULL,
            created_at TEXT NOT NULL DEFAULT (datetime('now')),
            FOREIGN KEY (order_id) REFERENCES orders(id)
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

  test('AnalyticsService seedSampleData and getAnalytics return valid stats & order counts', () async {
    final seeded = await AnalyticsService.instance.seedSampleData();
    expect(seeded, isTrue);

    final res = await AnalyticsService.instance.getAnalytics();
    expect(res['success'], isTrue);

    final stats = res['stats'] as Map<String, dynamic>;
    expect(stats['total_orders'], equals(7));
    expect(stats['completed_orders'], equals(7));
    expect(stats['net_sales'], greaterThan(0));

    final dailyData = res['daily_data'] as List<dynamic>;
    expect(dailyData, isNotEmpty);
    final day0 = dailyData.first as Map<String, dynamic>;
    expect(day0.containsKey('total_orders'), isTrue);
    expect(day0.containsKey('orders'), isTrue);
    expect(day0['total_orders'], greaterThan(0));
  });

  test('getProductAnalysis returns correct categories, percentages (> 0%), and daily trend series', () async {
    await AnalyticsService.instance.seedSampleData();

    final res = await AnalyticsService.instance.getProductAnalysis();
    expect(res['success'], isTrue);

    final top5 = res['top_5_high_value'] as List<dynamic>;
    expect(top5, isNotEmpty);

    final item0 = top5.first as Map<String, dynamic>;
    expect(item0['product_name'], isNotNull);
    expect(item0['category_name'], isNotNull);
    expect(item0['percentage'], greaterThan(0.0));
    expect(item0['percentage_contribution'], greaterThan(0.0));
    expect(item0['total_sales_value'], greaterThan(0.0));
    expect(item0['total_units_sold'], greaterThan(0));

    // Verify Top 5 High Value percentages sum to EXACTLY 100.0%
    final top5Sum = top5.fold<double>(0.0, (sum, i) => sum + ((i as Map)['percentage'] as double));
    expect(top5Sum, equals(100.0));

    final dailyTrend = res['daily_trend'] as List<dynamic>;
    expect(dailyTrend, isNotEmpty);
    expect(dailyTrend.first['total_sales'], isNotNull);
  });

  test('getCategoryAnalysis returns correct product counts, percentages (> 0%), and daily trend series', () async {
    await AnalyticsService.instance.seedSampleData();

    final res = await AnalyticsService.instance.getCategoryAnalysis();
    expect(res['success'], isTrue);

    final top5 = res['top_5_high_value'] as List<dynamic>;
    expect(top5, isNotEmpty);

    final cat0 = top5.first as Map<String, dynamic>;
    expect(cat0['category_name'], isNotNull);
    expect(cat0['percentage'], greaterThan(0.0));
    expect(cat0['percentage_contribution'], greaterThan(0.0));
    expect(cat0['total_sales_value'], greaterThan(0.0));
    expect(cat0['product_count'], greaterThan(0));

    // Verify Top 5 High Value category percentages sum to EXACTLY 100.0%
    final top5Sum = top5.fold<double>(0.0, (sum, i) => sum + ((i as Map)['percentage'] as double));
    expect(top5Sum, equals(100.0));

    final dailyTrend = res['daily_trend'] as List<dynamic>;
    expect(dailyTrend, isNotEmpty);
    expect(dailyTrend.first['total_sales'], isNotNull);
  });
}
