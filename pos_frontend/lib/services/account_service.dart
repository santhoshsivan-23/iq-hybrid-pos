import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

/// Service layer for the signed-in user's own account.
///
/// Supports both Cloud Firebase (Firestore & Firebase Auth) and
/// legacy Node.js REST API with offline caching support.
class AccountService {
  AccountService._();
  static final AccountService instance = AccountService._();

  static const Duration _timeout = Duration(seconds: 15);

  /// HTTP client used for every call. Swappable so widget tests can serve
  /// canned payloads without a running backend.
  @visibleForTesting
  http.Client client = http.Client();

  Future<Map<String, String>> _headers() async {
    final token = await AuthService.instance.getToken();
    return {
      ...AppConstants.jsonHeaders,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Mirrors the freshly saved account into local storage so the header,
  /// sidebar and any later cold start read the updated details.
  Future<void> _cacheUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefUser, user.toJsonString());
  }

  /// Wraps a response body into the `{success, message, user?}` shape the
  /// screens consume, caching the user on success.
  Future<Map<String, dynamic>> _handleUserResponse(http.Response response) async {
    final body = jsonDecode(response.body) as Map<String, dynamic>;

    if (body['success'] == true && body['user'] != null) {
      final user = UserModel.fromJson(body['user'] as Map<String, dynamic>);
      await _cacheUser(user);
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getAccountFirebase();
    }
    return _getAccountHttp();
  }

  Future<Map<String, dynamic>> _getAccountFirebase() async {
    try {
      final auth = PosFirebaseService.instance.auth;
      final firestore = PosFirebaseService.instance.firestore;
      final currentUser = auth.currentUser;

      final cached = await AuthService.instance.getStoredUser();

      if (currentUser == null) {
        if (cached != null) {
          return {
            'success': true,
            'message': 'Showing saved details.',
            'user': cached,
            'offline': true,
          };
        }
        return {
          'success': false,
          'message': 'No authenticated user session found.',
        };
      }

      final doc = await firestore.collection('users').doc(currentUser.uid).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final rawId = data['id'];
        final numericId = rawId is int
            ? rawId
            : (int.tryParse(rawId?.toString() ?? '') ?? (currentUser.uid.hashCode.abs() % 100000));

        final customerId = data['customerId']?.toString() ??
            data['customer_id']?.toString() ??
            cached?.customerId ??
            '';

        final businessId = data['businessId']?.toString() ??
            data['business_id']?.toString() ??
            cached?.businessId ??
            (customerId.isNotEmpty ? customerId.replaceAll(RegExp(r'\D'), '') : '100');

        final user = UserModel(
          id: numericId,
          businessId: businessId.isEmpty ? '100' : businessId,
          customerId: customerId,
          companyName: data['companyName']?.toString() ?? data['company_name']?.toString() ?? cached?.companyName ?? '',
          ownerName: data['ownerName']?.toString() ?? data['owner_name']?.toString() ?? cached?.ownerName ?? '',
          username: data['username']?.toString() ?? cached?.username ?? (currentUser.email?.split('@').first ?? ''),
          email: currentUser.email ?? data['email']?.toString() ?? cached?.email ?? '',
          phone: data['phone']?.toString() ?? cached?.phone ?? '',
          industry: data['industry']?.toString() ?? cached?.industry ?? '',
          role: data['role']?.toString() ?? cached?.role ?? 'Admin',
          status: data['status']?.toString() ?? cached?.status ?? 'Active',
          createdAt: data['createdAt']?.toString() ?? cached?.createdAt,
          expirationDate: cached?.expirationDate,
          licenseDaysRemaining: cached?.licenseDaysRemaining,
        );

        await _cacheUser(user);
        return {
          'success': true,
          'message': 'Account retrieved successfully.',
          'user': user,
        };
      }

      // If document not found in Firestore, fallback to cached
      if (cached != null) {
        return {
          'success': true,
          'message': 'Showing saved details.',
          'user': cached,
        };
      }

      return {
        'success': false,
        'message': 'User profile not found.',
      };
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

  Future<Map<String, dynamic>> _getAccountHttp() async {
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateAccountFirebase(
        companyName: companyName,
        username: username,
        email: email,
        phone: phone,
        industry: industry,
      );
    }
    return _updateAccountHttp(
      companyName: companyName,
      username: username,
      email: email,
      phone: phone,
      industry: industry,
    );
  }

  Future<Map<String, dynamic>> _updateAccountFirebase({
    required String companyName,
    required String username,
    required String email,
    required String phone,
    required String industry,
  }) async {
    try {
      final auth = PosFirebaseService.instance.auth;
      final firestore = PosFirebaseService.instance.firestore;
      final currentUser = auth.currentUser;

      if (currentUser == null) {
        return {
          'success': false,
          'message': 'No authenticated user session found.',
        };
      }

      // Update Firestore users collection
      await firestore.collection('users').doc(currentUser.uid).set({
        'companyName': companyName,
        'company_name': companyName,
        'username': username,
        'email': email,
        'phone': phone,
        'industry': industry,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Also update pos_customers if customerId exists
      final cached = await AuthService.instance.getStoredUser();
      final customerId = cached?.customerId ?? '';
      if (customerId.isNotEmpty) {
        await firestore.collection('pos_customers').doc(customerId).set({
          'companyName': companyName,
          'businessName': companyName,
          'username': username,
          'email': email,
          'phone': phone,
          'industry': industry,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      final updatedUser = (cached ?? UserModel(
        id: currentUser.uid.hashCode.abs() % 100000,
        businessId: '100',
        customerId: customerId,
        username: username,
        email: email,
        role: 'Admin',
      )).copyWith(
        companyName: companyName,
        username: username,
        email: email,
        phone: phone,
        industry: industry,
      );

      await _cacheUser(updatedUser);

      return {
        'success': true,
        'message': 'Account updated successfully.',
        'user': updatedUser,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to update account: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _updateAccountHttp({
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
    if (newPassword != confirmPassword) {
      return {
        'success': false,
        'message': 'New password and confirmation do not match.',
      };
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _changePasswordFirebase(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    }
    return _changePasswordHttp(
      currentPassword: currentPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
  }

  Future<Map<String, dynamic>> _changePasswordFirebase({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final auth = PosFirebaseService.instance.auth;
      final currentUser = auth.currentUser;

      if (currentUser == null || currentUser.email == null) {
        return {
          'success': false,
          'message': 'No authenticated user session found.',
        };
      }

      // Re-authenticate with current credentials
      final cred = EmailAuthProvider.credential(
        email: currentUser.email!,
        password: currentPassword,
      );
      await currentUser.reauthenticateWithCredential(cred);

      // Update password
      await currentUser.updatePassword(newPassword);

      return {
        'success': true,
        'message': 'Password changed successfully.',
      };
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        return {
          'success': false,
          'message': 'Current password is incorrect.',
        };
      }
      if (e.code == 'weak-password') {
        return {
          'success': false,
          'message': 'The new password is too weak. Please use at least 6 characters.',
        };
      }
      return {
        'success': false,
        'message': e.message ?? 'Failed to change password.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to change password: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _changePasswordHttp({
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
