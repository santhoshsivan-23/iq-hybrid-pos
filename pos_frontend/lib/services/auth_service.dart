import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/user_model.dart';
import 'firestore_license_service.dart';
import 'sync/peer_mesh_sync_service.dart';
import 'sync/peer_sync_service.dart';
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

        // 3. Store registration locally in SQLite with status='Pending'
        await db.rawInsert('''
          INSERT OR REPLACE INTO users 
            (id, business_id, company_name, customer_id, owner_name, username, email, phone, password, industry, role, status, expiration_date)
          VALUES 
            (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Admin', 'Pending', NULL)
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

  // ── Login ─────────────────────────────────────────
  /// Authenticates credentials against local SQLite `users` table.
  /// If credentials are not found locally (e.g. on a new device), automatically
  /// discovers network peers, verifies credentials, and synchronizes the SQLite database.
  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final term = emailOrUsername.trim().toLowerCase();
      final hashedInput = FirestoreLicenseService.instance.hashPassword(password);

      onProgress?.call('Checking local database...');

      var rows = await db.query(
        'users',
        where: 'LOWER(username) = ? OR LOWER(email) = ?',
        whereArgs: [term, term],
        limit: 1,
      );

      bool localMatch = false;
      if (rows.isNotEmpty) {
        final storedPass = rows.first['password'] as String;
        if (storedPass == password || storedPass == hashedInput) {
          localMatch = true;
        }
      }

      // If credentials do not match local SQLite (e.g. new device or account on another till),
      // probe peer devices on local Wi-Fi / LAN to find the account and replicate the SQLite database.
      if (!localMatch) {
        debugPrint('[AuthService] Account "$emailOrUsername" not found locally or password mismatch. Probing network peers...');
        final syncRes = await PeerSyncService.instance.probeAndSyncFromNetwork(
          emailOrUsername: emailOrUsername,
          password: password,
          onProgress: onProgress,
        );

        if (syncRes['success'] == true) {
          debugPrint('[AuthService] ✅ Replicated SQLite database from peer ${syncRes['peer_ip']}. Authenticating local session...');
          rows = await db.query(
            'users',
            where: 'LOWER(username) = ? OR LOWER(email) = ?',
            whereArgs: [term, term],
            limit: 1,
          );
          if (rows.isNotEmpty) {
            final storedPass = rows.first['password'] as String;
            if (storedPass == password || storedPass == hashedInput) {
              localMatch = true;
            }
          }
        }
      }

      if (rows.isEmpty || !localMatch) {
        return {
          'success': false,
          'message': 'Invalid username or password.',
        };
      }

      final userRow = rows.first;

      // Check if registration is still Pending
      if (userRow['status'] == 'Pending') {
        final customerId = (userRow['customer_id'] as String?) ?? 'C1001';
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
      if (userRow['status'] == 'Inactive') {
        return {
          'success': false,
          'message': 'Account is inactive. Please contact administrator.',
        };
      }

      // Check license expiration date locally in SQLite (Zero network calls if valid)
      final expStr = userRow['expiration_date'] as String?;
      if (expStr != null && expStr.isNotEmpty) {
        final expDate = DateTime.tryParse(expStr);
        final now = DateTime.now();

        // Expired if current date is strictly after expiration date
        if (expDate != null && now.isAfter(expDate.add(const Duration(days: 1)))) {
          // Attempt renewal status check from Firestore ONLY when expired
          final customerId = userRow['customer_id'] as String? ?? 'C1001';
          final checkRes = await FirestoreLicenseService.instance.checkRegistrationStatus(customerId);
          if (checkRes['success'] == true && checkRes['status'] == 'Accepted') {
            final newExp = checkRes['expiration_date'] as String?;
            if (newExp != null) {
              final newExpDate = DateTime.tryParse(newExp);
              if (newExpDate != null && newExpDate.isAfter(now)) {
                await db.update('users', {'expiration_date': newExp}, where: 'id = ?', whereArgs: [userRow['id']]);
                debugPrint('[AuthService] License renewed in SQLite till $newExp');
              } else {
                return {
                  'success': false,
                  'message': 'Your POS license expired on $expStr.',
                  'code': 'LICENSE_EXPIRED',
                  'customer_id': customerId,
                  'renewal_token': customerId,
                };
              }
            }
          } else {
            return {
              'success': false,
              'message': 'Your POS license expired on $expStr.',
              'code': 'LICENSE_EXPIRED',
              'customer_id': customerId,
              'renewal_token': customerId,
            };
          }
        }
      }

      // Build User Model for session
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

      // Ensure Primary Terminal exists for user's company in SQLite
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

      // Trigger immediate peer mesh connection
      unawaited(PeerMeshSyncService.instance.connectToPeers());

      debugPrint('[AuthService] ✅ Fast offline login successful for user ${user.username}');

      return {
        'success': true,
        'message': 'Login successful.',
        'token': sessionToken,
        'user': userMap,
      };
    } catch (e) {
      debugPrint('[AuthService] Login error: $e');
      return {
        'success': false,
        'message': 'Login error: $e',
      };
    }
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
