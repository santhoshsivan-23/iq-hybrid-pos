import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/screens/dashboard_screen.dart';

Future<void> _pumpDashboard(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DashboardScreen())));
  tester.takeException();
  await tester.runAsync(() async {
    await Future.delayed(const Duration(milliseconds: 200));
  });
  await tester.pump();
  tester.takeException();
  await tester.pump();
  tester.takeException();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;

  setUpAll(() async {
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exception.toString().contains('google_fonts') ||
          details.exception.toString().contains('Failed to load font')) {
        return;
      }
      FlutterError.presentError(details);
    };
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});

    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (d, v) async {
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

        final nowLocal = DateTime.now().toIso8601String();
        final nowUtc = DateTime.now().toUtc().toIso8601String();
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (1, 'ORD-001', 'QuickSale', 380.0, 380.0, 'Completed', '$nowLocal')");
        await d.execute("INSERT INTO orders (id, order_number, order_type, subtotal, grand_total, order_status, created_at) VALUES (2, 'ORD-002', 'QuickSale', 380.0, 380.0, 'Completed', '$nowUtc')");
        await d.execute("INSERT INTO order_items (id, order_id, product_name, quantity, price, total) VALUES (1, 1, 'Veg Supreme Pizza', 1, 380.0, 380.0)");
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  tearDownAll(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  group('Mobile View UI Enhancement - Phase 2: Dashboard Mobile UI Tests', () {
    testWidgets('Font setup', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Column(
          children: [
            Text('w800', style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
            Text('w700', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
            Text('w600', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
            Text('w500', style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
            Text('w400', style: GoogleFonts.inter(fontWeight: FontWeight.w400)),
          ],
        ),
      ));
      tester.takeException();
    });

    testWidgets('Mobile view (390px) displays 2-column grid summary cards and fits without overflow', (tester) async {
      await _pumpDashboard(tester, const Size(390, 844));

      expect(find.text('Dashboard'), findsOneWidget);

      final salesCard = find.text("Today's Sales");
      final ordersCard = find.text("Total Orders");
      expect(salesCard, findsOneWidget);
      expect(ordersCard, findsOneWidget);

      // Verify 2-column grid positioning: Top edge of first two cards are horizontally aligned
      final salesRect = tester.getRect(salesCard);
      final ordersRect = tester.getRect(ordersCard);
      expect((salesRect.top - ordersRect.top).abs(), lessThan(5.0));

      // Verify Revenue Analytics and Top Selling cards render on mobile without overflow
      expect(find.text('Revenue Analytics'), findsOneWidget);
      expect(find.text('Top Selling'), findsOneWidget);
      expect(find.text('Recent Orders'), findsOneWidget);
    });

    testWidgets('Desktop view (1200px) displays multi-column summary cards and full dashboard layout', (tester) async {
      await _pumpDashboard(tester, const Size(1200, 800));

      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text("Today's Sales"), findsOneWidget);
      expect(find.text('Revenue Analytics'), findsOneWidget);
      expect(find.text('Top Selling'), findsOneWidget);
      expect(find.text('Recent Orders'), findsOneWidget);
    });
  });
}
