import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/models.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final term = emailOrUsername.trim().toLowerCase();

      final rows = await db.query(
        'users',
        where: 'LOWER(email) = ? OR LOWER(username) = ?',
        whereArgs: [term, term],
        limit: 1,
      );

      if (rows.isEmpty) {
        return {
          'success': false,
          'message': 'User not found.',
        };
      }

      final userRow = rows.first;
      final storedPass = userRow['password'] as String;

      if (storedPass != password) {
        return {
          'success': false,
          'message': 'Invalid password.',
        };
      }

      final user = UserModel.fromJson(userRow);
      final fakeToken = 'offline-jwt-${DateTime.now().millisecondsSinceEpoch}';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefToken, fakeToken);
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      return {
        'success': true,
        'token': fakeToken,
        'user': user.toJson(),
      };
    } catch (e) {
      debugPrint('[AuthService Subterminal] login error: $e');
      return {
        'success': false,
        'message': 'Login error: $e',
      };
    }
  }

  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.prefToken);
  }

  Future<UserModel?> getStoredUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.prefUser);
    if (raw == null) return null;
    try {
      return UserModel.fromJsonString(raw);
    } catch (_) {
      return null;
    }
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefToken);
    await prefs.remove(AppConstants.prefUser);
  }

  Future<Map<String, String>> authHeaders({bool json = false}) async {
    final token = await getToken();
    return {
      ...(json ? AppConstants.jsonHeaders : AppConstants.apiHeaders),
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }
}
