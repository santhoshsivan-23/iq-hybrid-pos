import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';
import 'firebase_service.dart';
import 'iq_vision_service.dart';

/// Service layer for all authentication-related operations,
/// supporting both Cloud Firebase and fallback Node.js REST API.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  // ── Register ──────────────────────────────────────
  /// Sends a registration request.
  /// Registration files a customer record for admin approval.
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _registerFirebase(
        companyName: companyName,
        ownerName: ownerName,
        username: username,
        email: email,
        phone: phone,
        password: password,
        confirmPassword: confirmPassword,
        industry: industry,
      );
    }
    return _registerHttp(
      companyName: companyName,
      ownerName: ownerName,
      username: username,
      email: email,
      phone: phone,
      password: password,
      confirmPassword: confirmPassword,
      industry: industry,
    );
  }

  Future<Map<String, dynamic>> _registerFirebase({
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
      final firestore = PosFirebaseService.instance.firestore;
      final auth = PosFirebaseService.instance.auth;

      // 1. Generate unique customer ID (e.g. C1000 - C9999) verified against iq-vision
      final customerId = await IqVisionService.instance.generateCustomerId();
      final businessId = customerId.replaceAll(RegExp(r'\D'), '');

      // 2. Create Firebase Auth user
      UserCredential? credential;
      try {
        credential = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
      } on FirebaseAuthException catch (authErr) {
        if (authErr.code == 'email-already-in-use') {
          return {
            'success': false,
            'message': 'An account with this email already exists.',
          };
        }
        if (authErr.code == 'configuration-not-found' ||
            (authErr.message?.contains('CONFIGURATION_NOT_FOUND') ?? false)) {
          return {
            'success': false,
            'message':
                'Email/Password sign-in is not enabled in the Firebase Console. Please go to Firebase Console > Authentication > Sign-in method and enable Email/Password.',
          };
        }
        return {
          'success': false,
          'message': authErr.message ?? 'Registration failed. Please try again.',
        };
      }

      final uid = credential.user?.uid ?? customerId;

      // 3. Write directly into IQ-Vision's pos_customers collection (Super-Admin licensing)
      await IqVisionService.instance.createRegistration(
        customerId: customerId,
        businessName: companyName,
        ownerName: ownerName,
        username: username,
        email: email,
        phone: phone,
        industry: industry,
      );

      // 4. Also mirror customer record into store's Firestore pos_customers for offline licensing
      await firestore.collection('pos_customers').doc(customerId).set({
        'customerId': customerId,
        'businessId': businessId,
        'businessName': companyName,
        'companyName': companyName,
        'ownerName': ownerName,
        'username': username,
        'email': email,
        'phone': phone,
        'industry': industry,
        'status': 'Pending',
        'renewalStatus': 'None',
        'expirationDate': null,
        'uid': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // 5. Also record user profile in Firestore
      await firestore.collection('users').doc(uid).set({
        'id': DateTime.now().millisecondsSinceEpoch % 100000,
        'businessId': businessId,
        'customerId': customerId,
        'companyName': companyName,
        'ownerName': ownerName,
        'username': username,
        'email': email,
        'phone': phone,
        'industry': industry,
        'role': 'Admin',
        'status': 'Pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Sign out immediately so pending accounts cannot access protected POS resources
      await auth.signOut();

      return {
        'success': true,
        'customer_id': customerId,
        'message': 'Registration submitted successfully. Waiting for administrator approval.',
      };
    } catch (e) {
      debugPrint('AuthService Firebase register error: $e');
      return {
        'success': false,
        'message': 'Unable to complete registration: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _registerHttp({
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

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Licensing ─────────────────────────────────────
  /// Asks an administrator to extend this business's license.
  Future<Map<String, dynamic>> renewLicense({
    required String renewalToken,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final firestore = PosFirebaseService.instance.firestore;

        // Find customer doc by customerId or uid
        DocumentReference? targetDoc;
        final directSnap = await firestore.collection('pos_customers').doc(renewalToken).get();
        if (directSnap.exists) {
          targetDoc = directSnap.reference;
        } else {
          final querySnap = await firestore
              .collection('pos_customers')
              .where('uid', isEqualTo: renewalToken)
              .limit(1)
              .get();
          if (querySnap.docs.isNotEmpty) {
            targetDoc = querySnap.docs.first.reference;
          }
        }

        if (targetDoc != null) {
          await targetDoc.update({
            'renewalStatus': 'Pending',
            'renewalRequested': true,
            'renewalRequestedAt': FieldValue.serverTimestamp(),
          });

          // Forward renewal request directly to iq-vision
          final docId = targetDoc.id;
          final customerId = docId.startsWith('C') ? docId : renewalToken;
          await IqVisionService.instance.requestLicenseRenewal(customerId);

          return {
            'success': true,
            'message': 'Renewal request filed successfully.',
          };
        }
        return {
          'success': false,
          'message': 'License record not found for renewal.',
        };
      } catch (e) {
        return {
          'success': false,
          'message': 'Unable to file renewal request: $e',
        };
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.renewLicenseEndpoint}');
      final response = await http
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'renewal_token': renewalToken}),
          )
          .timeout(const Duration(seconds: 20));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to reach the licensing service. Please try again.',
      };
    }
  }

  /// Current state of a submitted registration, by customer ID.
  Future<Map<String, dynamic>> registrationStatus(String customerId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        // Query IQ-Vision directly for authoritative license status
        final iqStatus = await IqVisionService.instance.getRegistrationStatus(customerId);
        if (iqStatus != null) {
          // Sync accepted status into store's local Firestore
          if (iqStatus['status'] == 'Accepted') {
            try {
              await PosFirebaseService.instance.firestore
                  .collection('pos_customers')
                  .doc(customerId)
                  .update({
                'status': 'Accepted',
                'expirationDate': iqStatus['expiration_date'],
                'updatedAt': FieldValue.serverTimestamp(),
              });
            } catch (_) {}
          }
          return {
            'success': true,
            'registration': iqStatus,
          };
        }

        final snap = await PosFirebaseService.instance.firestore
            .collection('pos_customers')
            .doc(customerId)
            .get();

        if (snap.exists) {
          final data = snap.data() ?? {};
          return {
            'success': true,
            'registration': {
              'status': data['status']?.toString() ?? 'Pending',
              'expiration_date': data['expirationDate']?.toString(),
              'renewal_status': data['renewalStatus']?.toString() ?? 'None',
            },
          };
        }
        return {
          'success': false,
          'message': 'Registration record not found.',
        };
      } catch (e) {
        return {
          'success': false,
          'message': 'Unable to check status: $e',
        };
      }
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}${AppConstants.registrationEndpoint}/$customerId',
      );
      final response = await http
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 20));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to reach the licensing service. Please try again.',
      };
    }
  }

  // ── Login ─────────────────────────────────────────
  /// Authenticates with credentials and persists the session.
  Future<Map<String, dynamic>> login({
    required String emailOrUsername,
    required String password,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _loginFirebase(emailOrUsername: emailOrUsername, password: password);
    }
    return _loginHttp(emailOrUsername: emailOrUsername, password: password);
  }

  Future<Map<String, dynamic>> _loginFirebase({
    required String emailOrUsername,
    required String password,
  }) async {
    try {
      final auth = PosFirebaseService.instance.auth;
      final firestore = PosFirebaseService.instance.firestore;

      // 1. Resolve email address if username was entered
      String resolvedEmail = emailOrUsername.trim();
      if (!resolvedEmail.contains('@')) {
        final userQuery = await firestore
            .collection('users')
            .where('username', isEqualTo: resolvedEmail)
            .limit(1)
            .get();

        if (userQuery.docs.isNotEmpty) {
          resolvedEmail = userQuery.docs.first.data()['email']?.toString() ?? resolvedEmail;
        } else {
          final custQuery = await firestore
              .collection('pos_customers')
              .where('username', isEqualTo: resolvedEmail)
              .limit(1)
              .get();
          if (custQuery.docs.isNotEmpty) {
            resolvedEmail = custQuery.docs.first.data()['email']?.toString() ?? resolvedEmail;
          }
        }
      }

      // 2. Authenticate with Firebase Auth
      UserCredential userCred;
      try {
        userCred = await auth.signInWithEmailAndPassword(
          email: resolvedEmail,
          password: password,
        );
      } on FirebaseAuthException catch (authErr) {
        if (authErr.code == 'configuration-not-found' ||
            (authErr.message?.contains('CONFIGURATION_NOT_FOUND') ?? false)) {
          return {
            'success': false,
            'message':
                'Email/Password sign-in is not enabled in the Firebase Console. Please go to Firebase Console > Authentication > Sign-in method and enable Email/Password.',
          };
        }
        if (authErr.code == 'user-not-found' ||
            authErr.code == 'wrong-password' ||
            authErr.code == 'invalid-credential') {
          return {
            'success': false,
            'message': 'Invalid username/email or password.',
          };
        }
        if (authErr.code == 'user-disabled') {
          return {
            'success': false,
            'message': 'This account has been disabled. Please contact support.',
          };
        }
        return {
          'success': false,
          'message': authErr.message ?? 'Authentication failed.',
        };
      }

      final user = userCred.user;
      if (user == null) {
        return {'success': false, 'message': 'Authentication failed.'};
      }

      // 3. Fetch user profile from Firestore
      Map<String, dynamic> userData = {};
      final userDoc = await firestore.collection('users').doc(user.uid).get();
      if (userDoc.exists) {
        userData = userDoc.data() ?? {};
      }

      final customerId = userData['customerId']?.toString() ??
          userData['customer_id']?.toString() ??
          '';

      // 4. Validate licensing & approval status from pos_customers
      String? expirationDate;
      int? licenseDaysRemaining;

      if (customerId.isNotEmpty) {
        final custDoc = await firestore.collection('pos_customers').doc(customerId).get();
        if (custDoc.exists) {
          final cData = custDoc.data() ?? {};
          var status = cData['status']?.toString() ?? 'Pending';
          expirationDate = cData['expirationDate']?.toString();

          // If pending, check IQ-Vision directly for immediate admin approval
          if (status == 'Pending') {
            try {
              final iqLive = await IqVisionService.instance.getRegistrationStatus(customerId);
              if (iqLive != null && iqLive['status'] != null) {
                status = iqLive['status'];
                if (status == 'Accepted') {
                  expirationDate = iqLive['expiration_date']?.toString();
                  await firestore.collection('pos_customers').doc(customerId).update({
                    'status': 'Accepted',
                    'expirationDate': expirationDate,
                    'updatedAt': FieldValue.serverTimestamp(),
                  });
                }
              }
            } catch (_) {}
          }

          if (status == 'Pending') {
            await auth.signOut();
            return {
              'success': false,
              'code': 'REGISTRATION_PENDING',
              'customer_id': customerId,
              'message': 'Your registration is awaiting administrator approval.',
            };
          }

          if (status == 'Rejected') {
            await auth.signOut();
            return {
              'success': false,
              'code': 'REGISTRATION_REJECTED',
              'customer_id': customerId,
              'message': 'Your registration request was rejected.',
            };
          }

          expirationDate = cData['expirationDate']?.toString();
          if (expirationDate != null && expirationDate.isNotEmpty) {
            try {
              final exp = DateTime.parse(expirationDate);
              final now = DateTime.now();
              licenseDaysRemaining = exp.difference(DateTime(now.year, now.month, now.day)).inDays;
              if (licenseDaysRemaining < 0) {
                await auth.signOut();
                return {
                  'success': false,
                  'code': 'LICENSE_EXPIRED',
                  'customer_id': customerId,
                  'renewal_token': user.uid,
                  'message': 'Your software license expired on $expirationDate.',
                };
              }
            } catch (_) {}
          }
        }
      }

      // 5. Construct token and UserModel
      final token = await user.getIdToken() ?? user.uid;
      final rawId = userData['id'];
      final numericId = rawId is int
          ? rawId
          : (int.tryParse(rawId?.toString() ?? '') ?? (user.uid.hashCode.abs() % 100000));

      final businessId = userData['businessId']?.toString() ??
          userData['business_id']?.toString() ??
          (customerId.isNotEmpty ? customerId.replaceAll(RegExp(r'\D'), '') : '100');

      final userModel = UserModel(
        id: numericId,
        businessId: businessId.isEmpty ? '100' : businessId,
        customerId: customerId,
        companyName: userData['companyName']?.toString() ?? userData['company_name']?.toString() ?? '',
        ownerName: userData['ownerName']?.toString() ?? userData['owner_name']?.toString() ?? '',
        username: userData['username']?.toString() ?? resolvedEmail.split('@').first,
        email: user.email ?? resolvedEmail,
        phone: userData['phone']?.toString() ?? '',
        industry: userData['industry']?.toString() ?? '',
        role: userData['role']?.toString() ?? 'Admin',
        status: 'Active',
        createdAt: userData['createdAt']?.toString(),
        expirationDate: expirationDate,
        licenseDaysRemaining: licenseDaysRemaining,
      );

      // 6. Persist session to SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefToken, token);
      await prefs.setString(AppConstants.prefUser, userModel.toJsonString());

      return {
        'success': true,
        'token': token,
        'user': userModel.toJson(),
      };
    } catch (e) {
      debugPrint('AuthService Firebase login error: $e');
      return {
        'success': false,
        'message': 'Unable to sign in: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _loginHttp({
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
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to connect to the server. Please try again.',
      };
    }
  }

  // ── Session helpers ───────────────────────────────
  /// Returns the stored session token, or null if not logged in.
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        await PosFirebaseService.instance.auth.signOut();
      } catch (_) {}
    }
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
