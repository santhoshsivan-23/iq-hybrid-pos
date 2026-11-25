import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../models/business_module_config.dart';

/// SQLite storage for business details and effective POS module configurations.
///
/// Persists the business details locally so that when a POS user logs in or operates offline,
/// the saved module configuration is instantly retrieved from SQLite.
class BusinessDetailsSqlite {
  BusinessDetailsSqlite._();
  static final BusinessDetailsSqlite instance = BusinessDetailsSqlite._();

  Database? _db;
  bool _opened = false;

  static const String _fileName = 'pos_business_details.db';
  static const int _schemaVersion = 2;

  /// Temporary directory override for unit and integration testing.
  @visibleForTesting
  static String? directoryOverride;

  /// Force in-memory mode without opening native SQLite during tests.
  @visibleForTesting
  static bool inMemoryOnly = false;

  /// In-memory cache used as a fallback if the database cannot be opened or on Web.
  final Map<String, BusinessModuleConfig> _memoryFallback = {};

  bool get isPersistent => _db != null;

  /// Opens the SQLite database connection.
  Future<void> open() async {
    if (_opened && _db != null) return;
    _opened = true;

    if (kIsWeb || inMemoryOnly) return;

    try {
      final factory = _databaseFactory();
      if (factory == null) return;

      final directory =
          directoryOverride ?? (await getApplicationSupportDirectory()).path;
      final path = p.join(directory, _fileName);

      _db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: _schemaVersion,
          onCreate: (db, version) => _createSchema(db),
          onOpen: (db) => _ensureColumns(db),
          onUpgrade: (db, oldVersion, newVersion) => _ensureColumns(db),
        ),
      );
    } catch (e) {
      _db = null;
      debugPrint('BusinessDetailsSqlite open failed, running with in-memory fallback: $e');
    }
  }

  static ffi.DatabaseFactory? _databaseFactory() {
    if (kIsWeb) return null;
    if (Platform.isAndroid || Platform.isIOS) return databaseFactory;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      ffi.sqfliteFfiInit();
      return ffi.databaseFactoryFfi;
    }
    return null;
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS business_details (
        business_id TEXT PRIMARY KEY,
        company_name TEXT,
        industry TEXT,
        owner_name TEXT,
        email TEXT,
        phone TEXT,
        status TEXT,
        address TEXT,
        addr_line1 TEXT,
        addr_line2 TEXT,
        logo_path TEXT,
        logo_url TEXT,
        module_dine_in INTEGER NOT NULL DEFAULT 0,
        module_quick_sale INTEGER NOT NULL DEFAULT 1,
        module_analytics_dashboard INTEGER NOT NULL DEFAULT 0,
        module_printers INTEGER NOT NULL DEFAULT 0,
        module_barcode INTEGER NOT NULL DEFAULT 0,
        module_email_configuration INTEGER NOT NULL DEFAULT 0,
        module_stock_management INTEGER NOT NULL DEFAULT 0,
        module_smart_ordering INTEGER NOT NULL DEFAULT 0,
        expiration_date TEXT,
        license_days_remaining INTEGER,
        is_license_expired INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _ensureColumns(Database db) async {
    try {
      final info = await db.rawQuery('PRAGMA table_info(business_details)');
      final columns = info.map((r) => r['name']?.toString()).toSet();
      final needed = [
        'address',
        'addr_line1',
        'addr_line2',
        'logo_path',
        'logo_url',
      ];
      for (final col in needed) {
        if (!columns.contains(col)) {
          await db.execute('ALTER TABLE business_details ADD COLUMN $col TEXT');
        }
      }
      if (!columns.contains('module_smart_ordering')) {
        await db.execute('ALTER TABLE business_details ADD COLUMN module_smart_ordering INTEGER NOT NULL DEFAULT 0');
      }
      if (!columns.contains('expiration_date')) {
        await db.execute('ALTER TABLE business_details ADD COLUMN expiration_date TEXT');
      }
      if (!columns.contains('license_days_remaining')) {
        await db.execute('ALTER TABLE business_details ADD COLUMN license_days_remaining INTEGER');
      }
      if (!columns.contains('is_license_expired')) {
        await db.execute('ALTER TABLE business_details ADD COLUMN is_license_expired INTEGER NOT NULL DEFAULT 0');
      }
    } catch (e) {
      debugPrint('BusinessDetailsSqlite migration warning: $e');
    }
  }

  /// Retrieves the most recently updated business details from SQLite.
  Future<BusinessModuleConfig?> getLatestBusinessDetails() async {
    await open();
    if (_db != null) {
      try {
        final rows = await _db!.query(
          'business_details',
          orderBy: 'updated_at DESC',
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final config = BusinessModuleConfig.fromMap(rows.first);
          _memoryFallback[config.businessId] = config;
          return config;
        }
      } catch (e) {
        debugPrint('Error querying latest business_details from SQLite: $e');
      }
    }
    if (_memoryFallback.isNotEmpty) {
      return _memoryFallback.values.last;
    }
    return null;
  }

  /// Retrieves saved business details and module configuration from SQLite.
  Future<BusinessModuleConfig?> getBusinessDetails(String businessId) async {
    await open();
    if (_db != null) {
      try {
        final rows = await _db!.query(
          'business_details',
          where: 'business_id = ?',
          whereArgs: [businessId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final config = BusinessModuleConfig.fromMap(rows.first);
          _memoryFallback[businessId] = config;
          return config;
        }
      } catch (e) {
        debugPrint('Error querying business_details from SQLite: $e');
      }
    }
    return _memoryFallback[businessId];
  }

  /// Inserts or replaces business details and module configuration in SQLite.
  Future<void> upsertBusinessDetails(BusinessModuleConfig config) async {
    if (config.businessId.trim().isEmpty) return;
    await open();
    _memoryFallback[config.businessId] = config;

    if (_db != null) {
      try {
        await _db!.insert(
          'business_details',
          config.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (e) {
        debugPrint('Error inserting business_details into SQLite: $e');
      }
    }
  }

  /// Clears stored business details for a given business ID.
  Future<void> clearBusinessDetails(String businessId) async {
    await open();
    _memoryFallback.remove(businessId);
    if (_db != null) {
      try {
        await _db!.delete(
          'business_details',
          where: 'business_id = ?',
          whereArgs: [businessId],
        );
      } catch (e) {
        debugPrint('Error deleting business_details from SQLite: $e');
      }
    }
  }

  /// Clears all rows in the database (for testing or full reset).
  Future<void> clearAll() async {
    await open();
    _memoryFallback.clear();
    if (_db != null) {
      try {
        await _db!.delete('business_details');
      } catch (e) {
        debugPrint('Error clearing all business_details: $e');
      }
    }
  }

  /// Closes database handle (useful in tests before directory cleanup).
  @visibleForTesting
  Future<void> closeForTesting() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
      _opened = false;
    }
    _memoryFallback.clear();
  }
}
