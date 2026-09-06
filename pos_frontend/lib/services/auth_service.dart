import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/user_model.dart';
import 'firestore_license_service.dart';
import 'terminal_service.dart';

/// Service layer for local SQLite authentication and direct Firestore licensing.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  // ── Register ──────────────────────────────────────
  /// Submits registration to Firestore only once, then caches locally in SQLite with status='Pending'.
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
    if (password != confirmPassword) {
      return {
        'success': false,
        'message': 'Passwords do not match.',
      };
    }

    try {
      final db = DatabaseService.instance.db;

      // 1. Check if there is already a pending or existing registration in local SQLite
      final existingUsers = await db.query(
        'users',
        where: 'status = ? OR LOWER(username) = ? OR LOWER(email) = ?',
        whereArgs: ['Pending', username.trim().toLowerCase(), email.trim().toLowerCase()],
        limit: 1,
      );

      if (existingUsers.isNotEmpty) {
        final existing = existingUsers.first;
        final existingCustomerId = (existing['customer_id'] as String?) ?? '';

        if (existingCustomerId.isNotEmpty) {
          debugPrint('[AuthService] Found existing local registration ($existingCustomerId). Checking Firestore status...');
          final statusRes = await registrationStatus(existingCustomerId);
          if (statusRes['status'] == 'Accepted') {
            return {
              'success': true,
              'status': 'Accepted',
              'customer_id': existingCustomerId,
              'message': 'Registration is approved. You can now log in.',
            };
          } else {
            return {
              'success': true,
              'code': 'REGISTRATION_PENDING',
              'customer_id': existingCustomerId,
              'message': 'Registration is already submitted and pending admin approval.',
            };
          }
        }
      }

      // 2. Call Firestore registration API ONLY ONCE
      final result = await FirestoreLicenseService.instance.createRegistration(
        companyName: companyName,
        ownerName: ownerName,
        username: username,
        email: email,
        phone: phone,
        password: password,
        industry: industry,
      );

      if (result['success'] == true) {
        final customerId = result['customer_id']?.toString() ?? 'C1001';
        final businessId = customerId.replaceAll(RegExp(r'[^0-9]'), '');
        final hashedPass = FirestoreLicenseService.instance.hashPassword(password);

        // 3. Store registration locally in SQLite with status='Active'.
        //    In offline mode there is no admin approval step — accounts are
        //    activated immediately in local SQLite.
        await db.rawInsert('''
          INSERT OR REPLACE INTO users 
            (id, business_id, company_name, customer_id, owner_name, username, email, phone, password, industry, role, status, expiration_date)
          VALUES 
            (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Admin', 'Active', '2099-12-31')
        ''', [
          businessId,
          companyName.trim(),
          customerId,
          ownerName.trim(),
          username.trim(),
          email.trim().toLowerCase(),
          phone.trim(),
          hashedPass,
          industry.trim(),
        ]);

        // Save company name in settings
        await db.rawInsert(
          'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
          ['company_name', companyName.trim()],
        );
        await db.rawInsert(
          'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
          ['business_name', companyName.trim()],
        );

        debugPrint('[AuthService] Stored Pending registration $customerId in local SQLite with company "${companyName.trim()}"');
      }

      return result;
    } catch (e) {
      debugPrint('[AuthService] register error: $e');
      return {
        'success': false,
        'message': 'Registration error: $e',
      };
    }
  }

  // ── Licensing & Renewal ───────────────────────────

  /// Requests license extension directly via Firestore.
  Future<Map<String, dynamic>> renewLicense({
    required String renewalToken,
  }) async {
    try {
      final user = await getStoredUser();
      final customerId = user?.customerId.isNotEmpty == true
          ? user!.customerId
          : (user?.businessId != null ? 'C${user!.businessId}' : renewalToken);

      final result = await FirestoreLicenseService.instance.requestRenewal(customerId);
      return result;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to contact licensing service: $e',
      };
    }
  }

  /// Checks approval status of customer ID from Firestore and updates local SQLite.
  /// When confirmed/accepted, saves company name and creates the Primary Terminal automatically in SQLite.
  Future<Map<String, dynamic>> registrationStatus(String customerId) async {
    try {
      final result = await FirestoreLicenseService.instance.checkRegistrationStatus(customerId);
      if (result['success'] != true) return result;

      final status = result['status'] as String? ?? 'Pending';
      final customer = result['customer'] as Map<String, dynamic>?;

      if (status == 'Accepted' && customer != null) {
        // Update local SQLite user to Active with new expiration date
        final db = DatabaseService.instance.db;
        final businessId = (customer['customerId'] as String?)?.replaceAll(RegExp(r'[^0-9]'), '') ?? '100';
        final expDate = customer['expirationDate'] as String? ?? '2099-12-31';
        final companyName = (customer['businessName'] as String?)?.trim().isNotEmpty == true
            ? customer['businessName'].toString().trim()
            : (customer['companyName'] as String?)?.trim().isNotEmpty == true
                ? customer['companyName'].toString().trim()
                : 'IQ Restaurant';

        await db.rawInsert('''
          INSERT OR REPLACE INTO users 
            (id, business_id, company_name, customer_id, owner_name, username, email, phone, password, industry, role, status, expiration_date)
          VALUES 
            (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Admin', 'Active', ?)
        ''', [
          businessId,
          companyName,
          customer['customerId'] ?? customerId,
          customer['ownerName'] ?? 'Owner',
          customer['username'] ?? 'admin',
          customer['email'] ?? 'admin@iqpos.local',
          customer['phone'] ?? '',
          customer['passwordHash'] ?? 'admin123',
          customer['industry'] ?? 'Restaurant',
          expDate,
        ]);

        // Save company name in SQLite settings table
        await db.rawInsert(
          'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
          ['company_name', companyName],
        );
        await db.rawInsert(
          'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
          ['business_name', companyName],
        );

        // Automatically create Primary Terminal with the Company Name as terminal name in SQLite
        final primaryTerminal = await TerminalService.instance.ensurePrimaryTerminal(
          companyName: companyName,
          businessId: businessId,
        );

        result['terminal'] = primaryTerminal.toJson();

        debugPrint('[AuthService] ✅ Activated approved account $customerId in local SQLite with Primary Terminal "${primaryTerminal.terminalName}" (Expires: $expDate)');
      }

      return result;
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to reach licensing service: $e',
      };
    }
  }

  // ── Helper Authentication Methods ────────────────────────────

  /// Checks if a user record exists in the local SQLite `users` table.
  Future<Map<String, dynamic>?> checkLocalUser(String emailOrUsername) async {
    try {
      final db = DatabaseService.instance.db;
      final term = emailOrUsername.trim().toLowerCase();
      final rows = await db.query(
        'users',
        where: 'LOWER(username) = ? OR LOWER(email) = ? OR LOWER(customer_id) = ?',
        whereArgs: [term, term, term],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return Map<String, dynamic>.from(rows.first);
      }
      return null;
    } catch (e) {
      debugPrint('[AuthService] checkLocalUser error: $e');
      return null;
    }
  }

  /// Validates input password against stored plain text or hashed password in SQLite.
  bool validateLocalPassword(Map<String, dynamic> userRow, String password) {
    final storedPass = (userRow['password'] as String?) ?? '';
    final hashedInput = FirestoreLicenseService.instance.hashPassword(password);
    return storedPass == password || storedPass == hashedInput;
  }

  /// Evaluates local user expiration date against current DateTime.now().
  Map<String, dynamic> checkExpiration(Map<String, dynamic> userRow) {
    final expStr = userRow['expiration_date'] as String?;
    if (expStr == null || expStr.isEmpty) {
      return {'isExpired': false, 'expirationDate': null};
    }
    final expDate = DateTime.tryParse(expStr);
    if (expDate == null) {
      return {'isExpired': false, 'expirationDate': expStr};
    }
    final now = DateTime.now();
    final isExpired = now.isAfter(expDate.add(const Duration(days: 1)));
    return {
      'isExpired': isExpired,
      'expirationDate': expStr,
    };
  }

  /// Synchronizes a Firestore customer record into local SQLite `users` table.
  Future<Map<String, dynamic>> syncUserToSqlite(Map<String, dynamic> customer) async {
    final db = DatabaseService.instance.db;
    final customerId = (customer['customerId'] as String?) ?? (customer['id'] as String?) ?? 'C1001';
    final businessId = customerId.replaceAll(RegExp(r'[^0-9]'), '');
    final expDate = customer['expirationDate'] as String? ?? '2099-12-31';
    final companyName = (customer['businessName'] as String?)?.trim().isNotEmpty == true
        ? customer['businessName'].toString().trim()
        : (customer['companyName'] as String?)?.trim().isNotEmpty == true
            ? customer['companyName'].toString().trim()
            : 'IQ Restaurant';

    await db.rawInsert('''
      INSERT OR REPLACE INTO users 
        (id, business_id, company_name, customer_id, owner_name, username, email, phone, password, industry, role, status, expiration_date)
      VALUES 
        (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Admin', 'Active', ?)
    ''', [
      businessId,
      companyName,
      customerId,
      customer['ownerName'] ?? 'Owner',
      customer['username'] ?? 'admin',
      customer['email'] ?? 'admin@iqpos.local',
      customer['phone'] ?? '',
      customer['passwordHash'] ?? customer['password'] ?? 'admin123',
      customer['industry'] ?? 'Restaurant',
      expDate,
    ]);

    await db.rawInsert(
      'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
      ['company_name', companyName],
    );
    await db.rawInsert(
      'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
      ['business_name', companyName],
    );

    await TerminalService.instance.ensurePrimaryTerminal(
      companyName: companyName,
      businessId: businessId,
    );

    final rows = await db.query('users', where: 'id = 1', limit: 1);
    return Map<String, dynamic>.from(rows.first);
  }

  /// Updates only the `expiration_date` field in SQLite user record without touching any other data.
  Future<void> updateUserExpirationInSqlite({
    required String customerId,
    required String newExpirationDate,
  }) async {
    final db = DatabaseService.instance.db;
    await db.update(
      'users',
      {'expiration_date': newExpirationDate, 'updated_at': DateTime.now().toIso8601String()},
      where: 'customer_id = ? OR id = 1',
      whereArgs: [customerId],
    );
    debugPrint('[AuthService] ✅ Updated user expiration in SQLite to $newExpirationDate');
  }

  // ── Login ─────────────────────────────────────────

  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    try {
      onProgress?.call('Checking local database...');

      // 1. Check local SQLite FIRST
      final localUser = await checkLocalUser(emailOrUsername);

      if (localUser != null) {
        // Local user exists in SQLite! Validate password locally.
        if (!validateLocalPassword(localUser, password)) {
          return {
            'success': false,
            'message': 'Invalid username or password.',
          };
        }

        // Check registration pending status
        if (localUser['status'] == 'Pending') {
          final customerId = (localUser['customer_id'] as String?) ?? 'C1001';
          final statusRes = await registrationStatus(customerId);
          if (statusRes['status'] != 'Accepted') {
            return {
              'success': false,
              'code': 'REGISTRATION_PENDING',
              'customer_id': customerId,
              'message': 'Your registration is awaiting admin approval.',
            };
          }
        }

        // Check account inactive status
        if (localUser['status'] == 'Inactive') {
          return {
            'success': false,
            'message': 'Account is inactive. Please contact administrator.',
          };
        }

        // Check local expiration date in SQLite (Zero network calls if valid)
        final expInfo = checkExpiration(localUser);
        if (expInfo['isExpired'] == true) {
          final customerId = (localUser['customer_id'] as String?) ?? 'C1001';
          final expStr = expInfo['expirationDate'] ?? 'expired date';

          // Return LICENSE_EXPIRED without deleting any local SQLite data
          return {
            'success': false,
            'code': 'LICENSE_EXPIRED',
            'customer_id': customerId,
            'expiration_date': expStr,
            'renewal_token': customerId,
            'can_renew': true,
            'message': 'User login expired on $expStr. Please renew your account.',
          };
        }

        // Valid local SQLite login -> Complete session (Zero network calls)
        return await _createLocalSession(localUser);
      }

      // 2. User data does NOT exist in SQLite -> Check Firestore (First-Time Login)
      onProgress?.call('Checking remote server...');

      final remoteCustomer = await FirestoreLicenseService.instance.searchCustomerInFirestore(emailOrUsername);

      if (remoteCustomer == null) {
        // User not found in SQLite and not found in Firestore -> Registration required
        return {
          'success': false,
          'code': 'REGISTRATION_REQUIRED',
          'message': 'No user account found. Registration is required.',
        };
      }

      // User found in Firestore! Validate password hash
      final hashedInput = FirestoreLicenseService.instance.hashPassword(password);
      final storedHash = remoteCustomer['passwordHash'] as String?;
      if (storedHash != null && storedHash.isNotEmpty && storedHash != hashedInput && storedHash != password) {
        return {
          'success': false,
          'message': 'Invalid username or password.',
        };
      }

      // Save user & expiration into SQLite for future logins
      final syncedUser = await syncUserToSqlite(remoteCustomer);

      // Check expiration of synced user
      final expInfo = checkExpiration(syncedUser);
      if (expInfo['isExpired'] == true) {
        final customerId = (syncedUser['customer_id'] as String?) ?? 'C1001';
        final expStr = expInfo['expirationDate'] ?? 'expired date';
        return {
          'success': false,
          'code': 'LICENSE_EXPIRED',
          'customer_id': customerId,
          'expiration_date': expStr,
          'renewal_token': customerId,
          'can_renew': true,
          'message': 'User login expired on $expStr. Please renew your account.',
        };
      }

      // Login success -> Future logins will hit SQLite step 1 (0 Firebase calls)
      return await _createLocalSession(syncedUser);
    } catch (e) {
      debugPrint('[AuthService] Login error: $e');
      return {
        'success': false,
        'message': 'Login error: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _createLocalSession(Map<String, dynamic> userRow) async {
    final userMap = {
      'id': userRow['id'],
      'business_id': userRow['business_id'] ?? '100',
      'customer_id': userRow['customer_id'] ?? '',
      'company_name': userRow['company_name'] ?? 'IQ Restaurant',
      'owner_name': userRow['owner_name'] ?? '',
      'username': userRow['username'],
      'email': userRow['email'],
      'phone': userRow['phone'] ?? '',
      'industry': userRow['industry'] ?? '',
      'role': userRow['role'] ?? 'Admin',
      'status': userRow['status'] ?? 'Active',
      'expiration_date': userRow['expiration_date'],
    };

    final user = UserModel.fromJson(userMap);
    final sessionToken = 'offline_token_${userRow['id']}_${DateTime.now().millisecondsSinceEpoch}';

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefToken, sessionToken);
    await prefs.setString(AppConstants.prefUser, user.toJsonString());

    final compName = (userRow['company_name'] as String?)?.trim();
    if (compName != null && compName.isNotEmpty) {
      final primaryTerm = await TerminalService.instance.ensurePrimaryTerminal(
        companyName: compName,
        businessId: userRow['business_id']?.toString(),
      );
      if (TerminalService.instance.current == null) {
        await TerminalService.instance.selectTerminal(primaryTerm);
      }
    }

    debugPrint('[AuthService] ✅ SQLite-first login successful for user ${user.username}');

    return {
      'success': true,
      'message': 'Login successful.',
      'token': sessionToken,
      'user': userMap,
    };
  }

  // ── Session helpers ───────────────────────────────
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.prefToken);
  }

  Future<UserModel?> getStoredUser() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(AppConstants.prefUser);
    if (json == null) return null;
    return UserModel.fromJsonString(json);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefToken);
    await prefs.remove(AppConstants.prefUser);
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}
