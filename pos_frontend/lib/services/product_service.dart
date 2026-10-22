import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/product_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

class ProductService {
  ProductService._();
  static final ProductService instance = ProductService._();

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  Future<String> _resolveBusinessId() async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  CollectionReference<Map<String, dynamic>> _productsRef(String businessId) {
    final bid = businessId.isEmpty ? '100' : businessId;
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(bid)
        .collection('products');
  }

  CollectionReference<Map<String, dynamic>> _categoriesRef(String businessId) {
    final bid = businessId.isEmpty ? '100' : businessId;
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(bid)
        .collection('categories');
  }

  // ── Get Products ──
  Future<Map<String, dynamic>> getProducts({
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String categoryId = '',
    DateTime? updatedSince,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getProductsFirebase(
        page: page,
        limit: limit,
        search: search,
        status: status,
        categoryId: categoryId,
        updatedSince: updatedSince,
      );
    }
    return _getProductsHttp(
      page: page,
      limit: limit,
      search: search,
      status: status,
      categoryId: categoryId,
      updatedSince: updatedSince,
    );
  }

  Future<Map<String, dynamic>> _getProductsFirebase({
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String categoryId = '',
    DateTime? updatedSince,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final querySnapshot = await _productsRef(businessId).get();

      // Fetch category lookup map for business to backfill any missing category names
      final catIdToName = <int, String>{};
      final catDocIdToName = <String, String>{};
      final catDocIdToId = <String, int>{};
      final catNameToId = <String, int>{};

      try {
        final catSnapshot = await _categoriesRef(businessId).get();
        for (final doc in catSnapshot.docs) {
          final data = doc.data();
          final rawId = data['id'] ?? int.tryParse(doc.id);
          final catName = (data['name'] ?? data['category_name'])?.toString()?.trim();
          final parsedId = rawId is int ? rawId : (int.tryParse(doc.id) ?? (doc.id.hashCode.abs() % 1000000));

          if (catName != null && catName.isNotEmpty) {
            if (rawId is int) catIdToName[rawId] = catName;
            catDocIdToName[doc.id] = catName;
            catDocIdToId[doc.id] = parsedId;
            catNameToId[catName.toLowerCase()] = parsedId;
          }
        }
      } catch (_) {}

      final allProducts = querySnapshot.docs.map((doc) {
        final data = doc.data();
        final rawCatId = data['category_id'] ?? data['categoryId'];
        int? parsedCatId = rawCatId is int
            ? rawCatId
            : (rawCatId != null ? int.tryParse(rawCatId.toString()) : null);
        final rawCatName = (data['category_name'] ?? data['categoryName']) as String?;

        if (parsedCatId == null && rawCatId != null) {
          parsedCatId = catDocIdToId[rawCatId.toString()];
        }

        var resolvedCatName = (rawCatName != null && rawCatName.trim().isNotEmpty)
            ? rawCatName.trim()
            : (parsedCatId != null ? catIdToName[parsedCatId] : null);

        if (resolvedCatName == null && rawCatId != null) {
          resolvedCatName = catDocIdToName[rawCatId.toString()];
        }

        if (parsedCatId == null && resolvedCatName != null) {
          parsedCatId = catNameToId[resolvedCatName.toLowerCase()];
        }

        return ProductModel.fromJson({
          ...data,
          'id': data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
          'category_id': parsedCatId,
          'categoryId': parsedCatId,
          'category_name': ?resolvedCatName,
          'categoryName': ?resolvedCatName,
        });
      }).toList();

      // Compute inventory statistics across all business products
      final categoriesSet = allProducts
          .map((p) => p.categoryId)
          .where((id) => id != null)
          .toSet();
      final stats = InventoryStats(
        totalProducts: allProducts.length,
        totalCategories: categoriesSet.length,
        activeItems: allProducts.where((p) => p.isActive).length,
      );

      // Filtering
      var filtered = allProducts;

      if (updatedSince != null) {
        filtered = filtered.where((p) {
          if (p.updatedAt == null) return true;
          try {
            final dt = DateTime.parse(p.updatedAt!);
            return dt.isAfter(updatedSince);
          } catch (_) {
            return true;
          }
        }).toList();
      }

      if (status.trim().isNotEmpty) {
        final st = status.trim().toLowerCase();
        filtered = filtered.where((p) => p.status.toLowerCase() == st).toList();
      }

      if (categoryId.trim().isNotEmpty && categoryId.trim() != 'all') {
        final catId = int.tryParse(categoryId.trim());
        if (catId != null) {
          filtered = filtered.where((p) => p.categoryId == catId).toList();
        }
      }

      if (search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        filtered = filtered.where((p) {
          final matchName = p.name.toLowerCase().contains(q);
          final matchSku = p.sku?.toLowerCase().contains(q) ?? false;
          final matchBrand = p.brand?.toLowerCase().contains(q) ?? false;
          final matchBarcode = p.barcode?.toLowerCase().contains(q) ?? false;
          return matchName || matchSku || matchBrand || matchBarcode;
        }).toList();
      }

      // Sort by id descending or name
      filtered.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      final total = filtered.length;
      final totalPages = limit > 0 ? (total / limit).ceil() : 1;

      List<ProductModel> pagedProducts = filtered;
      if (limit > 0) {
        final startIndex = max(0, (page - 1) * limit);
        if (startIndex >= total) {
          pagedProducts = [];
        } else {
          final endIndex = min(total, startIndex + limit);
          pagedProducts = filtered.sublist(startIndex, endIndex);
        }
      }

      return {
        'success': true,
        'products': pagedProducts,
        'pagination': {
          'page': page,
          'limit': limit,
          'total': total,
          'totalPages': totalPages,
        },
        'stats': stats,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error loading products from Firestore: $e',
        'products': <ProductModel>[],
        'stats': InventoryStats(),
      };
    }
  }

  Future<Map<String, dynamic>> _getProductsHttp({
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

  // ── Get Category-Filtered Products ──
  Future<Map<String, dynamic>> getCategoryFilteredProducts({
    String categoryId = 'all',
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String productType = '',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getCategoryFilteredProductsFirebase(
        categoryId: categoryId,
        page: page,
        limit: limit,
        search: search,
        status: status,
        productType: productType,
      );
    }
    return _getCategoryFilteredProductsHttp(
      categoryId: categoryId,
      page: page,
      limit: limit,
      search: search,
      status: status,
      productType: productType,
    );
  }

  Future<Map<String, dynamic>> _getCategoryFilteredProductsFirebase({
    String categoryId = 'all',
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String productType = '',
  }) async {
    final res = await _getProductsFirebase(
      page: page,
      limit: limit,
      search: search,
      status: status,
      categoryId: categoryId,
    );

    if (res['success'] == true) {
      var prods = (res['products'] as List<ProductModel>?) ?? [];
      if (productType.trim().isNotEmpty) {
        prods = prods.where((p) => p.productType == productType.trim()).toList();
      }
      return {
        'success': true,
        'selected_category': categoryId,
        'products': prods,
        'pagination': res['pagination'],
        'categories': [],
        'stats': res['stats'],
      };
    }
    return res;
  }

  Future<Map<String, dynamic>> _getCategoryFilteredProductsHttp({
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
    String? categoryName,
    String? sku,
    String? brand,
    required double price,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _addProductFirebase(
        name: name,
        subtitle: subtitle,
        categoryId: categoryId,
        categoryName: categoryName,
        sku: sku,
        brand: brand,
        price: price,
        status: status,
        imageUrl: imageUrl,
        productType: productType,
        modifiers: modifiers,
        comboItemIds: comboItemIds,
      );
    }
    return _addProductHttp(
      name: name,
      subtitle: subtitle,
      categoryId: categoryId,
      categoryName: categoryName,
      sku: sku,
      brand: brand,
      price: price,
      status: status,
      imageUrl: imageUrl,
      productType: productType,
      modifiers: modifiers,
      comboItemIds: comboItemIds,
    );
  }

  Future<Map<String, dynamic>> _addProductFirebase({
    required String name,
    String? subtitle,
    int? categoryId,
    String? categoryName,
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
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final id = now.millisecondsSinceEpoch % 1000000;

      String? resolvedCatName = categoryName;
      if ((resolvedCatName == null || resolvedCatName.trim().isEmpty) && categoryId != null) {
        try {
          final catDoc = await _categoriesRef(businessId).doc(categoryId.toString()).get();
          if (catDoc.exists) {
            resolvedCatName = catDoc.data()?['name']?.toString();
          }
          if (resolvedCatName == null || resolvedCatName.trim().isEmpty) {
            final query = await _categoriesRef(businessId).where('id', isEqualTo: categoryId).limit(1).get();
            if (query.docs.isNotEmpty) {
              resolvedCatName = query.docs.first.data()['name']?.toString();
            }
          }
        } catch (_) {}
      }

      final productData = {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'category_id': categoryId,
        'category_name': ?resolvedCatName,
        'categoryName': ?resolvedCatName,
        'sku': sku,
        'brand': brand,
        'price': price,
        'status': status,
        'stock_status': 'InStock',
        'image_url': imageUrl,
        'product_type': productType,
        'modifiers': ?modifiers,
        'combo_item_ids': ?comboItemIds,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await _productsRef(businessId).doc(id.toString()).set(productData);

      return {
        'success': true,
        'message': 'Product created successfully.',
        'product': productData,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error creating product in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _addProductHttp({
    required String name,
    String? subtitle,
    int? categoryId,
    String? categoryName,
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
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'subtitle': subtitle,
              'category_id': categoryId,
              'category_name': ?categoryName,
              'sku': sku,
              'brand': brand,
              'price': price,
              'status': status,
              'image_url': imageUrl,
              'product_type': productType,
              'modifiers': ?modifiers,
              'combo_item_ids': ?comboItemIds,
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
    String? categoryName,
    String? sku,
    String? brand,
    required double price,
    String status = 'Active',
    String? imageUrl,
    String productType = 'normal',
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateProductFirebase(
        id: id,
        name: name,
        subtitle: subtitle,
        categoryId: categoryId,
        categoryName: categoryName,
        sku: sku,
        brand: brand,
        price: price,
        status: status,
        imageUrl: imageUrl,
        productType: productType,
        modifiers: modifiers,
        comboItemIds: comboItemIds,
      );
    }
    return _updateProductHttp(
      id: id,
      name: name,
      subtitle: subtitle,
      categoryId: categoryId,
      categoryName: categoryName,
      sku: sku,
      brand: brand,
      price: price,
      status: status,
      imageUrl: imageUrl,
      productType: productType,
      modifiers: modifiers,
      comboItemIds: comboItemIds,
    );
  }

  Future<Map<String, dynamic>> _updateProductFirebase({
    required int id,
    required String name,
    String? subtitle,
    int? categoryId,
    String? categoryName,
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
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();

      String? resolvedCatName = categoryName;
      if ((resolvedCatName == null || resolvedCatName.trim().isEmpty) && categoryId != null) {
        try {
          final catDoc = await _categoriesRef(businessId).doc(categoryId.toString()).get();
          if (catDoc.exists) {
            resolvedCatName = catDoc.data()?['name']?.toString();
          }
          if (resolvedCatName == null || resolvedCatName.trim().isEmpty) {
            final query = await _categoriesRef(businessId).where('id', isEqualTo: categoryId).limit(1).get();
            if (query.docs.isNotEmpty) {
              resolvedCatName = query.docs.first.data()['name']?.toString();
            }
          }
        } catch (_) {}
      }

      final updateData = {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'category_id': categoryId,
        'category_name': ?resolvedCatName,
        'categoryName': ?resolvedCatName,
        'sku': sku,
        'brand': brand,
        'price': price,
        'status': status,
        'image_url': imageUrl,
        'product_type': productType,
        'modifiers': ?modifiers,
        'combo_item_ids': ?comboItemIds,
        'updated_at': now.toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await _productsRef(businessId).doc(id.toString()).set(
        updateData,
        SetOptions(merge: true),
      );

      return {
        'success': true,
        'message': 'Product updated successfully.',
        'product': updateData,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating product in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _updateProductHttp({
    required int id,
    required String name,
    String? subtitle,
    int? categoryId,
    String? categoryName,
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
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'subtitle': subtitle,
              'category_id': categoryId,
              'category_name': ?categoryName,
              'sku': sku,
              'brand': brand,
              'price': price,
              'status': status,
              'image_url': imageUrl,
              'product_type': productType,
              'modifiers': ?modifiers,
              'combo_item_ids': ?comboItemIds,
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

  // ── Stock Status ──
  Future<Map<String, dynamic>> updateStockStatus({
    required int id,
    required bool outOfStock,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateStockStatusFirebase(id: id, outOfStock: outOfStock);
    }
    return _updateStockStatusHttp(id: id, outOfStock: outOfStock);
  }

  Future<Map<String, dynamic>> _updateStockStatusFirebase({
    required int id,
    required bool outOfStock,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final statusVal = outOfStock ? 'OutOfStock' : 'InStock';

      await _productsRef(businessId).doc(id.toString()).set({
        'stock_status': statusVal,
        'stockStatus': statusVal,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return {
        'success': true,
        'message': 'Stock status updated successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Could not update stock status in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _updateStockStatusHttp({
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

  // ── Delete Product ──
  Future<Map<String, dynamic>> deleteProduct(int id) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _deleteProductFirebase(id);
    }
    return _deleteProductHttp(id);
  }

  Future<Map<String, dynamic>> _deleteProductFirebase(int id) async {
    try {
      final businessId = await _resolveBusinessId();
      await _productsRef(businessId).doc(id.toString()).delete();

      return {
        'success': true,
        'message': 'Product deleted successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error deleting product from Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _deleteProductHttp(int id) async {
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

  // ── Real-Time Stream ──
  Stream<List<ProductModel>> streamProducts() async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      yield* _productsRef(businessId).snapshots().map((snapshot) {
        final list = snapshot.docs.map((doc) {
          final data = doc.data();
          return ProductModel.fromJson({
            ...data,
            'id': data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
          });
        }).toList();
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return list;
      });
    }
  }
}

