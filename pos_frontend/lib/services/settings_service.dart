import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'floor_table_service.dart';

class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  Future<String> _resolveBusinessId() async {
    try {
      final user = await AuthService.instance.getStoredUser();
      final id = user?.businessId.trim();
      if (id != null && id.isNotEmpty) return id;
    } catch (_) {}
    return '100';
  }

  DocumentReference<Map<String, dynamic>> _settingsDoc(String businessId) {
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(businessId)
        .collection('settings')
        .doc('app_settings');
  }

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  static const String prefTaxKey = 'configured_tax_percentage';
  static const String prefGridColumnsKey = 'configured_product_grid_columns';
  static const String prefShowProductImagesKey = 'configured_show_product_images';
  static const String prefOdsGridColumnsKey = 'configured_ods_card_grid_columns';
  static const String prefKdsGridColumnsKey = 'configured_kds_card_grid_columns';
  static const String prefKdsOrientationKey = 'configured_kds_orientation';

  // ── SQLite DB for local persistent settings ───────────────────────
  static Database? _sqliteDb;
  static bool _sqliteUnavailable = false;

  @visibleForTesting
  static void setMockSqliteDb(Database? db) {
    _sqliteDb = db;
    _sqliteUnavailable = (db == null);
  }

  static Future<Database?> _getSqliteDb() async {
    if (_sqliteDb != null && _sqliteDb!.isOpen) return _sqliteDb;
    if (_sqliteUnavailable) return null;
    try {
      if (kIsWeb) {
        _sqliteUnavailable = true;
        return null;
      }
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        ffi.sqfliteFfiInit();
        final factory = ffi.databaseFactoryFfi;
        final dir = (await getApplicationSupportDirectory()).path;
        final dbPath = p.join(dir, 'pos_app_settings.db');
        _sqliteDb = await factory.openDatabase(dbPath);
      } else {
        final dir = (await getApplicationSupportDirectory()).path;
        final dbPath = p.join(dir, 'pos_app_settings.db');
        _sqliteDb = await openDatabase(dbPath);
      }
      await _sqliteDb?.execute('''
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
      await _sqliteDb?.execute('''
        CREATE TABLE IF NOT EXISTS floors (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          table_count INTEGER DEFAULT 0
        )
      ''');
      return _sqliteDb;
    } catch (e) {
      debugPrint('SettingsService SQLite init warning: $e');
      _sqliteUnavailable = true;
      return null;
    }
  }

  Future<String?> _getSqliteValue(String key) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        final rows = await db.query(
          'app_settings',
          columns: ['value'],
          where: 'key = ?',
          whereArgs: [key],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          return rows.first['value'] as String?;
        }
      }
    } catch (e) {
      debugPrint('SettingsService SQLite read warning ($key): $e');
    }
    return null;
  }

  Future<void> _setSqliteValue(String key, String value) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.insert(
          'app_settings',
          {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (e) {
      debugPrint('SettingsService SQLite write warning ($key): $e');
    }
  }

  // ── SQLite Floors helpers ────────────────────────────────────────

  /// Read all floors from SQLite local database (0ms local fetch)
  Future<List<FloorModel>> getFloorsFromSqlite() async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        final rows = await db.query('floors', orderBy: 'id ASC');
        if (rows.isNotEmpty) {
          return rows.map((r) => FloorModel.fromJson(r)).toList();
        }
      }
    } catch (e) {
      debugPrint('SettingsService getFloorsFromSqlite warning: $e');
    }
    return [];
  }

  /// Replace all floors in SQLite with the given list
  Future<void> saveFloorsToSqlite(List<FloorModel> floors) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.delete('floors');
        final batch = db.batch();
        for (final f in floors) {
          batch.insert('floors', {
            'id': f.id,
            'name': f.name,
            'table_count': f.tableCount,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      }
    } catch (e) {
      debugPrint('SettingsService saveFloorsToSqlite warning: $e');
    }
  }

  /// Insert single floor in SQLite
  Future<void> insertFloorInSqlite(FloorModel floor) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.insert('floors', {
          'id': floor.id,
          'name': floor.name,
          'table_count': floor.tableCount,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    } catch (e) {
      debugPrint('SettingsService insertFloorInSqlite warning: $e');
    }
  }

  /// Update floor name in SQLite
  Future<void> updateFloorInSqlite(int id, String name) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.update('floors', {'name': name}, where: 'id = ?', whereArgs: [id]);
      }
    } catch (e) {
      debugPrint('SettingsService updateFloorInSqlite warning: $e');
    }
  }

  /// Delete single floor from SQLite
  Future<void> deleteFloorFromSqlite(int id) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.delete('floors', where: 'id = ?', whereArgs: [id]);
      }
    } catch (e) {
      debugPrint('SettingsService deleteFloorFromSqlite warning: $e');
    }
  }

  // ── Sync Settings keys ───────────────────────────────────────────
  // These are written by [syncSettings] and read by [getLocalTax] /
  // [getLocalFloors]. Separate from the live-fetch keys above so the two
  // paths never overwrite each other.
  static const String prefSyncedTaxKey = 'synced_tax_percentage';
  static const String prefSyncedFloorsKey = 'synced_floors_json';
  static const String prefSyncedSettingsAt = 'synced_settings_at';

  /// Get tax percentage from SQLite local cache (default 5.0%) without hitting the network
  Future<double> getTaxPercentage() async {
    // 1. Try SQLite first
    final sqliteVal = await _getSqliteValue('tax_percentage');
    if (sqliteVal != null) {
      final tax = double.tryParse(sqliteVal);
      if (tax != null) return tax;
    }

    // 2. Fallback to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final tax = prefs.getDouble(prefTaxKey);
      if (tax != null) return tax;
    } catch (_) {}

    return 5.0;
  }

  /// Save configured tax percentage to SQLite, local cache, and backend MySQL
  Future<Map<String, dynamic>> setTaxPercentage(double taxPct) async {
    // 1. Write to SQLite immediately
    await _setSqliteValue('tax_percentage', taxPct.toString());
    await _setSqliteValue('synced_tax_percentage', taxPct.toString());

    // 2. Write to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefTaxKey, taxPct);
      await prefs.setDouble(prefSyncedTaxKey, taxPct);
    } catch (_) {}

    // 3. Sync with backend API or Firebase
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        await _settingsDoc(businessId).set({
          'tax_percentage': taxPct.toString(),
          'updated_at': DateTime.now().toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return {
          'success': true,
          'message': 'Tax percentage updated successfully.',
        };
      } catch (e) {
        return {
          'success': false,
          'message': 'Saved locally in SQLite, but failed to sync with Firestore: $e',
        };
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'setting_key': 'tax_percentage',
              'setting_value': taxPct.toString(),
            }),
          )
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Saved locally in SQLite, but failed to sync with backend: $e',
      };
    }
  }

  /// Alias for setTaxPercentage
  Future<Map<String, dynamic>> saveTaxPercentage(double taxPct) => setTaxPercentage(taxPct);

  /// Get product grid column count (3, 4, 5, 6, 7; default 4)
  Future<int> getProductGridColumns() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefGridColumnsKey);
      if (cols != null && cols >= 3 && cols <= 7) {
        return cols;
      }
    } catch (_) {}
    return 4; // Default 4 products per row
  }

  /// Save product grid column count (3, 4, 5, 6, 7)
  Future<bool> setProductGridColumns(int columns) async {
    if (columns < 3 || columns > 7) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefGridColumnsKey, columns);

      if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
        final businessId = await _resolveBusinessId();
        await _settingsDoc(businessId).set({
          'product_grid_columns': columns.toString(),
          'updated_at': DateTime.now().toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return true;
      }

      // Optionally sync to backend setting key
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'product_grid_columns',
          'setting_value': columns.toString(),
        }),
      ).timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return true; // Still saved locally
    }
  }

  /// Get ODS card grid column count (4, 5, or 6; default 4) from SQLite/cache
  Future<int> getOdsCardGridColumns() async {
    // 1. Try SQLite first
    final sqliteVal = await _getSqliteValue('ods_card_grid_columns');
    if (sqliteVal != null) {
      final cols = int.tryParse(sqliteVal);
      if (cols != null && (cols == 4 || cols == 5 || cols == 6)) {
        return cols;
      }
    }

    // 2. Fallback to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefOdsGridColumnsKey);
      if (cols != null && (cols == 4 || cols == 5 || cols == 6)) {
        return cols;
      }
    } catch (_) {}

    return 4; // Default 4 cards per row
  }

  /// Save ODS card grid column count (4, 5, or 6) to SQLite and local cache
  Future<bool> setOdsCardGridColumns(int columns) async {
    if (columns != 4 && columns != 5 && columns != 6) return false;

    // 1. Save to SQLite
    await _setSqliteValue('ods_card_grid_columns', columns.toString());

    // 2. Save to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefOdsGridColumnsKey, columns);
    } catch (_) {}

    // 3. Sync to backend setting key if available
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'ods_card_grid_columns',
          'setting_value': columns.toString(),
        }),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}

    return true;
  }

  /// Get KDS card grid column count (1, 2, or 3; default 1) from SQLite/cache
  Future<int> getKdsCardGridColumns() async {
    // 1. Try SQLite first
    final sqliteVal = await _getSqliteValue('kds_card_grid_columns');
    if (sqliteVal != null) {
      final cols = int.tryParse(sqliteVal);
      if (cols != null && (cols == 1 || cols == 2 || cols == 3)) {
        return cols;
      }
    }

    // 2. Fallback to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefKdsGridColumnsKey);
      if (cols != null && (cols == 1 || cols == 2 || cols == 3)) {
        return cols;
      }
    } catch (_) {}

    return 1; // Default 1 card per row
  }

  /// Save KDS card grid column count (1, 2, or 3) to SQLite and local cache
  Future<bool> setKdsCardGridColumns(int columns) async {
    if (columns != 1 && columns != 2 && columns != 3) return false;

    // 1. Save to SQLite
    await _setSqliteValue('kds_card_grid_columns', columns.toString());

    // 2. Save to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefKdsGridColumnsKey, columns);
    } catch (_) {}

    // 3. Sync to backend setting key if available
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'kds_card_grid_columns',
          'setting_value': columns.toString(),
        }),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}

    return true;
  }

  /// Get KDS layout orientation ('Vertical' or 'Horizontal'; default 'Vertical')
  Future<String> getKdsOrientation() async {
    // 1. Try SQLite first
    final sqliteVal = await _getSqliteValue('kds_orientation');
    if (sqliteVal != null && (sqliteVal == 'Vertical' || sqliteVal == 'Horizontal')) {
      return sqliteVal;
    }

    // 2. Fallback to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final ori = prefs.getString(prefKdsOrientationKey);
      if (ori != null && (ori == 'Vertical' || ori == 'Horizontal')) {
        return ori;
      }
    } catch (_) {}

    return 'Vertical'; // Default Vertical
  }

  /// Save KDS layout orientation ('Vertical' or 'Horizontal') to SQLite and local cache
  Future<bool> setKdsOrientation(String orientation) async {
    if (orientation != 'Vertical' && orientation != 'Horizontal') return false;

    // 1. Save to SQLite
    await _setSqliteValue('kds_orientation', orientation);

    // 2. Save to SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKdsOrientationKey, orientation);
    } catch (_) {}

    // 3. Sync to backend setting key if available
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'kds_orientation',
          'setting_value': orientation,
        }),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}

    return true;
  }

  /// Get whether product images should be displayed in the product grid (default true)
  Future<bool> getShowProductImages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final show = prefs.getBool(prefShowProductImagesKey);
      if (show != null) {
        return show;
      }
    } catch (_) {}
    return true; // Default ON (Show product images)
  }

  /// Save product images visibility setting (true = Show Images, false = Hide Images)
  Future<bool> setShowProductImages(bool show) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefShowProductImagesKey, show);

      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'show_product_images',
          'setting_value': show.toString(),
        }),
      ).timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return true; // Still saved locally
    }
  }

  /// Get register with password setting (default false)
  Future<bool> getRegisterWithPassword() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          final settings = body['settings'] as Map<String, dynamic>? ?? {};
          final val = settings['register_with_password']?.toString() ?? 'false';
          return val == 'true' || val == '1';
        }
      }
    } catch (_) {}
    return false;
  }

  /// Save register with password setting
  Future<bool> setRegisterWithPassword(bool enabled) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'register_with_password',
          'setting_value': enabled ? 'true' : 'false',
        }),
      ).timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Get Smart Ordering base web URL
  Future<String> getSmartOrderingBaseUrl() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          final settings = body['settings'] as Map<String, dynamic>? ?? {};
          return settings['smart_ordering_base_url']?.toString() ?? 'http://localhost:5173';
        }
      }
    } catch (_) {}
    return 'http://localhost:5173';
  }

  // ── Combined single-round-trip fetch for Card 4 ───────────────────────────
  /// Fetches register_with_password AND smart_ordering_base_url in one request.
  /// Both values live in the same /api/settings response, so splitting them
  /// into two sequential awaits was doubling the wait time unnecessarily.
  Future<({bool registerWithPassword, String smartOrderingUrl})> getSmartOrderingSettings() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          final settings = body['settings'] as Map<String, dynamic>? ?? {};
          final passStr = settings['register_with_password']?.toString() ?? 'false';
          final passReq = passStr == 'true' || passStr == '1';
          final url = settings['smart_ordering_base_url']?.toString() ?? 'http://localhost:5173';
          return (registerWithPassword: passReq, smartOrderingUrl: url);
        }
      }
    } catch (_) {}
    // Defaults when the backend is unreachable
    return (registerWithPassword: false, smartOrderingUrl: 'http://localhost:5173');
  }

  /// Save Smart Ordering base web URL
  Future<bool> setSmartOrderingBaseUrl(String url) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await client.post(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({
          'setting_key': 'smart_ordering_base_url',
          'setting_value': url.trim(),
        }),
      ).timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Fetch table QR details from backend
  Future<Map<String, dynamic>?> getTableQR(int tableId) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$tableId/qr');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Get list of payment methods
  Future<List<Map<String, dynamic>>> getPaymentMethods({bool enabledOnly = false}) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        final ref = PosFirebaseService.instance.firestore
            .collection('businesses')
            .doc(businessId)
            .collection('payment_methods');

        QuerySnapshot<Map<String, dynamic>> snap;
        if (enabledOnly) {
          snap = await ref.where('is_enabled', isEqualTo: true).get();
        } else {
          snap = await ref.get();
        }

        if (snap.docs.isNotEmpty) {
          return snap.docs.map((d) {
            final data = d.data();
            final isEnabled = data['is_enabled'] == true || data['is_enabled'] == 1;
            return {
              'id': data['id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
              'name': data['name'] ?? '',
              'code': data['code'] ?? d.id,
              'is_enabled': isEnabled ? 1 : 0,
            };
          }).toList();
        }
      } catch (e) {
        debugPrint('Firestore payment methods error: $e');
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/payment-methods${enabledOnly ? "?enabled_only=true" : ""}');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true && body['payment_methods'] is List) {
          return List<Map<String, dynamic>>.from(body['payment_methods'] as List);
        }
      }
    } catch (_) {}
    return [];
  }

  /// Toggle payment method enable/disable
  Future<bool> togglePaymentMethod(int id, bool isEnabled) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        await PosFirebaseService.instance.firestore
            .collection('businesses')
            .doc(businessId)
            .collection('payment_methods')
            .doc(id.toString())
            .set({
              'is_enabled': isEnabled,
              'updated_at': DateTime.now().toIso8601String(),
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
        return true;
      } catch (e) {
        debugPrint('Firestore toggle payment method error: $e');
        return false;
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/payment-methods/$id/toggle');
      final response = await client.put(
        uri,
        headers: AppConstants.jsonHeaders,
        body: jsonEncode({'is_enabled': isEnabled}),
      ).timeout(const Duration(seconds: 10));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  // ══════════════════════════════════════════════════
  //  SYNC SETTINGS — local-only copies of Tax & Floor
  // ══════════════════════════════════════════════════

  /// Fetches Tax and Floor data from the backend and stores them locally.
  ///
  /// Returns a result map:
  ///   { 'success': bool, 'message': String?, 'tax': double, 'floorCount': int }
  ///
  /// Table data is intentionally excluded — tables are live data that the POS
  /// always fetches in real time; syncing them locally would serve stale
  /// availability info to staff trying to seat guests.
  Future<Map<String, dynamic>> syncSettings() async {
    double? tax;
    List<FloorModel>? floors;
    final errors = <String>[];

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        final doc = await _settingsDoc(businessId).get();
        if (doc.exists) {
          final data = doc.data() ?? {};
          final taxStr = data['tax_percentage']?.toString() ?? '5.0';
          tax = double.tryParse(taxStr) ?? 5.0;
        } else {
          tax = 5.0;
        }
      } catch (e) {
        errors.add('Firestore settings: $e');
      }

      try {
        final floorsRes = await FloorTableService.instance.getFloors();
        if (floorsRes['success'] == true) {
          floors = (floorsRes['floors'] as List<FloorModel>?) ?? [];
        }
      } catch (e) {
        errors.add('Firestore floors: $e');
      }
    } else {
      // ── Tax ──────────────────────────────────────────────────────
      try {
        final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
        final response = await client
            .get(uri, headers: AppConstants.apiHeaders)
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true) {
            final settings = body['settings'] as Map<String, dynamic>? ?? {};
            final taxStr = settings['tax_percentage']?.toString() ?? '5.0';
            tax = double.tryParse(taxStr) ?? 5.0;
          } else {
            errors.add('Settings: ${body['message'] ?? 'unknown error'}');
          }
        } else {
          errors.add('Settings: HTTP ${response.statusCode}');
        }
      } catch (e) {
        errors.add('Settings: $e');
        debugPrint('SyncSettings: tax fetch failed: $e');
      }

      // ── Floors ───────────────────────────────────────────────────
      try {
        final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
        final response = await client
            .get(uri, headers: AppConstants.apiHeaders)
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true) {
            final rawList = body['floors'] as List<dynamic>? ?? [];
            floors = rawList
                .map((item) => FloorModel.fromJson(item as Map<String, dynamic>))
                .toList();
          } else {
            errors.add('Floors: ${body['message'] ?? 'unknown error'}');
          }
        } else {
          errors.add('Floors: HTTP ${response.statusCode}');
        }
      } catch (e) {
        errors.add('Floors: $e');
        debugPrint('SyncSettings: floors fetch failed: $e');
      }
    }

    // ── Persist to SQLite & SharedPreferences ────────────────────
    final nowIso = DateTime.now().toIso8601String();
    if (tax != null) {
      await _setSqliteValue('tax_percentage', tax.toString());
      await _setSqliteValue('synced_tax_percentage', tax.toString());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefTaxKey, tax);
      await prefs.setDouble(prefSyncedTaxKey, tax);
    }
    if (floors != null) {
      await saveFloorsToSqlite(floors);
      final prefs = await SharedPreferences.getInstance();
      final json = jsonEncode(floors.map((f) => f.toJson()).toList());
      await prefs.setString(prefSyncedFloorsKey, json);
    }
    if (tax != null || floors != null) {
      await _setSqliteValue('synced_settings_at', nowIso);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefSyncedSettingsAt, nowIso);
    }

    final success = errors.isEmpty;
    return {
      'success': success,
      'message': success ? null : errors.join('; '),
      'tax': tax,
      'floorCount': floors?.length,
    };
  }

  /// Returns the most recently synced tax percentage from SQLite local storage.
  ///
  /// Falls back to [getTaxPercentage] (which itself falls back to 5.0) when
  /// no sync has ever been run.
  Future<double> getLocalTax() async {
    final sqliteVal = await _getSqliteValue('synced_tax_percentage') ?? await _getSqliteValue('tax_percentage');
    if (sqliteVal != null) {
      final tax = double.tryParse(sqliteVal);
      if (tax != null) return tax;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getDouble(prefSyncedTaxKey) ??
          prefs.getDouble(prefTaxKey) ??
          5.0;
    } catch (_) {
      return 5.0;
    }
  }

  /// Returns the floors stored by the last [syncSettings] call from SQLite.
  ///
  /// Returns an empty list when no sync has ever been run.
  Future<List<FloorModel>> getLocalFloors() async {
    final sqliteFloors = await getFloorsFromSqlite();
    if (sqliteFloors.isNotEmpty) return sqliteFloors;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefSyncedFloorsKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => FloorModel.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('SyncSettings: getLocalFloors failed: $e');
      return [];
    }
  }

  /// When the settings were last successfully synced, or null if never.
  Future<DateTime?> getLastSyncedSettingsAt() async {
    final sqliteVal = await _getSqliteValue('synced_settings_at');
    if (sqliteVal != null) {
      final dt = DateTime.tryParse(sqliteVal);
      if (dt != null) return dt;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefSyncedSettingsAt);
      if (raw == null) return null;
      return DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }
}


