import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../models/user_model.dart';

/// Authenticated user record persisted locally in SQLite for fast switching
/// and session validation on launch / logout.
///
/// Mirrors the reference MySQL `pos_db.users` schema without ever persisting a
/// plaintext password — validation relies on the server-issued [sessionToken].
class StoredUserRecord {
  final UserModel user;
  final String sessionToken;
  final String renewalStatus;
  final String? renewalDate;
  final String? updatedAt;
  final String? lastLoginAt;

  const StoredUserRecord({
    required this.user,
    required this.sessionToken,
    this.renewalStatus = 'None',
    this.renewalDate,
    this.updatedAt,
    this.lastLoginAt,
  });

  factory StoredUserRecord.fromRow(Map<String, dynamic> row) {
    return StoredUserRecord(
      user: UserModel.fromJson(row),
      sessionToken: row['session_token']?.toString() ?? '',
      renewalStatus: row['renewal_status']?.toString() ?? 'None',
      renewalDate: row['renewal_date']?.toString(),
      updatedAt: row['updated_at']?.toString(),
      lastLoginAt: row['last_login_at']?.toString(),
    );
  }
}

/// Local SQLite store for authenticated POS users (`pos_users.db` → `users`).
///
/// Each user is keyed by their unique backend `id` (`INTEGER PRIMARY KEY`),
/// preventing duplicate entries while keeping previously stored users intact
/// whenever additional accounts sign in on the same terminal.
class UserSqlite {
  UserSqlite._();
  static final UserSqlite instance = UserSqlite._();

  Database? _db;
  bool _opened = false;

  static const String _fileName = 'pos_users.db';
  static const String tableName = 'users';
  static const int _schemaVersion = 1;

  /// Temporary directory override for persistent unit/integration tests.
  @visibleForTesting
  static String? directoryOverride;

  /// Forces in-memory storage without opening native SQLite during widget tests.
  @visibleForTesting
  static bool inMemoryOnly = false;

  /// Fallback store when SQLite is unavailable (Web or in-memory test mode).
  final Map<int, StoredUserRecord> _memoryFallback = {};

  bool get isPersistent => _db != null;

  /// Opens `pos_users.db` and creates the `users` table if absent.
  Future<void> open() async {
    if (_opened && _db != null) return;
    _opened = true;

    final runningInTestWithoutOverride =
        !kIsWeb &&
        Platform.environment.containsKey('FLUTTER_TEST') &&
        directoryOverride == null;
    if (kIsWeb || inMemoryOnly || runningInTestWithoutOverride) return;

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
      debugPrint(
        'UserSqlite open failed, running with in-memory fallback: $e',
      );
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
      CREATE TABLE IF NOT EXISTS $tableName (
        id INTEGER PRIMARY KEY,
        business_id TEXT NOT NULL,
        company_name TEXT,
        username TEXT NOT NULL,
        email TEXT NOT NULL,
        phone TEXT,
        industry TEXT,
        role TEXT NOT NULL DEFAULT 'Staff',
        created_at TEXT,
        status TEXT NOT NULL DEFAULT 'Active',
        updated_at TEXT,
        customer_id TEXT,
        owner_name TEXT,
        expiration_date TEXT,
        renewal_status TEXT NOT NULL DEFAULT 'None',
        license_days_remaining INTEGER,
        address TEXT,
        addr_line1 TEXT,
        addr_line2 TEXT,
        logo_path TEXT,
        renewal_date TEXT,
        module_dine_in INTEGER NOT NULL DEFAULT 0,
        module_quick_sale INTEGER NOT NULL DEFAULT 1,
        module_analytics_dashboard INTEGER NOT NULL DEFAULT 0,
        module_printers INTEGER NOT NULL DEFAULT 0,
        module_barcode INTEGER NOT NULL DEFAULT 0,
        module_email_configuration INTEGER NOT NULL DEFAULT 0,
        module_stock_management INTEGER NOT NULL DEFAULT 0,
        module_smart_ordering INTEGER NOT NULL DEFAULT 0,
        session_token TEXT,
        last_login_at TEXT
      )
    ''');
  }

  static Future<void> _ensureColumns(Database db) async {
    try {
      await _createSchema(db);
      final info = await db.rawQuery('PRAGMA table_info($tableName)');
      final columns = info.map((r) => r['name']?.toString()).toSet();
      const extraTextCols = ['session_token', 'last_login_at', 'renewal_date'];
      for (final col in extraTextCols) {
        if (!columns.contains(col)) {
          await db.execute('ALTER TABLE $tableName ADD COLUMN $col TEXT');
        }
      }
    } catch (e) {
      debugPrint('UserSqlite migration warning: $e');
    }
  }

  /// Inserts or updates a successfully authenticated user keyed by unique [UserModel.id].
  /// Never removes or modifies other stored users.
  Future<void> upsertUser(
    UserModel user, {
    required String sessionToken,
    Map<String, dynamic>? rawUserJson,
  }) async {
    final cleanToken = sessionToken.trim();
    if (user.id <= 0 || cleanToken.isEmpty) return;

    await open();
    final nowIso = DateTime.now().toIso8601String();

    final row = <String, Object?>{
      'id': user.id,
      'business_id': user.businessId,
      'company_name': user.companyName,
      'username': user.username,
      'email': user.email,
      'phone': user.phone,
      'industry': user.industry,
      'role': user.role,
      'created_at': user.createdAt,
      'status': user.status,
      'updated_at': rawUserJson?['updated_at']?.toString() ?? nowIso,
      'customer_id': user.customerId,
      'owner_name': user.ownerName,
      'expiration_date': user.expirationDate,
      'renewal_status': rawUserJson?['renewal_status']?.toString() ?? 'None',
      'license_days_remaining': user.licenseDaysRemaining,
      'address': user.address,
      'addr_line1': user.addrLine1,
      'addr_line2': user.addrLine2,
      'logo_path': user.logoPath,
      'renewal_date': rawUserJson?['renewal_date']?.toString(),
      'module_dine_in': _boolToInt(rawUserJson?['module_dine_in'], fallback: 0),
      'module_quick_sale':
          _boolToInt(rawUserJson?['module_quick_sale'], fallback: 1),
      'module_analytics_dashboard':
          _boolToInt(rawUserJson?['module_analytics_dashboard'], fallback: 0),
      'module_printers':
          _boolToInt(rawUserJson?['module_printers'], fallback: 0),
      'module_barcode': _boolToInt(rawUserJson?['module_barcode'], fallback: 0),
      'module_email_configuration':
          _boolToInt(rawUserJson?['module_email_configuration'], fallback: 0),
      'module_stock_management':
          _boolToInt(rawUserJson?['module_stock_management'], fallback: 0),
      'module_smart_ordering':
          _boolToInt(rawUserJson?['module_smart_ordering'], fallback: 0),
      'session_token': cleanToken,
      'last_login_at': nowIso,
    };

    final record = StoredUserRecord(
      user: user,
      sessionToken: cleanToken,
      renewalStatus: row['renewal_status'] as String,
      renewalDate: row['renewal_date'] as String?,
      updatedAt: row['updated_at'] as String?,
      lastLoginAt: nowIso,
    );
    _memoryFallback[user.id] = record;

    if (_db != null) {
      await _db!.insert(
        tableName,
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  static int _boolToInt(dynamic raw, {required int fallback}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw ? 1 : 0;
    if (raw is num) return raw.toInt() == 1 ? 1 : 0;
    final text = raw.toString().trim().toLowerCase();
    if (text == 'true' || text == '1') return 1;
    if (text == 'false' || text == '0') return 0;
    return fallback;
  }

  /// Returns all locally stored users ordered by most recent sign-in first.
  Future<List<StoredUserRecord>> getAllUsers() async {
    await open();
    if (_db != null) {
      try {
        final rows = await _db!.query(
          tableName,
          orderBy: "COALESCE(last_login_at, '') DESC, username ASC",
        );
        final list = rows.map(StoredUserRecord.fromRow).toList();
        _memoryFallback
          ..clear()
          ..addEntries(list.map((r) => MapEntry(r.user.id, r)));
        return list;
      } catch (e) {
        debugPrint('Error reading stored users from SQLite: $e');
      }
    }

    final list = _memoryFallback.values.toList();
    list.sort((a, b) {
      final timeCmp = (b.lastLoginAt ?? '').compareTo(a.lastLoginAt ?? '');
      if (timeCmp != 0) return timeCmp;
      return a.user.username.compareTo(b.user.username);
    });
    return list;
  }

  Future<StoredUserRecord?> getUserById(int userId) async {
    await open();
    if (_db != null) {
      try {
        final rows = await _db!.query(
          tableName,
          where: 'id = ?',
          whereArgs: [userId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final record = StoredUserRecord.fromRow(rows.first);
          _memoryFallback[userId] = record;
          return record;
        }
        return null;
      } catch (e) {
        debugPrint('Error fetching stored user $userId from SQLite: $e');
      }
    }
    return _memoryFallback[userId];
  }

  Future<bool> hasUsers() async {
    await open();
    if (_db != null) {
      try {
        final rows =
            await _db!.rawQuery('SELECT COUNT(*) AS cnt FROM $tableName');
        final count = (rows.first['cnt'] as num?)?.toInt() ?? 0;
        return count > 0;
      } catch (e) {
        debugPrint('Error counting stored users in SQLite: $e');
      }
    }
    return _memoryFallback.isNotEmpty;
  }

  /// Removes only [userId] from the local SQLite `users` table.
  Future<void> deleteUserById(int userId) async {
    await open();
    _memoryFallback.remove(userId);
    if (_db != null) {
      try {
        await _db!.delete(
          tableName,
          where: 'id = ?',
          whereArgs: [userId],
        );
      } catch (e) {
        debugPrint('Error deleting stored user $userId from SQLite: $e');
      }
    }
  }

  @visibleForTesting
  Future<void> resetForTests() async {
    _memoryFallback.clear();
    if (_db != null) {
      try {
        await _db!.close();
      } catch (_) {}
      _db = null;
    }
    _opened = false;
  }
}
