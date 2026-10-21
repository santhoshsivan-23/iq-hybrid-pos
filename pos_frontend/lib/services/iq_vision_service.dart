import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'firebase_service.dart';

/// Direct service for communicating with the IQ-Vision licensing platform.
/// Uses secondary FirebaseApp ('iq-vision') when available, with an automatic
/// direct Google Cloud Firestore REST API fallback (100% serverless, 0 Node.js backend).
class IqVisionService {
  IqVisionService._();
  static final IqVisionService instance = IqVisionService._();

  static const String _projectId = 'iq-vision';
  static const String _apiKey = 'AIzaSyCKks71niB_rF5-ntSc2SDlhyQnmpfJJt4';
  static const String _collection = 'pos_customers';
  static const String _restBase = 'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/$_collection';

  /// Mints an unused C#### Customer ID verified directly against iq-vision.
  Future<String> generateCustomerId() async {
    final rnd = Random();
    for (int attempt = 0; attempt < 20; attempt++) {
      final candidate = 'C${1000 + rnd.nextInt(9000)}';
      final exists = await documentExists(candidate);
      if (!exists) {
        return candidate;
      }
    }
    return 'C${1000 + (DateTime.now().millisecondsSinceEpoch % 9000)}';
  }

  /// Checks if a customer ID document exists in iq-vision pos_customers.
  Future<bool> documentExists(String customerId) async {
    // 1. Try via secondary Firestore SDK app
    final firestore = PosFirebaseService.instance.iqVisionFirestore;
    if (firestore != null) {
      try {
        final doc = await firestore.collection(_collection).doc(customerId).get();
        return doc.exists;
      } catch (e) {
        debugPrint('IqVisionService SDK exists check fallback: $e');
      }
    }

    // 2. Direct Firestore REST API fallback
    try {
      final uri = Uri.parse('$_restBase/$customerId?key=$_apiKey');
      final resp = await http.get(uri).timeout(const Duration(seconds: 10));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Writes a new registration document directly into iq-vision pos_customers.
  Future<bool> createRegistration({
    required String customerId,
    required String businessName,
    required String ownerName,
    required String username,
    required String email,
    required String phone,
    required String industry,
    String? passwordHash,
  }) async {
    final businessId = customerId.replaceAll(RegExp(r'\D'), '');
    final nowIso = DateTime.now().toUtc().toISOString();

    // 1. Try via secondary Firestore SDK app
    final firestore = PosFirebaseService.instance.iqVisionFirestore;
    if (firestore != null) {
      try {
        await firestore.collection(_collection).doc(customerId).set({
          'customerId': customerId,
          'businessId': businessId,
          'businessName': businessName,
          'companyName': businessName,
          'ownerName': ownerName,
          'username': username,
          'email': email,
          'phone': phone,
          'industry': industry,
          'passwordHash': passwordHash ?? '',
          'status': 'Pending',
          'expirationDate': null,
          'renewalRequested': false,
          'renewalStatus': 'None',
          'renewalRequestedAt': null,
          'provisioned': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        debugPrint('IqVisionService: Registration successfully written to iq-vision via SDK');
        return true;
      } catch (e) {
        debugPrint('IqVisionService SDK create fallback: $e');
      }
    }

    // 2. Direct Firestore REST API fallback
    try {
      final uri = Uri.parse('$_restBase/$customerId?key=$_apiKey');
      final payload = {
        'fields': {
          'customerId': {'stringValue': customerId},
          'businessId': {'stringValue': businessId},
          'businessName': {'stringValue': businessName},
          'companyName': {'stringValue': businessName},
          'ownerName': {'stringValue': ownerName},
          'username': {'stringValue': username},
          'email': {'stringValue': email},
          'phone': {'stringValue': phone},
          'industry': {'stringValue': industry},
          'passwordHash': {'stringValue': passwordHash ?? ''},
          'status': {'stringValue': 'Pending'},
          'renewalRequested': {'booleanValue': false},
          'renewalStatus': {'stringValue': 'None'},
          'provisioned': {'booleanValue': false},
          'createdAt': {'timestampValue': nowIso},
          'updatedAt': {'timestampValue': nowIso},
        }
      };

      final resp = await http.patch(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        debugPrint('IqVisionService: Registration successfully written to iq-vision via REST API');
        return true;
      }
      debugPrint('IqVisionService REST API status error: ${resp.statusCode} - ${resp.body}');
      return false;
    } catch (e) {
      debugPrint('IqVisionService REST API error: $e');
      return false;
    }
  }

  /// Reads the current registration and license status for a customer ID from iq-vision.
  Future<Map<String, dynamic>?> getRegistrationStatus(String customerId) async {
    // 1. Try via secondary Firestore SDK app
    final firestore = PosFirebaseService.instance.iqVisionFirestore;
    if (firestore != null) {
      try {
        final doc = await firestore.collection(_collection).doc(customerId).get();
        if (doc.exists) {
          final data = doc.data() ?? {};
          return {
            'status': data['status']?.toString() ?? 'Pending',
            'expiration_date': data['expirationDate']?.toString(),
            'renewal_status': data['renewalStatus']?.toString() ?? 'None',
            'business_name': data['businessName']?.toString() ?? data['companyName']?.toString(),
            'owner_name': data['ownerName']?.toString(),
            'email': data['email']?.toString(),
            'phone': data['phone']?.toString(),
          };
        }
      } catch (e) {
        debugPrint('IqVisionService SDK status fallback: $e');
      }
    }

    // 2. Direct Firestore REST API fallback
    try {
      final uri = Uri.parse('$_restBase/$customerId?key=$_apiKey');
      final resp = await http.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final json = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawFields = (json['fields'] as Map<String, dynamic>?) ?? {};
        final decoded = _decodeRestFields(rawFields);
        return {
          'status': decoded['status']?.toString() ?? 'Pending',
          'expiration_date': decoded['expirationDate']?.toString(),
          'renewal_status': decoded['renewalStatus']?.toString() ?? 'None',
          'business_name': decoded['businessName']?.toString() ?? decoded['companyName']?.toString(),
          'owner_name': decoded['ownerName']?.toString(),
          'email': decoded['email']?.toString(),
          'phone': decoded['phone']?.toString(),
        };
      }
    } catch (e) {
      debugPrint('IqVisionService REST read error: $e');
    }
    return null;
  }

  /// Submits a license renewal request directly to iq-vision.
  Future<bool> requestLicenseRenewal(String customerId) async {
    final nowIso = DateTime.now().toUtc().toISOString();

    // 1. Try via secondary Firestore SDK app
    final firestore = PosFirebaseService.instance.iqVisionFirestore;
    if (firestore != null) {
      try {
        await firestore.collection(_collection).doc(customerId).update({
          'renewalStatus': 'Pending',
          'renewalRequested': true,
          'renewalRequestedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return true;
      } catch (e) {
        debugPrint('IqVisionService SDK renewal fallback: $e');
      }
    }

    // 2. Direct Firestore REST API fallback
    try {
      final uri = Uri.parse('$_restBase/$customerId?updateMask.fieldPaths=renewalStatus&updateMask.fieldPaths=renewalRequested&updateMask.fieldPaths=renewalRequestedAt&updateMask.fieldPaths=updatedAt&key=$_apiKey');
      final payload = {
        'fields': {
          'renewalStatus': {'stringValue': 'Pending'},
          'renewalRequested': {'booleanValue': true},
          'renewalRequestedAt': {'timestampValue': nowIso},
          'updatedAt': {'timestampValue': nowIso},
        }
      };

      final resp = await http.patch(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      return resp.statusCode == 200;
    } catch (e) {
      debugPrint('IqVisionService renewal REST error: $e');
      return false;
    }
  }

  static Map<String, dynamic> _decodeRestFields(Map<String, dynamic> fields) {
    final map = <String, dynamic>{};
    for (final entry in fields.entries) {
      final v = entry.value;
      if (v is Map) {
        if (v.containsKey('stringValue')) {
          map[entry.key] = v['stringValue'];
        } else if (v.containsKey('booleanValue')) {
          map[entry.key] = v['booleanValue'];
        } else if (v.containsKey('integerValue')) {
          map[entry.key] = v['integerValue'];
        } else if (v.containsKey('timestampValue')) {
          map[entry.key] = v['timestampValue'];
        } else if (v.containsKey('nullValue')) {
          map[entry.key] = null;
        }
      }
    }
    return map;
  }
}

extension _IsoString on DateTime {
  String toISOString() => toUtc().toIso8601String();
}
