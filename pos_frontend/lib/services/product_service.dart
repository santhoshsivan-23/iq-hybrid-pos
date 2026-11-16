import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/product_model.dart';

class ProductService {
  ProductService._();
  static final ProductService instance = ProductService._();

  /// Overridable for tests; defaults to a plain client.
  ///
  /// Every request goes through this, writes included. Add and update used the
  /// top-level `http` functions instead, which left the two calls that can be
  /// *rejected* by the server — a duplicate SKU is the live example — as the
  /// only ones no test could reach.
  @visibleForTesting
  http.Client client = http.Client();

  // ── Get Products ──
  ///
  /// [updatedSince] asks the server for only the products changed since a given
  /// moment — the delta sync the local catalogue is built to use. The endpoint
  /// does not honour it yet and ignores the extra parameter, so nothing passes
  /// it: `ProductRepository.deltaSyncEnabled` is the one switch that turns the
  /// whole path on, once the backend answers it.
  Future<Map<String, dynamic>> getProducts({
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String categoryId = '',
    DateTime? updatedSince,
  }) async {
    try {
      final since = updatedSince == null
          ? ''
          : '&updated_since=${Uri.encodeComponent(updatedSince.toUtc().toIso8601String())}';
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products?page=$page&limit=$limit&search=${Uri.encodeComponent(search)}&status=$status&category_id=$categoryId$since',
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

  // ── Get Category-Filtered Products (Dedicated Category-Wise Filter API) ──
  Future<Map<String, dynamic>> getCategoryFilteredProducts({
    String categoryId = 'all',
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String productType = '',
  }) async {
    try {
      final catParam = categoryId.isEmpty ? 'all' : Uri.encodeComponent(categoryId);
      final searchParam = search.isEmpty ? '' : '&search=${Uri.encodeComponent(search)}';
      final statusParam = status.isEmpty ? '' : '&status=${Uri.encodeComponent(status)}';
      final typeParam = productType.isEmpty ? '' : '&product_type=${Uri.encodeComponent(productType)}';

      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/category-products?category_id=$catParam&page=$page&limit=$limit$searchParam$statusParam$typeParam',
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
          'selected_category': body['selected_category'],
          'products': products,
          'pagination': body['pagination'] ?? {},
          'categories': body['categories'] ?? [],
          'stats': stats,
        };
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load category products',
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
    int? stock,
    bool trackStock = false,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products');
      final response = await client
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
              'track_stock': trackStock,
              if (trackStock && stock != null) 'stock': stock,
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
    int? stock,
    bool trackStock = false,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/$id');
      final response = await client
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
              'track_stock': trackStock,
              if (trackStock && stock != null) 'stock': stock,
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
  /// Flips a product between In Stock and Out of Stock.
  ///
  /// A dedicated endpoint rather than a full update: the Inventory list toggles
  /// this inline, and resending the whole product to change one flag would let
  /// a stale row overwrite someone else's concurrent edit.
  Future<Map<String, dynamic>> updateStockStatus({
    required int id,
    required bool outOfStock,
  }) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/products/$id/stock-status');
      final response = await client
          .patch(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'stock_status': outOfStock ? 'OutOfStock' : 'InStock',
            }),
          )
          .timeout(const Duration(seconds: 15));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Could not reach the server to update availability.',
      };
    }
  }

  /// Adjust stock count directly (Restock, manual count change, adjustment, or toggle tracking).
  Future<Map<String, dynamic>> adjustStock({
    required int id,
    int? adjustment,
    int? newStock,
    bool? trackStock,
    String? notes,
  }) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/products/$id/adjust-stock');
      final response = await client
          .patch(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              if (adjustment != null) 'adjustment': adjustment,
              if (newStock != null) 'new_stock': newStock,
              if (trackStock != null) 'track_stock': trackStock,
              if (notes != null) 'notes': notes,
            }),
          )
          .timeout(const Duration(seconds: 15));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Could not reach the server to adjust stock: $e',
      };
    }
  }

  Future<Map<String, dynamic>> deleteProduct(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/$id');
      final response = await client.delete(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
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
