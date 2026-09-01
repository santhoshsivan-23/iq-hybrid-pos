import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/user_model.dart';
import 'auth_service.dart';

class AccountService {
  AccountService._();
  static final AccountService instance = AccountService._();

  Future<void> _cacheUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefUser, user.toJsonString());
  }

  Future<Map<String, dynamic>> getAccount() async {
    try {
      final cached = await AuthService.instance.getStoredUser();
      if (cached == null) return {'success': false, 'message': 'Not logged in.'};

      final db = DatabaseService.instance.db;
      final rows = await db.query('users', where: 'id = ?', whereArgs: [cached.id], limit: 1);

      if (rows.isNotEmpty) {
        final u = UserModel.fromJson(rows.first);
        await _cacheUser(u);
        return {'success': true, 'user': u};
      }
      return {'success': true, 'user': cached};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> updateAccount({
    required String companyName,
    required String username,
    required String email,
    required String phone,
    required String industry,
  }) async {
    try {
      final cached = await AuthService.instance.getStoredUser();
      if (cached == null) return {'success': false, 'message': 'Not logged in.'};

      final db = DatabaseService.instance.db;

      // Check username collision
      final dupes = await db.query(
        'users',
        where: '(LOWER(username) = ? OR LOWER(email) = ?) AND id != ?',
        whereArgs: [username.trim().toLowerCase(), email.trim().toLowerCase(), cached.id],
      );
      if (dupes.isNotEmpty) {
        return {'success': false, 'message': 'Username or email already in use.'};
      }

      await db.update(
        'users',
        {
          'company_name': companyName.trim(),
          'username': username.trim(),
          'email': email.trim().toLowerCase(),
          'phone': phone.trim(),
          'industry': industry.trim(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [cached.id],
      );

      final updated = cached.copyWith(
        companyName: companyName.trim(),
        username: username.trim(),
        email: email.trim().toLowerCase(),
        phone: phone.trim(),
        industry: industry.trim(),
      );

      await _cacheUser(updated);

      return {'success': true, 'message': 'Account updated successfully.', 'user': updated};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (newPassword != confirmPassword) {
      return {'success': false, 'message': 'New passwords do not match.'};
    }

    try {
      final cached = await AuthService.instance.getStoredUser();
      if (cached == null) return {'success': false, 'message': 'Not logged in.'};

      final db = DatabaseService.instance.db;
      final rows = await db.query('users', where: 'id = ?', whereArgs: [cached.id]);
      if (rows.isEmpty) return {'success': false, 'message': 'User not found.'};

      final storedPass = rows.first['password'] as String;
      if (storedPass != currentPassword) {
        return {'success': false, 'message': 'Current password is incorrect.'};
      }

      await db.update(
        'users',
        {'password': newPassword, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [cached.id],
      );

      return {'success': true, 'message': 'Password changed successfully.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }
}
