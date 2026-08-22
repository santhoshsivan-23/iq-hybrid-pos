import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';

class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  static const String prefTaxKey = 'configured_tax_percentage';
  static const String prefGridColumnsKey = 'configured_product_grid_columns';
  static const String prefShowProductImagesKey = 'configured_show_product_images';

  // ── Sync Settings keys ───────────────────────────────────────────
  // These are written by [syncSettings] and read by [getLocalTax] /
  // [getLocalFloors]. Separate from the live-fetch keys above so the two
  // paths never overwrite each other.
  static const String prefSyncedTaxKey = 'synced_tax_percentage';
  static const String prefSyncedFloorsKey = 'synced_floors_json';
  static const String prefSyncedSettingsAt = 'synced_settings_at';

  /// Get tax percentage from backend or local cache (default 5.0%)
  Future<double> getTaxPercentage() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          final settings = body['settings'] as Map<String, dynamic>? ?? {};
          final taxStr = settings['tax_percentage']?.toString() ?? '5.0';
          final taxVal = double.tryParse(taxStr) ?? 5.0;

          // Save to local cache
          final prefs = await SharedPreferences.getInstance();
          await prefs.setDouble(prefTaxKey, taxVal);

          return taxVal;
        }
      }
    } catch (_) {
      // Fallback to local SharedPreferences cache
    }

    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(prefTaxKey) ?? 5.0;
  }

  /// Save configured tax percentage to backend MySQL and local cache
  Future<Map<String, dynamic>> setTaxPercentage(double taxPct) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefTaxKey, taxPct);

      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await http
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
        'message': 'Saved locally, but failed to sync with backend: $e',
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

      // Optionally sync to backend setting key
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      await http.post(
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
      await http.post(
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
      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));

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
      final response = await http.post(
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
      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));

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
      final response = await http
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
      final response = await http.post(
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
      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Get list of payment methods
  Future<List<Map<String, dynamic>>> getPaymentMethods({bool enabledOnly = false}) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/payment-methods${enabledOnly ? "?enabled_only=true" : ""}');
      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));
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
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/payment-methods/$id/toggle');
      final response = await http.put(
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

    // ── Tax ──────────────────────────────────────────────────────
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/settings');
      final response = await http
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
      final response = await http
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

    // ── Persist ──────────────────────────────────────────────────
    if (tax != null || floors != null) {
      final prefs = await SharedPreferences.getInstance();
      if (tax != null) {
        await prefs.setDouble(prefSyncedTaxKey, tax);
        // Also update the live-fetch cache so getTaxPercentage() stays consistent.
        await prefs.setDouble(prefTaxKey, tax);
      }
      if (floors != null) {
        final json = jsonEncode(floors.map((f) => f.toJson()).toList());
        await prefs.setString(prefSyncedFloorsKey, json);
      }
      await prefs.setString(
        prefSyncedSettingsAt,
        DateTime.now().toIso8601String(),
      );
    }

    final success = errors.isEmpty;
    return {
      'success': success,
      'message': success ? null : errors.join('; '),
      'tax': tax,
      'floorCount': floors?.length,
    };
  }

  /// Returns the most recently synced tax percentage from local storage.
  ///
  /// Falls back to [getTaxPercentage] (which itself falls back to 5.0) when
  /// no sync has ever been run.
  Future<double> getLocalTax() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(prefSyncedTaxKey) ??
        prefs.getDouble(prefTaxKey) ??
        5.0;
  }

  /// Returns the floors stored by the last [syncSettings] call.
  ///
  /// Returns an empty list when no sync has ever been run.
  Future<List<FloorModel>> getLocalFloors() async {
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
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefSyncedSettingsAt);
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }
}


