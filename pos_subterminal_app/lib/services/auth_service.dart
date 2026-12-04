import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';

/// Sign-in for the Mobile POS.
///
/// There is no registration here by design. Waiter accounts are created by an
/// administrator in the Terminal Management portal; letting the handset mint
/// its own accounts would put an unvetted login on the floor.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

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

  /// Returns the current business ID from the stored session user, or null if unavailable.
  Future<String?> getBusinessId() async {
    final user = await getStoredUser();
    final biz = user?.businessId.trim();
    return (biz != null && biz.isNotEmpty) ? biz : null;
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

  /// Authorization and tenant headers (`Bearer` token + `X-Business-Id`, plus optional `X-Terminal-Id`).
  Future<Map<String, String>> authHeaders({
    bool json = false,
    String? businessId,
    int? terminalId,
  }) async {
    final token = await getToken();
    final explicitBiz = businessId?.trim();
    final bizId = (explicitBiz != null && explicitBiz.isNotEmpty)
        ? explicitBiz
        : await getBusinessId();
    return {
      ...(json ? AppConstants.jsonHeaders : AppConstants.apiHeaders),
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (bizId != null && bizId.isNotEmpty) 'X-Business-Id': bizId,
      if (terminalId != null && terminalId > 0) 'X-Terminal-Id': '$terminalId',
    };
  }

  Future<Map<String, String>> getAuthHeaders({bool isJson = false}) =>
      authHeaders(json: isJson);
}
