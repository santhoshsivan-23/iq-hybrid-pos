import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/database_excel_service.dart';
import 'package:flutter_frontend/services/export_storage.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('db_excel_test_');
    ExportStorage.rootOverride = tempDir.path;

    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (d, v) async {
        // 1. Users table (Excluded)
        await d.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            username TEXT NOT NULL,
            email TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO users (id, username, email) VALUES (1, 'admin', 'admin@local')");

        // 2. Products table (Excluded)
        await d.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            price REAL NOT NULL
          )
        ''');
        await d.execute("INSERT INTO products (id, name, price) VALUES (10, 'Burger', 150.0)");

        // 3. Orders table (Included)
        await d.execute('''
          CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_number TEXT NOT NULL,
            subtotal REAL NOT NULL,
            grand_total REAL NOT NULL,
            order_status TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO orders (id, order_number, subtotal, grand_total, order_status) VALUES (100, 'ORD-100', 500.0, 525.0, 'Completed')");
        await d.execute("INSERT INTO orders (id, order_number, subtotal, grand_total, order_status) VALUES (101, 'ORD-101', 200.0, 210.0, 'Pending')");

        // 4. Floors table (Included)
        await d.execute('''
          CREATE TABLE floors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO floors (id, name) VALUES (1, 'Main Floor')");

        // 5. Payment Methods table (Included)
        await d.execute('''
          CREATE TABLE payment_methods (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            code TEXT NOT NULL
          )
        ''');
        await d.execute("INSERT INTO payment_methods (id, name, code) VALUES (1, 'Cash', 'cash')");
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  tearDown(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('exportDatabaseToExcel exports all eligible tables into ONE worksheet sequentially', () async {
    final exportResult = await DatabaseExcelService.instance.exportDatabaseToExcel();
    expect(exportResult.path, isNotEmpty);

    final file = File(exportResult.path);
    expect(await file.exists(), isTrue);

    final bytes = await file.readAsBytes();
    final excel = Excel.decodeBytes(bytes);

    // Single worksheet named 'Database Backup'
    expect(excel.tables.containsKey(DatabaseExcelService.sheetName), isTrue);

    final sheet = excel.tables[DatabaseExcelService.sheetName]!;
    expect(sheet.rows, isNotEmpty);

    // Extract all table headers from the sheet
    final tableMarkers = <String>[];
    for (final row in sheet.rows) {
      if (row.isNotEmpty && row.first != null && row.first!.value != null) {
        final val = row.first!.value.toString();
        if (val.startsWith('TABLE: ')) {
          tableMarkers.add(val.substring('TABLE: '.length).trim());
        }
      }
    }

    // Verify eligible tables are present
    expect(tableMarkers, contains('orders'));
    expect(tableMarkers, contains('floors'));
    expect(tableMarkers, contains('payment_methods'));

    // Verify excluded tables (users, products) are NOT exported
    expect(tableMarkers, isNot(contains('users')));
    expect(tableMarkers, isNot(contains('products')));
  });

  test('importDatabaseFromExcel handles ID-based duplicate checking & skips existing IDs', () async {
    final exportResult = await DatabaseExcelService.instance.exportDatabaseToExcel();
    final bytes = await File(exportResult.path).readAsBytes();

    // First import on top of existing data -> All existing IDs should be skipped (0 added)
    final summary1 = await DatabaseExcelService.instance.importDatabaseFromExcel(bytes);
    expect(summary1.totalAdded, equals(0));
    expect(summary1.totalSkipped, greaterThan(0));

    // Delete one order (#101) from SQLite
    await db.delete('orders', where: 'id = ?', whereArgs: [101]);
    final countAfterDelete = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM orders WHERE id = 101")) ?? 0;
    expect(countAfterDelete, equals(0));

    // Re-import the exact same Excel file (Interrupted / Resumed import simulation)
    final summary2 = await DatabaseExcelService.instance.importDatabaseFromExcel(bytes);

    // Missing order #101 should be restored with ID 101, while existing IDs are skipped!
    expect(summary2.totalAdded, equals(1));

    final countAfterReimport = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM orders WHERE id = 101")) ?? 0;
    expect(countAfterReimport, equals(1));
  });

  test('repeated import does not create duplicate records', () async {
    final exportResult = await DatabaseExcelService.instance.exportDatabaseToExcel();
    final bytes = await File(exportResult.path).readAsBytes();

    final countBefore = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM orders")) ?? 0;

    // Run import 3 times sequentially
    await DatabaseExcelService.instance.importDatabaseFromExcel(bytes);
    await DatabaseExcelService.instance.importDatabaseFromExcel(bytes);
    await DatabaseExcelService.instance.importDatabaseFromExcel(bytes);

    final countAfter = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM orders")) ?? 0;
    expect(countAfter, equals(countBefore));
  });
}
