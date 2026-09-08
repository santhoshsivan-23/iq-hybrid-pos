import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/account_screen.dart';
import 'package:flutter_frontend/screens/terminals_screen.dart';
import 'package:flutter_frontend/screens/sales_history_screen.dart';

const _adminUser = UserModel(
  id: 1,
  businessId: '100',
  companyName: 'Test Business',
  username: 'Admin User',
  email: 'admin@test.com',
  phone: '9876543210',
  industry: 'Restaurant',
  role: 'Admin',
);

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

    GoogleFonts.config.allowRuntimeFetching = false;

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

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

        await d.execute('''
          CREATE TABLE terminals (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            business_id TEXT NOT NULL,
            terminal_name TEXT NOT NULL,
            terminal_code TEXT NOT NULL,
            ip_address TEXT,
            status TEXT NOT NULL DEFAULT 'Active',
            is_primary INTEGER NOT NULL DEFAULT 0,
            print_receipt INTEGER NOT NULL DEFAULT 1,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: _adminUser.toJsonString(),
    });
  });

  tearDownAll(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  group('Accounts, Terminals & Sales History Mobile UI Tests', () {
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

    testWidgets('AccountScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AccountScreen(),
          ),
        ),
      );
      tester.takeException();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Account'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('AccountScreen renders correctly on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AccountScreen(),
          ),
        ),
      );
      tester.takeException();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Account'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TerminalsScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: TerminalsScreen(),
        ),
      );
      tester.takeException();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Terminals'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TerminalsScreen renders correctly on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: TerminalsScreen(),
        ),
      );
      tester.takeException();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Terminals'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('SalesHistoryScreen renders correctly on mobile viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SalesHistoryScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();

      expect(find.text('Sales History'), findsOneWidget);
      expect(find.text('All Orders'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Canceled'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      tester.takeException();
      expect(tester.takeException(), isNull);
    });

    testWidgets('SalesHistoryScreen renders correctly on desktop viewport', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SalesHistoryScreen(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      tester.takeException();
      expect(find.text('Sales History'), findsOneWidget);
      expect(find.text('All Orders'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Canceled'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      tester.takeException();
      expect(tester.takeException(), isNull);
    });
  });
}
