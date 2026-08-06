import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';

/// Service layer for all authentication-related API calls.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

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

      final response = await http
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

      final response = await http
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

      final response = await http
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

      final response = await http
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

  /// Clears all stored session data (logout).
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefToken);
    await prefs.remove(AppConstants.prefUser);
  }

  /// Returns true if a session token exists in storage.
  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}
