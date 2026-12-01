import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../data/user_sqlite.dart';
import '../models/user_model.dart';
import 'auth_service.dart';

/// Service layer for the signed-in user's own account.
///
/// Every call is authenticated with the stored JWT and the backend resolves the
/// account from that token — no user id is ever sent from the client, so there
/// is no request shape that could reach somebody else's record.
class AccountService {
  AccountService._();
  static final AccountService instance = AccountService._();

  static const Duration _timeout = Duration(seconds: 15);

  /// HTTP client used for every call. Swappable so widget tests can serve
  /// canned payloads without a running backend.
  @visibleForTesting
  http.Client client = http.Client();

  Future<Map<String, String>> _headers() async {
    return await AuthService.instance.getAuthHeaders(isJson: true);
  }

  /// Mirrors the freshly saved account into local storage so the header,
  /// sidebar and any later cold start read the updated details.
  Future<void> _cacheUser(UserModel user, {Map<String, dynamic>? rawUser}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefUser, user.toJsonString());
    final token = await AuthService.instance.getToken();
    if (token != null && token.isNotEmpty) {
      await UserSqlite.instance.upsertUser(
        user,
        sessionToken: token,
        rawUserJson: rawUser,
      );
    }
  }

  /// Wraps a response body into the `{success, message, user?}` shape the
  /// screens consume, caching the user on success.
  Future<Map<String, dynamic>> _handleUserResponse(http.Response response) async {
    final body = jsonDecode(response.body) as Map<String, dynamic>;

    if (body['success'] == true && body['user'] != null) {
      final rawMap = Map<String, dynamic>.from(body['user'] as Map);
      final user = UserModel.fromJson(rawMap);
      await _cacheUser(user, rawUser: rawMap);
      return {
        'success': true,
        'message': body['message'] ?? '',
        'user': user,
      };
    }

    return {
      'success': false,
      'message': body['message'] ?? 'Something went wrong. Please try again.',
    };
  }

  // ── Read ──────────────────────────────────────────
  /// Fetches the current account. Falls back to the locally cached user when
  /// the backend is unreachable, so the page still renders offline.
  Future<Map<String, dynamic>> getAccount() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.accountEndpoint}');
      final response =
          await client.get(uri, headers: await _headers()).timeout(_timeout);

      return await _handleUserResponse(response);
    } catch (_) {
      final cached = await AuthService.instance.getStoredUser();
      if (cached != null) {
        return {
          'success': true,
          'message': 'Showing saved details — could not reach the server.',
          'user': cached,
          'offline': true,
        };
      }
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Update ────────────────────────────────────────
  /// Saves the editable fields. Read-only fields are not sent at all — the
  /// backend would ignore them regardless.
  Future<Map<String, dynamic>> updateAccount({
    required String companyName,
    required String username,
    required String email,
    required String phone,
    required String industry,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.accountEndpoint}');
      final response = await client
          .put(
            uri,
            headers: await _headers(),
            body: jsonEncode({
              'company_name': companyName,
              'username': username,
              'email': email,
              'phone': phone,
              'industry': industry,
            }),
          )
          .timeout(_timeout);

      return await _handleUserResponse(response);
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Change password ───────────────────────────────
  /// Changes the password after the backend verifies [currentPassword].
  /// Nothing here is cached or stored locally.
  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}${AppConstants.changePasswordEndpoint}');
      final response = await client
          .put(
            uri,
            headers: await _headers(),
            body: jsonEncode({
              'current_password': currentPassword,
              'new_password': newPassword,
              'confirm_password': confirmPassword,
            }),
          )
          .timeout(_timeout);

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return {
        'success': body['success'] == true,
        'message': body['message'] ??
            (body['success'] == true
                ? 'Password changed successfully.'
                : 'Could not change your password. Please try again.'),
      };
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }
}
