import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';

class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  static const String prefTaxKey = 'configured_tax_percentage';
  static const String prefGridColumnsKey = 'configured_product_grid_columns';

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
}


