import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/category_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

class CategoryService {
  CategoryService._();
  static final CategoryService instance = CategoryService._();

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

  CollectionReference<Map<String, dynamic>> _categoriesRef(String businessId) {
    final bid = businessId.isEmpty ? '100' : businessId;
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(bid)
        .collection('categories');
  }

  // ── Get Categories (Paginated, 40 per page default) ──
  Future<Map<String, dynamic>> getCategories({
    int page = 1,
    int limit = 40,
    String search = '',
    bool all = false,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getCategoriesFirebase(
        page: page,
        limit: limit,
        search: search,
        all: all,
      );
    }
    return _getCategoriesHttp(
      page: page,
      limit: limit,
      search: search,
      all: all,
    );
  }

  Future<Map<String, dynamic>> _getCategoriesFirebase({
    int page = 1,
    int limit = 40,
    String search = '',
    bool all = false,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final querySnapshot = await _categoriesRef(businessId).get();

      List<CategoryModel> categories = querySnapshot.docs
          .map((doc) => CategoryModel.fromJson({
                ...doc.data(),
                'id': doc.data()['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
              }))
          .toList();

      // Search filter
      if (search.trim().isNotEmpty) {
        final query = search.trim().toLowerCase();
        categories = categories
            .where((cat) =>
                cat.name.toLowerCase().contains(query) ||
                (cat.description?.toLowerCase().contains(query) ?? false))
            .toList();
      }

      // Sort alphabetically by name
      categories.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      final total = categories.length;
      final totalPages = limit > 0 ? (total / limit).ceil() : 1;

      List<CategoryModel> pagedCategories = categories;
      if (!all && limit > 0) {
        final startIndex = max(0, (page - 1) * limit);
        if (startIndex >= total) {
          pagedCategories = [];
        } else {
          final endIndex = min(total, startIndex + limit);
          pagedCategories = categories.sublist(startIndex, endIndex);
        }
      }

      return {
        'success': true,
        'categories': pagedCategories,
        'pagination': {
          'page': page,
          'limit': limit,
          'total': total,
          'totalPages': totalPages,
        },
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error retrieving categories from Firestore: $e',
        'categories': <CategoryModel>[],
      };
    }
  }

  Future<Map<String, dynamic>> _getCategoriesHttp({
    int page = 1,
    int limit = 40,
    String search = '',
    bool all = false,
  }) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/categories?page=$page&limit=$limit&search=${Uri.encodeComponent(search)}&all=$all',
      );

      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['categories'] as List<dynamic>? ?? [];
        final categories =
            rawList.map((item) => CategoryModel.fromJson(item as Map<String, dynamic>)).toList();

        return {
          'success': true,
          'categories': categories,
          'pagination': body['pagination'] ?? {},
        };
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load categories',
          'categories': <CategoryModel>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'categories': <CategoryModel>[],
      };
    }
  }

  // ── Add Category ──
  Future<Map<String, dynamic>> addCategory({
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _addCategoryFirebase(
        name: name,
        description: description,
        status: status,
      );
    }
    return _addCategoryHttp(
      name: name,
      description: description,
      status: status,
    );
  }

  Future<Map<String, dynamic>> _addCategoryFirebase({
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final id = now.millisecondsSinceEpoch % 1000000;

      final category = CategoryModel(
        id: id,
        name: name,
        description: description,
        status: status,
        createdAt: now.toIso8601String(),
        updatedAt: now.toIso8601String(),
      );

      await _categoriesRef(businessId).doc(id.toString()).set({
        ...category.toJson(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return {
        'success': true,
        'message': 'Category created successfully.',
        'category': category.toJson(),
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error creating category in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _addCategoryHttp({
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/categories');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'description': description,
              'status': status,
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

  // ── Update Category ──
  Future<Map<String, dynamic>> updateCategory({
    required int id,
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateCategoryFirebase(
        id: id,
        name: name,
        description: description,
        status: status,
      );
    }
    return _updateCategoryHttp(
      id: id,
      name: name,
      description: description,
      status: status,
    );
  }

  Future<Map<String, dynamic>> _updateCategoryFirebase({
    required int id,
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      await _categoriesRef(businessId).doc(id.toString()).set({
        'id': id,
        'name': name,
        'description': description,
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return {
        'success': true,
        'message': 'Category updated successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating category in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _updateCategoryHttp({
    required int id,
    required String name,
    String? description,
    String status = 'Active',
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/categories/$id');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'name': name,
              'description': description,
              'status': status,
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

  // ── Delete Category ──
  Future<Map<String, dynamic>> deleteCategory(int id) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _deleteCategoryFirebase(id);
    }
    return _deleteCategoryHttp(id);
  }

  Future<Map<String, dynamic>> _deleteCategoryFirebase(int id) async {
    try {
      final businessId = await _resolveBusinessId();
      await _categoriesRef(businessId).doc(id.toString()).delete();

      return {
        'success': true,
        'message': 'Category deleted successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error deleting category in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _deleteCategoryHttp(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/categories/$id');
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
  Stream<List<CategoryModel>> streamCategories() async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      yield* _categoriesRef(businessId).snapshots().map((snapshot) {
        final list = snapshot.docs.map((doc) {
          final data = doc.data();
          return CategoryModel.fromJson({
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

