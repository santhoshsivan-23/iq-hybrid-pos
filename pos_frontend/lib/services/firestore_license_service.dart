import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

/// Direct client for Firebase Firestore REST API for POS licensing.
///
/// Talks directly to Cloud Firestore collection `pos_customers` under project `iq-vision`.
/// Does not require any Node.js backend proxy.
class FirestoreLicenseService {
  FirestoreLicenseService._();
  static final FirestoreLicenseService instance = FirestoreLicenseService._();

  static const String projectId = 'iq-vision';
  static const String apiKey = 'AIzaSyCKks71niB_rF5-ntSc2SDlhyQnmpfJJt4';
  static const String databaseId = '(default)';
  static const String customersCollection = 'pos_customers';

  static const String _baseUrl = 'https://firestore.googleapis.com/v1';

  http.Client client = http.Client();

  String _documentsUrl({String pathSuffix = '', Map<String, String>? queryParams}) {
    final uri = Uri.parse(
      '$_baseUrl/projects/$projectId/databases/$databaseId/documents/$customersCollection$pathSuffix',
    );
    final params = Map<String, String>.from(queryParams ?? {});
    params['key'] = apiKey;
    return uri.replace(queryParameters: params).toString();
  }

  // ── Value Encoding / Decoding Helpers ─────────────────────────

  Map<String, dynamic> _encodeFields(Map<String, dynamic> data) {
    final fields = <String, dynamic>{};
    for (final entry in data.entries) {
      fields[entry.key] = _encodeValue(entry.value);
    }
    return fields;
  }

  Map<String, dynamic> _encodeValue(dynamic value) {
    if (value == null) return {'nullValue': null};
    if (value is bool) return {'booleanValue': value};
    if (value is int) return {'integerValue': value.toString()};
    if (value is double) return {'doubleValue': value};
    if (value is DateTime) return {'timestampValue': value.toUtc().toIso8601String()};
    if (value is String) return {'stringValue': value};
    if (value is List) {
      return {
        'arrayValue': {
          'values': value.map((v) => _encodeValue(v)).toList(),
        }
      };
    }
    if (value is Map<String, dynamic>) {
      return {
        'mapValue': {
          'fields': _encodeFields(value),
        }
      };
    }
    return {'stringValue': value.toString()};
  }

  dynamic _decodeValue(dynamic fieldVal) {
    if (fieldVal == null || fieldVal is! Map) return null;
    if (fieldVal.containsKey('stringValue')) return fieldVal['stringValue'];
    if (fieldVal.containsKey('booleanValue')) return fieldVal['booleanValue'];
    if (fieldVal.containsKey('integerValue')) return int.tryParse(fieldVal['integerValue'].toString());
    if (fieldVal.containsKey('doubleValue')) return fieldVal['doubleValue'];
    if (fieldVal.containsKey('timestampValue')) return fieldVal['timestampValue'];
    if (fieldVal.containsKey('nullValue')) return null;
    if (fieldVal.containsKey('arrayValue')) {
      final values = (fieldVal['arrayValue']?['values'] as List?) ?? [];
      return values.map((v) => _decodeValue(v)).toList();
    }
    if (fieldVal.containsKey('mapValue')) {
      final mapFields = (fieldVal['mapValue']?['fields'] as Map<String, dynamic>?) ?? {};
      return _decodeFields(mapFields);
    }
    return null;
  }

  Map<String, dynamic> _decodeFields(Map<String, dynamic> fields) {
    final result = <String, dynamic>{};
    for (final entry in fields.entries) {
      result[entry.key] = _decodeValue(entry.value);
    }
    return result;
  }

  Map<String, dynamic>? _docToRecord(Map<String, dynamic>? doc) {
    if (doc == null || !doc.containsKey('fields')) return null;
    final name = doc['name'] as String? ?? '';
    final id = name.split('/').last;
    final fields = _decodeFields(doc['fields'] as Map<String, dynamic>? ?? {});
    fields['id'] = id;
    return fields;
  }

  // ── Customer ID Generation ───────────────────────────────────

  /// Generates a random C#### customer identifier.
  String generateCandidateCustomerId() {
    final rand = Random();
    final num = 1000 + rand.nextInt(9000);
    return 'C$num';
  }

  /// Hashes a password with SHA-256 for Firestore storage.
  String hashPassword(String password) {
    return sha256.convert(utf8.encode(password.trim())).toString();
  }

  // ── Firestore API Methods ────────────────────────────────────

  /// Fetches a customer document by customerId (e.g. "C1024").
  Future<Map<String, dynamic>?> getCustomerRecord(String customerId) async {
    try {
      final url = _documentsUrl(pathSuffix: '/$customerId');
      final res = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return _docToRecord(body);
      }
      return null;
    } catch (e) {
      debugPrint('[FirestoreLicenseService] getCustomerRecord error: $e');
      return null;
    }
  }

  /// Searches Cloud Firestore `pos_customers` for a matching user record by customerId, username, or email.
  Future<Map<String, dynamic>?> searchCustomerInFirestore(String emailOrUsername) async {
    final term = emailOrUsername.trim().toLowerCase();
    if (term.isEmpty) return null;

    try {
      if (RegExp(r'^C\d+$', caseSensitive: false).hasMatch(term)) {
        final directRecord = await getCustomerRecord(term.toUpperCase());
        if (directRecord != null) return directRecord;
      }

      final url = '$_baseUrl/projects/$projectId/databases/$databaseId/documents:runQuery?key=$apiKey';

      final queryPayload = {
        'structuredQuery': {
          'from': [{'collectionId': customersCollection}],
          'where': {
            'compositeFilter': {
              'op': 'OR',
              'filters': [
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'username'},
                    'op': 'EQUAL',
                    'value': {'stringValue': term},
                  }
                },
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'email'},
                    'op': 'EQUAL',
                    'value': {'stringValue': term},
                  }
                },
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'customerId'},
                    'op': 'EQUAL',
                    'value': {'stringValue': term.toUpperCase()},
                  }
                },
              ],
            },
          },
          'limit': 1,
        },
      };

      final res = await client.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(queryPayload),
      ).timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final doc = item['document'] as Map<String, dynamic>?;
              if (doc != null) {
                final rec = _docToRecord(doc);
                if (rec != null) return rec;
              }
            }
          }
        }
      }

      final listUrl = _documentsUrl();
      final listRes = await client.get(Uri.parse(listUrl)).timeout(const Duration(seconds: 12));
      if (listRes.statusCode == 200) {
        final decoded = jsonDecode(listRes.body);
        if (decoded is Map<String, dynamic>) {
          final docs = decoded['documents'] as List<dynamic>? ?? [];
          for (final d in docs) {
            if (d is Map<String, dynamic>) {
              final rec = _docToRecord(d);
              if (rec != null) {
                final u = (rec['username'] as String?)?.toLowerCase();
                final e = (rec['email'] as String?)?.toLowerCase();
                final c = (rec['customerId'] as String?)?.toLowerCase();
                if (u == term || e == term || c == term) {
                  return rec;
                }
              }
            }
          }
        }
      }

      return null;
    } catch (e) {
      debugPrint('[FirestoreLicenseService] searchCustomerInFirestore error: $e');
      return null;
    }
  }

  /// Creates a new business registration document in Firestore `pos_customers`.
  Future<Map<String, dynamic>> createRegistration({
    required String companyName,
    required String ownerName,
    required String username,
    required String email,
    required String phone,
    required String password,
    required String industry,
  }) async {
    try {
      // Find an unused customerId
      String? customerId;
      for (int i = 0; i < 10; i++) {
        final candidate = generateCandidateCustomerId();
        final existing = await getCustomerRecord(candidate);
        if (existing == null) {
          customerId = candidate;
          break;
        }
      }

      customerId ??= 'C${1000 + Random().nextInt(9000)}';

      final url = _documentsUrl(queryParams: {'documentId': customerId});

      final payload = {
        'fields': _encodeFields({
          'customerId': customerId,
          'businessName': companyName.trim(),
          'ownerName': ownerName.trim(),
          'username': username.trim(),
          'email': email.trim().toLowerCase(),
          'phone': phone.trim(),
          'industry': industry.trim(),
          'passwordHash': hashPassword(password),
          'status': 'Pending', // Pending -> Accepted / Rejected
          'expirationDate': null,
          'renewalRequested': false,
          'renewalStatus': 'None', // None, Pending, Approved, Rejected
          'registeredAt': DateTime.now().toUtc(),
          'updatedAt': DateTime.now().toUtc(),
        }),
      };

      final res = await client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 201) {
        return {
          'success': true,
          'message': 'Registration submitted successfully. Waiting for admin approval.',
          'customer_id': customerId,
        };
      } else {
        final err = jsonDecode(res.body);
        return {
          'success': false,
          'message': err['error']?['message'] ?? 'Failed to submit registration.',
        };
      }
    } catch (e) {
      debugPrint('[FirestoreLicenseService] createRegistration error: $e');
      return {
        'success': false,
        'message': 'Unable to connect to licensing server: $e',
      };
    }
  }

  /// Checks approval status of a customer ID from Firestore.
  Future<Map<String, dynamic>> checkRegistrationStatus(String customerId) async {
    try {
      final record = await getCustomerRecord(customerId);
      if (record == null) {
        return {
          'success': false,
          'message': 'Customer ID not found in licensing registry.',
        };
      }

      final status = (record['status'] as String?) ?? 'Pending';
      final expirationDate = record['expirationDate'] as String?;

      return {
        'success': true,
        'status': status,
        'expiration_date': expirationDate,
        'customer': record,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error checking registration status: $e',
      };
    }
  }

  /// Submits a license renewal request directly to Firestore.
  Future<Map<String, dynamic>> requestRenewal(String customerId) async {
    try {
      final url =
          '$_baseUrl/projects/$projectId/databases/$databaseId/documents/$customersCollection/$customerId'
          '?updateMask.fieldPaths=renewalRequested&updateMask.fieldPaths=renewalStatus&updateMask.fieldPaths=updatedAt&key=$apiKey';

      final payload = {
        'fields': _encodeFields({
          'renewalRequested': true,
          'renewalStatus': 'Pending',
          'updatedAt': DateTime.now().toUtc(),
        }),
      };

      final res = await client
          .patch(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        return {
          'success': true,
          'message': 'Renewal request submitted to administrator.',
        };
      }

      return {
        'success': false,
        'message': 'Failed to submit renewal request.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to contact licensing server: $e',
      };
    }
  }
}
