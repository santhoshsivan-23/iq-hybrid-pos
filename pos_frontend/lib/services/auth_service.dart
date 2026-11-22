import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';
import 'business_module_service.dart';

/// Service layer for all authentication-related API calls.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  /// HTTP client used for requests; can be swapped in tests.
  @visibleForTesting
  http.Client client = http.Client();

  // ── Register ──────────────────────────────────────
  /// Sends a registration request to the backend.
  /// Returns a [Map] with `success`, `message`, and optionally `user`.
  /// Registration does not create an account — it files one for approval.
  ///
  /// A success here means the details reached the licensing registry and are
  /// waiting for an administrator. The response carries the `customer_id` the
  /// business is known by from now on; it never changes, and it is what the
  /// customer quotes when asking about their approval or renewal.
  Future<Map<String, dynamic>> register({
    required String companyName,
    required String ownerName,
    required String username,
    required String email,
    required String phone,
    required String password,
    required String confirmPassword,
    required String industry,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.registerEndpoint}');

      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'company_name': companyName,
              'owner_name': ownerName,
              'username': username,
              'email': email,
              'phone': phone,
              'password': password,
              'confirm_password': confirmPassword,
              'industry': industry,
            }),
          )
          .timeout(const Duration(seconds: 20));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Licensing ─────────────────────────────────────
  /// Asks an administrator to extend this business's license.
  ///
  /// [renewalToken] comes from the failed login that reported
  /// `LICENSE_EXPIRED`, and is only issued to the Admin account — staff never
  /// receive one, so they cannot reach this endpoint at all.
  Future<Map<String, dynamic>> renewLicense({
    required String renewalToken,
  }) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}${AppConstants.renewLicenseEndpoint}');

      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'renewal_token': renewalToken}),
          )
          .timeout(const Duration(seconds: 20));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to reach the licensing service. Please try again.',
      };
    }
  }

  /// Current state of a submitted registration, by customer ID.
  Future<Map<String, dynamic>> registrationStatus(String customerId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}${AppConstants.registrationEndpoint}/$customerId',
      );

      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 20));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to reach the licensing service. Please try again.',
      };
    }
  }

  // ── Login ─────────────────────────────────────────
  /// Sends a login request. On success, persists the token and user to
  /// [SharedPreferences] and returns the full response map.
  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.loginEndpoint}');

      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'email_or_username': emailOrUsername,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(AppConstants.prefToken, body['token'] as String);
        final user = UserModel.fromJson(body['user'] as Map<String, dynamic>);
        await prefs.setString(AppConstants.prefUser, user.toJsonString());
      }

      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Session helpers ───────────────────────────────
  /// Returns the stored JWT token, or null if not logged in.
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.prefToken);
  }

  /// Returns the stored [UserModel], or null if not logged in.
  Future<UserModel?> getStoredUser() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(AppConstants.prefUser);
    if (json == null) return null;
    return UserModel.fromJsonString(json);
  }

  /// Returns the current business ID from the stored session user, or null if not logged in.
  Future<String?> getBusinessId() async {
    final user = await getStoredUser();
    final biz = user?.businessId.trim();
    return (biz != null && biz.isNotEmpty) ? biz : null;
  }

  /// Builds API headers populated with session Token and X-Business-Id.
  Future<Map<String, String>> getAuthHeaders({bool isJson = false}) async {
    final token = await getToken();
    final bizId = await getBusinessId();
    final headers = <String, String>{
      ...(isJson ? AppConstants.jsonHeaders : AppConstants.apiHeaders),
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    if (bizId != null && bizId.isNotEmpty) {
      headers['X-Business-Id'] = bizId;
    }
    return headers;
  }

  /// Clears active session credentials while retaining business identity and
  /// locally stored license expiration date for offline and startup checks.
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefToken);
    final userJson = prefs.getString(AppConstants.prefUser);
    if (userJson != null) {
      try {
        final map = jsonDecode(userJson) as Map<String, dynamic>;
        map['token'] = null;
        await prefs.setString(AppConstants.prefUser, jsonEncode(map));
      } catch (_) {}
    }
    BusinessModuleService.instance.resetToDefault();
  }

  /// Updates the existing locally stored license expiration date inside [AppConstants.prefUser]
  /// in SharedPreferences without adding any SQLite column or duplicate storage.
  Future<void> updateStoredExpirationDate(String? expirationDate, {int? daysRemaining}) async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(AppConstants.prefUser);
    Map<String, dynamic> map;
    if (json != null && json.isNotEmpty) {
      try {
        map = jsonDecode(json) as Map<String, dynamic>;
      } catch (_) {
        map = <String, dynamic>{};
      }
    } else {
      map = <String, dynamic>{
        'id': 0,
        'business_id': '',
        'username': '',
        'email': '',
        'role': 'Staff',
        'status': 'Active',
      };
    }
    map['expiration_date'] = expirationDate;
    if (daysRemaining != null) {
      map['license_days_remaining'] = daysRemaining;
    }
    await prefs.setString(AppConstants.prefUser, jsonEncode(map));
  }

  /// Validates whether a license expiration date is reached or passed.
  /// A license that expires on a day runs out ON that day.
  /// Null, empty, or unparseable dates are considered NOT expired.
  bool isLicenseExpired(String? dateStr) {
    if (dateStr == null || dateStr.trim().isEmpty) return false;
    final text = dateStr.trim();
    DateTime? expDate;
    try {
      expDate = DateTime.parse(text);
    } catch (_) {
      final dmy = RegExp(r'^(\d{2})[-/](\d{2})[-/](\d{4})$').firstMatch(text);
      if (dmy != null) {
        expDate = DateTime.tryParse('${dmy.group(3)}-${dmy.group(2)}-${dmy.group(1)}');
      }
    }
    if (expDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expiry = DateTime(expDate.year, expDate.month, expDate.day);
    return !expiry.isAfter(today);
  }

  /// Returns true if a session token exists in storage.
  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}
