import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import 'auth_service.dart';

/// Service to handle POS customer lookups and quick-add customer registration.
class CustomerService {
  CustomerService._();
  static final CustomerService instance = CustomerService._();

  http.Client client = http.Client();

  Future<Map<String, String>> _headers({bool isJson = false}) async {
    return await AuthService.instance.getAuthHeaders(isJson: isJson);
  }

  /// Fast lookup of customer by phone number using backend index.
  /// Returns a map with { 'success': bool, 'found': bool, 'customer': { 'name': ..., 'phone': ... } }
  Future<Map<String, dynamic>> lookupCustomer(String phone) async {
    final cleanPhone = phone.trim();
    if (cleanPhone.isEmpty) {
      return {'success': false, 'found': false, 'message': 'Phone number is required.'};
    }
    try {
      final bizId = await AuthService.instance.getBusinessId();
      final uri = Uri.parse('${AppConstants.baseUrl}/api/customer/lookup')
          .replace(queryParameters: {
            'phone': cleanPhone,
            if (bizId != null && bizId.isNotEmpty) 'business_id': bizId,
          });
      final res = await client.get(uri, headers: await _headers()).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body;
      }
      return {'success': false, 'found': false, 'message': 'Lookup failed (${res.statusCode}).'};
    } catch (e) {
      return {'success': false, 'found': false, 'message': 'Network error: $e'};
    }
  }

  /// Quick add or register a customer from POS.
  Future<Map<String, dynamic>> addCustomer({required String name, required String phone}) async {
    final cleanPhone = phone.trim();
    final cleanName = name.trim();
    if (cleanPhone.isEmpty) {
      return {'success': false, 'message': 'Phone number is required.'};
    }
    try {
      final bizId = await AuthService.instance.getBusinessId();
      final uri = Uri.parse('${AppConstants.baseUrl}/api/customer/add');
      final res = await client
          .post(
            uri,
            headers: await _headers(isJson: true),
            body: jsonEncode({
              if (bizId != null && bizId.isNotEmpty) 'business_id': bizId,
              'name': cleanName.isEmpty ? 'Customer' : cleanName,
              'phone': cleanPhone,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Top up customer credits
  Future<Map<String, dynamic>> topupCredits({
    required int customerId,
    required double amount,
    required String paymentMethod,
  }) async {
    try {
      final bizId = await AuthService.instance.getBusinessId();
      final uri = Uri.parse('${AppConstants.baseUrl}/api/customer/credits/topup');
      final res = await client
          .post(
            uri,
            headers: await _headers(isJson: true),
            body: jsonEncode({
              if (bizId != null && bizId.isNotEmpty) 'business_id': bizId,
              'customer_id': customerId,
              'amount': amount,
              'payment_method': paymentMethod,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Get credit top-up transactions for a customer
  Future<Map<String, dynamic>> getCreditTransactions(int customerId) async {
    try {
      final bizId = await AuthService.instance.getBusinessId();
      final q = (bizId != null && bizId.isNotEmpty) ? '?business_id=${Uri.encodeComponent(bizId)}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/customer/credits/transactions/$customerId$q');
      final res = await client.get(uri, headers: await _headers()).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body;
      }
      return {'success': false, 'message': 'Failed to fetch credit transactions (${res.statusCode}).'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }
}
