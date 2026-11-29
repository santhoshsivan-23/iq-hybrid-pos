import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import 'pos_service.dart';

/// Sign-in for the Sub-Terminal POS.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  http.Client? _clientOverride;

  @visibleForTesting
  http.Client get client => _clientOverride ?? PosService.instance.client;

  @visibleForTesting
  set client(http.Client value) => _clientOverride = value;

  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
  }) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}${AppConstants.loginEndpoint}');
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
        'message': 'Unable to reach the server. Check your connection.',
      };
    }
  }

  Future<String?> getToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(AppConstants.prefToken);
    } catch (_) {
      return null;
    }
  }

  Future<UserModel?> getStoredUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.prefUser);
      if (raw == null) return null;
      return UserModel.fromJsonString(raw);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getBusinessId() async {
    final user = await getStoredUser();
    final id = user?.businessId.trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> logout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConstants.prefToken);
      await prefs.remove(AppConstants.prefUser);
    } catch (_) {}
  }

  /// Authorization header for authenticated API calls.
  Future<Map<String, String>> authHeaders({bool json = false}) async {
    final token = await getToken();
    final bizId = await getBusinessId();
    return {
      ...(json ? AppConstants.jsonHeaders : AppConstants.apiHeaders),
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (bizId != null && bizId.isNotEmpty) 'X-Business-Id': bizId,
    };
  }

  Future<Map<String, String>> getAuthHeaders({bool isJson = false}) =>
      authHeaders(json: isJson);
}
