import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/product_model.dart';

class ProductService {
  ProductService._();
  static final ProductService instance = ProductService._();

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  // ── Get Products ──
  Future<Map<String, dynamic>> getProducts({
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String categoryId = '',
  }) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products?page=$page&limit=$limit&search=${Uri.encodeComponent(search)}&status=$status&category_id=$categoryId',
      );

      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['products'] as List<dynamic>? ?? [];
        final products =
            rawList.map((item) => ProductModel.fromJson(item as Map<String, dynamic>)).toList();

        final statsJson = body['stats'] as Map<String, dynamic>?;
        final stats = statsJson != null ? InventoryStats.fromJson(statsJson) : InventoryStats();

        return {
          'success': true,
          'products': products,
          'pagination': body['pagination'] ?? {},
          'stats': stats,
        };
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load products',
          'products': <ProductModel>[],
          'stats': InventoryStats(),
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'products': <ProductModel>[],
        'stats': InventoryStats(),
      };
    }
  }

  // ── Add Product ──
  Future<Map<String, dynamic>> addProduct({
    required String name,
    String? subtitle,
    int? categoryId,
    String? sku,
    String? brand,
    required double price,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products');
      final response = await http
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'subtitle': subtitle,
              'category_id': categoryId,
              'sku': sku,
              'brand': brand,
              'price': price,
              'status': status,
              'image_url': imageUrl,
              'product_type': productType,
              if (modifiers != null) 'modifiers': modifiers,
              if (comboItemIds != null) 'combo_item_ids': comboItemIds,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Update Product ──
  Future<Map<String, dynamic>> updateProduct({
    required int id,
    required String name,
    String? subtitle,
    int? categoryId,
    String? sku,
    String? brand,
    required double price,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/$id');
      final response = await http
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'subtitle': subtitle,
              'category_id': categoryId,
              'sku': sku,
              'brand': brand,
              'price': price,
              'status': status,
              'image_url': imageUrl,
              'product_type': productType,
              if (modifiers != null) 'modifiers': modifiers,
              if (comboItemIds != null) 'combo_item_ids': comboItemIds,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Delete Product ──
  Future<Map<String, dynamic>> deleteProduct(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/$id');
      final response = await http.delete(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }
}
