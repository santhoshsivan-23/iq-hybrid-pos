import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

/// Sub-Terminal SQLite Database Service for Handheld / Mobile POS.
///
/// Houses local cache for products, categories, floors, tables, active orders,
/// and the outbound offline synchronization queue.
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const String _dbFileName = 'pos_subterminal_offline.db';
  static const int _dbVersion = 1;

  Database? _db;
  bool _initialized = false;

  Database get db {
    if (_db == null) {
      throw StateError('DatabaseService must be initialized before access. Call init() first.');
    }
    return _db!;
  }

  bool get isReady => _db != null;

  Future<Database> init() async {
    if (_db != null && _initialized) return _db!;

    try {
      final factory = _getDatabaseFactory();
      final dir = await getApplicationSupportDirectory();
      final dbPath = p.join(dir.path, _dbFileName);

      _db = await factory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: _dbVersion,
          onCreate: (db, version) async {
            await _createTables(db);
          },
        ),
      );
      _initialized = true;
      debugPrint('[DatabaseService Sub] ✅ SQLite Database initialized at $dbPath');
      return _db!;
    } catch (e) {
      debugPrint('[DatabaseService Sub] ❌ Failed to open SQLite Database: $e');
      rethrow;
    }
  }

  DatabaseFactory _getDatabaseFactory() {
    if (Platform.isAndroid || Platform.isIOS) {
      return databaseFactory;
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      ffi.sqfliteFfiInit();
      return ffi.databaseFactoryFfi;
    }
    return databaseFactory;
  }

  Future<void> _createTables(Database db) async {
    final batch = db.batch();

    // 1. Users table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY,
        business_id TEXT NOT NULL DEFAULT '100',
        username TEXT NOT NULL,
        email TEXT,
        role TEXT NOT NULL DEFAULT 'Staff',
        status TEXT NOT NULL DEFAULT 'Active'
      )
    ''');

    // 2. Terminals table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS terminals (
        id INTEGER PRIMARY KEY,
        business_id TEXT NOT NULL DEFAULT '100',
        terminal_name TEXT NOT NULL,
        terminal_code TEXT NOT NULL,
        terminal_type TEXT NOT NULL DEFAULT 'Sub',
        status TEXT NOT NULL DEFAULT 'Active'
      )
    ''');

    // 3. Categories table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        status TEXT NOT NULL DEFAULT 'Active'
      )
    ''');

    // 4. Products table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS products (
        id INTEGER PRIMARY KEY,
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
        payload TEXT
      )
    ''');
    batch.execute('CREATE UNIQUE INDEX IF NOT EXISTS uniq_products_sku ON products(sku)');

    // 5. Product Modifiers table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS product_modifiers (
        id INTEGER PRIMARY KEY,
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        price REAL NOT NULL DEFAULT 0.0
      )
    ''');

    // 6. Combo Items table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS combo_items (
        id INTEGER PRIMARY KEY,
        combo_id INTEGER NOT NULL,
        item_product_id INTEGER NOT NULL
      )
    ''');

    // 7. Floors table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS floors (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL
      )
    ''');

    // 8. Tables table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS tables (
        id INTEGER PRIMARY KEY,
        floor_id INTEGER NOT NULL,
        table_name TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'Available'
      )
    ''');

    // 9. Orders table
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
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    // 10. Order Items table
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

    // 11. Settings table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        setting_key TEXT NOT NULL UNIQUE,
        setting_value TEXT NOT NULL
      )
    ''');

    // 12. Synchronization Queue (for outbound sync to Primary POS)
    batch.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id TEXT NOT NULL UNIQUE,
        event_type TEXT NOT NULL,
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'Pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    // 13. Processed Events table (for inbound deduplication)
    batch.execute('''
      CREATE TABLE IF NOT EXISTS processed_events (
        event_id TEXT PRIMARY KEY,
        event_type TEXT NOT NULL,
        terminal_id TEXT,
        processed_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    await batch.commit(noResult: true);
  }
}
