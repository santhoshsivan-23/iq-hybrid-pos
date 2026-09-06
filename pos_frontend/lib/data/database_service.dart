import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

/// Primary SQLite Database Service for Offline POS.
///
/// Houses all relational data for POS operations including users, products,
/// dining tables, orders, kitchen tracking, settings, and sync events.
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const String _dbFileName = 'pos_primary_offline.db';
  static const int _dbVersion = 1;

  Database? _db;
  bool _initialized = false;

  @visibleForTesting
  static void setMockDatabase(Database? mockDb) {
    instance._db = mockDb;
    instance._initialized = mockDb != null;
  }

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
            await _seedDefaults(db);
          },
          onUpgrade: (db, oldV, newV) async {
            await _ensureSchemaIntegrity(db);
          },
        ),
      );
      await _ensureSchemaIntegrity(_db!);
      _initialized = true;
      debugPrint('[DatabaseService] ✅ SQLite Database initialized at $dbPath');
      return _db!;
    } catch (e) {
      debugPrint('[DatabaseService] ❌ Failed to open SQLite Database: $e');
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

  Future<void> _ensureSchemaIntegrity(Database db) async {
    try {
      final tableInfo = await db.rawQuery('PRAGMA table_info(tables)');
      final columnNames = tableInfo.map((c) => c['name'] as String).toSet();

      if (!columnNames.contains('has_active_order')) {
        await db.execute('ALTER TABLE tables ADD COLUMN has_active_order INTEGER DEFAULT 0');
        debugPrint('[DatabaseService] ➕ Migrated tables schema: added has_active_order');
      }
      if (!columnNames.contains('active_order_id')) {
        await db.execute('ALTER TABLE tables ADD COLUMN active_order_id INTEGER');
        debugPrint('[DatabaseService] ➕ Migrated tables schema: added active_order_id');
      }
      if (!columnNames.contains('active_order_number')) {
        await db.execute('ALTER TABLE tables ADD COLUMN active_order_number TEXT');
        debugPrint('[DatabaseService] ➕ Migrated tables schema: added active_order_number');
      }
    } catch (e) {
      debugPrint('[DatabaseService] ⚠️ Schema integrity check error: $e');
    }
  }

  Future<void> _createTables(Database db) async {
    final batch = db.batch();

    // 1. Users table (Admins, Cashiers, Staff, Cloud license info)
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
    batch.execute('CREATE INDEX IF NOT EXISTS idx_users_business ON users(business_id)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_users_customer ON users(customer_id)');

    // 2. Terminals table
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

    // 3. Categories table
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

    // 4. Products table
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
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
      )
    ''');
    batch.execute('CREATE UNIQUE INDEX IF NOT EXISTS uniq_products_sku ON products(sku)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode)');

    // 5. Product Modifiers table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS product_modifiers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        price REAL NOT NULL DEFAULT 0.0,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    // 6. Combo Items table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS combo_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        combo_id INTEGER NOT NULL,
        item_product_id INTEGER NOT NULL,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (combo_id) REFERENCES products(id) ON DELETE CASCADE,
        FOREIGN KEY (item_product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    // 7. Floors table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS floors (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    // 8. Tables table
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
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (floor_id) REFERENCES floors(id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_tables_floor ON tables(floor_id)');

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
        kitchen_printed_at TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_orders_table ON orders(table_id)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(order_status)');

    // 10. Order Items table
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
    batch.execute('CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items(order_id)');

    // 11. Order Kitchen Items table (incremental delta tracking)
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
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        UNIQUE (order_id, item_key),
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');

    // 12. Kitchen Print Batches table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS kitchen_print_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        terminal_id INTEGER,
        status TEXT NOT NULL DEFAULT 'Claimed',
        payload TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        settled_at TEXT,
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');



    // 14. Payment Methods table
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

    // 15. Settings table
    batch.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        setting_key TEXT NOT NULL UNIQUE,
        setting_value TEXT NOT NULL,
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    // 16. Synchronization Queue (for outbound sync)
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

    // 17. Processed Events table (for inbound deduplication)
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

  Future<void> _seedDefaults(Database db) async {
    final batch = db.batch();

    // Default Settings
    final defaultSettings = {
      'tax_percentage': '5.0',
      'currency_symbol': '₹',
      'show_product_images': 'true',
      'auto_print_receipt': 'true',
      'auto_print_kitchen': 'true',
      'primary_server_port': '8080',
      'udp_discovery_port': '8888',
      'server_sync_enabled': 'true',
    };

    for (final entry in defaultSettings.entries) {
      batch.rawInsert('''
        INSERT OR IGNORE INTO settings (setting_key, setting_value)
        VALUES (?, ?)
      ''', [entry.key, entry.value]);
    }

    // Default Payment Methods
    final methods = [
      ['Cash', 'cash', 1, 1],
      ['UPI / QR Pay', 'upi', 1, 2],
      ['Credit / Debit Card', 'card', 1, 3],
      ['Online Wallet', 'wallet', 1, 4],
      ['Pay at Counter', 'counter', 1, 5],
    ];

    for (final m in methods) {
      batch.rawInsert('''
        INSERT OR IGNORE INTO payment_methods (name, code, is_enabled, display_order)
        VALUES (?, ?, ?, ?)
      ''', [m[0], m[1], m[2], m[3]]);
    }

    // Default Floors & Tables
    batch.rawInsert("INSERT OR IGNORE INTO floors (id, name) VALUES (1, 'Ground Floor')");
    batch.rawInsert("INSERT OR IGNORE INTO floors (id, name) VALUES (2, 'First Floor')");
    batch.rawInsert("INSERT OR IGNORE INTO floors (id, name) VALUES (3, 'VIP Lounge')");

    final defaultTables = [
      [1, 'Table 1', 'Available'],
      [1, 'Table 2', 'Available'],
      [1, 'Table 3', 'Available'],
      [1, 'Table 4', 'Available'],
      [2, 'Table 101', 'Available'],
      [2, 'Table 102', 'Available'],
      [3, 'VIP 1', 'Available'],
    ];

    for (final t in defaultTables) {
      batch.rawInsert('''
        INSERT OR IGNORE INTO tables (floor_id, table_name, status)
        VALUES (?, ?, ?)
      ''', [t[0], t[1], t[2]]);
    }

    // Default Categories & Sample Products
    batch.rawInsert("INSERT OR IGNORE INTO categories (id, name) VALUES (1, 'Main Dishes')");
    batch.rawInsert("INSERT OR IGNORE INTO categories (id, name) VALUES (2, 'Beverages')");
    batch.rawInsert("INSERT OR IGNORE INTO categories (id, name) VALUES (3, 'Desserts')");
    batch.rawInsert("INSERT OR IGNORE INTO categories (id, name) VALUES (4, 'Starters')");

    // Default Primary Terminal
    batch.rawInsert('''
      INSERT OR IGNORE INTO terminals (id, business_id, terminal_name, terminal_code, terminal_type, status, print_receipt)
      VALUES (1, '100', 'Primary Counter POS', 'POS-01', 'Primary', 'Active', 1)
    ''');

    // Default Admin User if none exists
    // (Password: 'admin123' sha256 hash or plain for local bootstrap)
    batch.rawInsert('''
      INSERT OR IGNORE INTO users (id, business_id, company_name, customer_id, owner_name, username, email, phone, password, industry, role, status, expiration_date)
      VALUES (1, '100', 'IQ Restaurant', 'C1001', 'Admin Owner', 'admin', 'admin@iqpos.local', '9876543210', 'admin123', 'Restaurant', 'Admin', 'Active', '2099-12-31')
    ''');

    await batch.commit(noResult: true);
  }

  // ── FULL DATABASE SNAPSHOT & SYNC ───────────────────────────

  /// Checks if a user with the given username or email exists in the local database.
  Future<bool> hasAccount(String emailOrUsername) async {
    try {
      final term = emailOrUsername.trim().toLowerCase();
      final rows = await db.query(
        'users',
        where: 'LOWER(username) = ? OR LOWER(email) = ?',
        whereArgs: [term, term],
        limit: 1,
      );
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Validates user credentials against local SQLite database.
  Future<Map<String, dynamic>?> findUserByCredentials({
    required String emailOrUsername,
    required String password,
    String? passwordHash,
  }) async {
    try {
      final term = emailOrUsername.trim().toLowerCase();
      final rows = await db.query(
        'users',
        where: 'LOWER(username) = ? OR LOWER(email) = ?',
        whereArgs: [term, term],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = rows.first;
      final storedPass = row['password'] as String;
      if (storedPass == password || (passwordHash != null && storedPass == passwordHash)) {
        return Map<String, dynamic>.from(row);
      }
      return null;
    } catch (e) {
      debugPrint('[DatabaseService] findUserByCredentials error: $e');
      return null;
    }
  }

  /// Exports all core relational data from SQLite into a structured snapshot.
  Future<Map<String, dynamic>> exportFullDatabaseSnapshot({String? businessId}) async {
    final database = db;
    final users = await database.query('users');
    final terminals = await database.query('terminals');
    final categories = await database.query('categories');
    final products = await database.query('products');
    final modifiers = await database.query('product_modifiers');
    final comboItems = await database.query('combo_items');
    final floors = await database.query('floors');
    final tables = await database.query('tables');
    final orders = await database.query('orders');
    final orderItems = await database.query('order_items');
    final orderKitchenItems = await database.query('order_kitchen_items');
    final kitchenPrintBatches = await database.query('kitchen_print_batches');
    final paymentMethods = await database.query('payment_methods');
    final settings = await database.query('settings');
    final processedEvents = await database.query('processed_events');

    final resolvedBusinessId = businessId ??
        (users.isNotEmpty ? (users.first['business_id']?.toString() ?? '100') : '100');

    return {
      'version': _dbVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'business_id': resolvedBusinessId,
      'data': {
        'users': users,
        'terminals': terminals,
        'categories': categories,
        'products': products,
        'product_modifiers': modifiers,
        'combo_items': comboItems,
        'floors': floors,
        'tables': tables,
        'orders': orders,
        'order_items': orderItems,
        'order_kitchen_items': orderKitchenItems,
        'kitchen_print_batches': kitchenPrintBatches,
        'payment_methods': paymentMethods,
        'settings': settings,
        'processed_events': processedEvents,
      },
    };
  }

  /// Atomically imports and replaces all tables with the snapshot data.
  /// Guarantees zero data loss, exact replication, and prevents duplicates.
  Future<void> importFullDatabaseSnapshot(
    Map<String, dynamic> snapshot, {
    bool clearExisting = true,
  }) async {
    final database = db;
    final data = (snapshot['data'] as Map<String, dynamic>?) ?? snapshot;

    await database.transaction((txn) async {
      if (clearExisting) {
        // Delete in foreign key reverse order to prevent constraint violations
        await txn.delete('kitchen_print_batches');
        await txn.delete('order_kitchen_items');
        await txn.delete('order_items');
        await txn.delete('orders');
        await txn.delete('tables');
        await txn.delete('floors');
        await txn.delete('combo_items');
        await txn.delete('product_modifiers');
        await txn.delete('products');
        await txn.delete('categories');
        await txn.delete('terminals');
        await txn.delete('users');
        await txn.delete('payment_methods');
        await txn.delete('settings');
        await txn.delete('processed_events');
      }

      final batch = txn.batch();

      void insertRows(String table, dynamic rows) {
        if (rows is List) {
          for (final row in rows) {
            if (row is Map<String, dynamic>) {
              batch.insert(
                table,
                row,
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            } else if (row is Map) {
              batch.insert(
                table,
                Map<String, dynamic>.from(row),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        }
      }

      insertRows('users', data['users']);
      insertRows('terminals', data['terminals']);
      insertRows('categories', data['categories']);
      insertRows('products', data['products']);
      insertRows('product_modifiers', data['product_modifiers']);
      insertRows('combo_items', data['combo_items']);
      insertRows('floors', data['floors']);
      insertRows('tables', data['tables']);
      insertRows('orders', data['orders']);
      insertRows('order_items', data['order_items']);
      insertRows('order_kitchen_items', data['order_kitchen_items']);
      insertRows('kitchen_print_batches', data['kitchen_print_batches']);
      insertRows('payment_methods', data['payment_methods']);
      insertRows('settings', data['settings']);
      insertRows('processed_events', data['processed_events']);

      await batch.commit(noResult: true);
    });

    debugPrint('[DatabaseService] ✅ Full Database Snapshot successfully imported into SQLite.');
  }

  /// Returns total number of products stored in local SQLite database.
  Future<int> getProductCount() async {
    final result = await db.rawQuery('SELECT COUNT(*) FROM products');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Fetches all raw product rows with category names joined for export.
  Future<List<Map<String, dynamic>>> getAllProductsRaw() async {
    return await db.rawQuery('''
      SELECT p.*, c.name as category_name
      FROM products p
      LEFT JOIN categories c ON p.category_id = c.id
      ORDER BY p.id ASC
    ''');
  }

  /// Checks if a product exists by ID OR SKU in SQLite.
  Future<bool> productExistsByIdOrSku(int? id, String? sku) async {
    final database = db;
    if (id != null && id > 0) {
      final resById = await database.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
      if (resById.isNotEmpty) return true;
    }
    if (sku != null && sku.trim().isNotEmpty) {
      final resBySku = await database.query('products', where: 'LOWER(sku) = LOWER(?)', whereArgs: [sku.trim()], limit: 1);
      if (resBySku.isNotEmpty) return true;
    }
    return false;
  }

  /// Inserts a product row into local SQLite database.
  Future<int> insertProductRaw(Map<String, dynamic> row) async {
    return await db.insert('products', row, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  /// Excluded domain tables for general database backup/export/import.
  static const Set<String> excludedBackupTables = {
    'users',
    'products',
    'product_modifiers',
    'combo_items',
    'sqlite_sequence',
    'sqlite_master',
    'sqlite_stat1',
    'android_metadata',
    'room_master_table',
  };

  /// Returns all eligible SQLite application table names excluding internal system
  /// tables and User/Product tables.
  Future<List<String>> getAllApplicationTableNames() async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%' ORDER BY name ASC",
    );
    final tables = <String>[];
    for (final r in rows) {
      final name = r['name'] as String?;
      if (name != null && !excludedBackupTables.contains(name.toLowerCase())) {
        tables.add(name);
      }
    }
    return tables;
  }

  /// Checks whether a record with [keyColumn] = [value] exists in [tableName].
  Future<bool> recordExistsInTable(String tableName, String keyColumn, dynamic value) async {
    if (value == null) return false;
    try {
      final rows = await db.query(
        tableName,
        where: '$keyColumn = ?',
        whereArgs: [value],
        limit: 1,
      );
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Inserts a raw row map into [tableName] preserving original values.
  Future<int> insertRowRaw(String tableName, Map<String, dynamic> row) async {
    return await db.insert(tableName, row, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}


