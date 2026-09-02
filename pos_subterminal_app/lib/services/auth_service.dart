import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/models.dart';
import 'sync/local_sync_client.dart';
import 'sync/udp_discovery_client.dart';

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

      var rows = await db.query(
        'users',
        where: 'LOWER(email) = ? OR LOWER(username) = ?',
        whereArgs: [term, term],
        limit: 1,
      );

      bool localMatched = false;
      if (rows.isNotEmpty) {
        final storedPass = rows.first['password'] as String;
        if (storedPass == password) {
          localMatched = true;
        }
      }

      // If user not found in local SQLite (e.g. fresh device or after Device 1 deleted),
      // probe active POS nodes on the local network (such as Device 2).
      if (!localMatched) {
        debugPrint('[AuthService Subterminal] User "$emailOrUsername" not found locally or password mismatch. Probing network POS nodes...');
        final nodes = await UdpDiscoveryClient.instance.discoverAllServers();

        for (final node in nodes) {
          try {
            final probeUri = Uri.parse('http://${node.ip}:${node.port}/api/auth/probe');
            final response = await http.post(
              probeUri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'identifier': emailOrUsername,
                'password': password,
              }),
            ).timeout(const Duration(seconds: 3));

            if (response.statusCode == 200) {
              final json = jsonDecode(response.body) as Map<String, dynamic>;
              if (json['success'] == true && json['user'] != null) {
                final uData = json['user'] as Map<String, dynamic>;
                
                // Upsert user into local SQLite so future offline logins succeed
                await db.insert('users', {
                  'id': uData['id'] ?? 1,
                  'business_id': uData['business_id'] ?? '100',
                  'company_name': uData['company_name'] ?? 'IQ Restaurant',
                  'customer_id': uData['customer_id'] ?? 'C1001',
                  'owner_name': uData['owner_name'] ?? 'Owner',
                  'username': uData['username'] ?? emailOrUsername,
                  'email': uData['email'] ?? emailOrUsername,
                  'phone': uData['phone'] ?? '',
                  'password': password,
                  'industry': 'Restaurant',
                  'role': uData['role'] ?? 'Admin',
                  'status': uData['status'] ?? 'Active',
                  'expiration_date': uData['expiration_date'] ?? '2099-12-31',
                }, conflictAlgorithm: ConflictAlgorithm.replace);

                // Set Primary Server address to the discovered active node
                await LocalSyncClient.instance.setServerAddress(node.ip, port: node.port);

                rows = await db.query(
                  'users',
                  where: 'LOWER(email) = ? OR LOWER(username) = ?',
                  whereArgs: [term, term],
                  limit: 1,
                );
                if (rows.isNotEmpty) {
                  localMatched = true;
                  debugPrint('[AuthService Subterminal] ✅ Successfully authenticated via active POS node ${node.ip}:${node.port}');
                  break;
                }
              }
            }
          } catch (err) {
            debugPrint('[AuthService Subterminal] Probe error on node ${node.ip}: $err');
          }
        }
      }

      if (rows.isEmpty || !localMatched) {
        return {
          'success': false,
          'message': 'Incorrect username or password.',
        };
      }

      final userRow = rows.first;
      final user = UserModel.fromJson(userRow);
      final fakeToken = 'offline-jwt-${DateTime.now().millisecondsSinceEpoch}';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefToken, fakeToken);
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      // Trigger immediate full sync from active server
      LocalSyncClient.instance.syncNow();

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
