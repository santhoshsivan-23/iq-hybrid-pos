import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/database_service.dart';
import '../models/floor_table_model.dart';
import 'sync/local_sync_server.dart';

class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  static const String prefTaxKey = 'configured_tax_percentage';
  static const String prefGridColumnsKey = 'configured_product_grid_columns';
  static const String prefShowProductImagesKey = 'configured_show_product_images';
  static const String prefOdsGridColumnsKey = 'configured_ods_card_grid_columns';
  static const String prefKdsGridColumnsKey = 'configured_kds_card_grid_columns';
  static const String prefKdsOrientationKey = 'configured_kds_orientation';
  static const String prefHideHeaderFooterKey = 'configured_hide_header_footer';
  static const String prefSyncedTaxKey = 'synced_tax_percentage';
  static const String prefSyncedFloorsKey = 'synced_floors_json';
  static const String prefSyncedSettingsAt = 'synced_settings_at';

  static final ValueNotifier<bool> hideHeaderFooterNotifier = ValueNotifier<bool>(true);

  Future<bool> getHideHeaderFooter() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hide = prefs.getBool(prefHideHeaderFooterKey) ?? true;
      hideHeaderFooterNotifier.value = hide;
      return hide;
    } catch (_) {
      return true;
    }
  }

  Future<bool> setHideHeaderFooter(bool hide) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefHideHeaderFooterKey, hide);
      await applyHeaderFooterSetting(hide);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> applyHeaderFooterSetting(bool hide) async {
    try {
      hideHeaderFooterNotifier.value = hide;
      if (hide) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        );
        SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
          statusBarColor: Colors.black,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Colors.black,
          systemNavigationBarIconBrightness: Brightness.light,
        ));
      }
    } catch (_) {}
  }

  // ── TAX SETTINGS ─────────────────────────────────────────────

  Future<double> getTaxPercentage() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('settings', where: "setting_key = 'tax_percentage'", limit: 1);
      if (rows.isNotEmpty) {
        final val = double.tryParse(rows.first['setting_value'] as String);
        if (val != null) return val;
      }
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getDouble(prefTaxKey) ?? 5.0;
    } catch (_) {
      return 5.0;
    }
  }

  Future<Map<String, dynamic>> setTaxPercentage(double taxPct) async {
    try {
      final db = DatabaseService.instance.db;
      await db.rawInsert('''
        INSERT OR REPLACE INTO settings (setting_key, setting_value, updated_at)
        VALUES ('tax_percentage', ?, datetime('now'))
      ''', [taxPct.toString()]);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefTaxKey, taxPct);

      LocalSyncServer.instance.broadcastEvent('SETTING_CHANGED', {
        'setting_key': 'tax_percentage',
        'setting_value': taxPct.toString(),
      });

      return {'success': true, 'message': 'Tax rate updated.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> saveTaxPercentage(double taxPct) => setTaxPercentage(taxPct);

  // ── GRID & DISPLAY SETTINGS ──────────────────────────────────

  Future<int> getProductGridColumns() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefGridColumnsKey);
      if (cols != null && cols >= 3 && cols <= 7) return cols;
    } catch (_) {}
    return 4;
  }

  Future<bool> setProductGridColumns(int columns) async {
    if (columns < 3 || columns > 7) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefGridColumnsKey, columns);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<int> getOdsCardGridColumns() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefOdsGridColumnsKey);
      if (cols != null && (cols == 4 || cols == 5 || cols == 6)) return cols;
    } catch (_) {}
    return 4;
  }

  Future<bool> setOdsCardGridColumns(int columns) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefOdsGridColumnsKey, columns);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<int> getKdsCardGridColumns() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefKdsGridColumnsKey);
      if (cols != null && (cols == 1 || cols == 2 || cols == 3)) return cols;
    } catch (_) {}
    return 1;
  }

  Future<bool> setKdsCardGridColumns(int columns) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefKdsGridColumnsKey, columns);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> getKdsOrientation() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(prefKdsOrientationKey) ?? 'Vertical';
    } catch (_) {
      return 'Vertical';
    }
  }

  Future<bool> setKdsOrientation(String orientation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKdsOrientationKey, orientation);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> getShowProductImages() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('settings', where: "setting_key = 'show_product_images'", limit: 1);
      if (rows.isNotEmpty) {
        return rows.first['setting_value'] == 'true' || rows.first['setting_value'] == '1';
      }
    } catch (_) {}
    return true;
  }

  Future<bool> setShowProductImages(bool show) async {
    try {
      final db = DatabaseService.instance.db;
      await db.rawInsert('''
        INSERT OR REPLACE INTO settings (setting_key, setting_value, updated_at)
        VALUES ('show_product_images', ?, datetime('now'))
      ''', [show ? 'true' : 'false']);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ── PAYMENT METHODS ──────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getPaymentMethods({bool enabledOnly = false}) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'payment_methods',
        where: enabledOnly ? 'is_enabled = 1' : null,
        orderBy: 'display_order ASC, id ASC',
      );
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return [];
    }
  }

  Future<bool> togglePaymentMethod(int id, bool isEnabled) async {
    try {
      final db = DatabaseService.instance.db;
      await db.update('payment_methods', {'is_enabled': isEnabled ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ── SYNC SETTINGS CACHE ──────────────────────────────────────

  Future<Map<String, dynamic>> syncSettings() async {
    final tax = await getTaxPercentage();
    final db = DatabaseService.instance.db;
    final floorsRows = await db.query('floors');
    final floors = floorsRows.map((r) => FloorModel.fromJson(r)).toList();

    return {
      'success': true,
      'tax': tax,
      'floorCount': floors.length,
    };
  }

  Future<double> getLocalTax() async => getTaxPercentage();

  Future<List<FloorModel>> getLocalFloors() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('floors');
      return rows.map((r) => FloorModel.fromJson(r)).toList();
    } catch (_) {
      return [];
    }
  }

  // ── SMART ORDERING & QR ─────────────────────────────────────

  Future<Map<String, dynamic>?> getTableQR(int tableId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('tables', where: 'id = ?', whereArgs: [tableId], limit: 1);
      if (rows.isNotEmpty) {
        final t = rows.first;
        return {
          'table_id': tableId,
          'table_name': t['table_name'],
          'qr_url': t['qr_url'] ?? 'http://localhost:5173/menu?table=$tableId',
        };
      }
    } catch (_) {}
    return null;
  }

  Future<({bool registerWithPassword, String smartOrderingUrl})> getSmartOrderingSettings() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('settings');
      final map = {for (final r in rows) r['setting_key'] as String: r['setting_value'] as String};
      final regPass = map['register_with_password'] == 'true' || map['register_with_password'] == '1';
      final url = map['smart_ordering_base_url'] ?? 'http://localhost:5173';
      return (registerWithPassword: regPass, smartOrderingUrl: url);
    } catch (_) {
      return (registerWithPassword: false, smartOrderingUrl: 'http://localhost:5173');
    }
  }

  Future<bool> setRegisterWithPassword(bool enabled) async {
    try {
      final db = DatabaseService.instance.db;
      await db.rawInsert('''
        INSERT OR REPLACE INTO settings (setting_key, setting_value, updated_at)
        VALUES ('register_with_password', ?, datetime('now'))
      ''', [enabled ? 'true' : 'false']);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setSmartOrderingBaseUrl(String url) async {
    try {
      final db = DatabaseService.instance.db;
      await db.rawInsert('''
        INSERT OR REPLACE INTO settings (setting_key, setting_value, updated_at)
        VALUES ('smart_ordering_base_url', ?, datetime('now'))
      ''', [url.trim()]);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<FloorModel>> getFloorsFromSqlite() async => getLocalFloors();
  Future<void> saveFloorsToSqlite(List<FloorModel> floors) async {}
  Future<DateTime?> getLastSyncedSettingsAt() async => DateTime.now();
}
