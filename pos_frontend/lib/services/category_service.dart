import 'package:flutter/foundation.dart';
import '../data/database_service.dart';
import '../models/category_model.dart';
import 'sync/local_sync_server.dart';

class CategoryService {
  CategoryService._();
  static final CategoryService instance = CategoryService._();

  // ── Get Categories (Paginated / All from SQLite) ──
  Future<Map<String, dynamic>> getCategories({
    int page = 1,
    int limit = 40,
    String search = '',
    bool all = false,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (search.trim().isNotEmpty) {
        whereClauses.add('LOWER(name) LIKE ?');
        whereArgs.add('%${search.trim().toLowerCase()}%');
      }

      final whereStr = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;

      final countRes = await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM categories ${whereStr != null ? 'WHERE $whereStr' : ''}',
        whereArgs,
      );
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final offset = (page - 1) * limit;
      final rows = await db.query(
        'categories',
        where: whereStr,
        whereArgs: whereArgs,
        orderBy: 'id ASC',
        limit: all ? null : limit,
        offset: all ? null : offset,
      );

      final categories = rows.map((r) => CategoryModel.fromJson(r)).toList();
      final totalPages = (total / limit).ceil();

      return {
        'success': true,
        'categories': categories,
        'pagination': {
          'total': total,
          'page': page,
          'limit': limit,
          'totalPages': totalPages > 0 ? totalPages : 1,
        },
      };
    } catch (e) {
      debugPrint('[CategoryService] Error loading categories: $e');
      return {
        'success': false,
        'message': 'Error loading categories: $e',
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
    try {
      final db = DatabaseService.instance.db;

      // Check unique name
      final existing = await db.query('categories', where: 'LOWER(name) = ?', whereArgs: [name.trim().toLowerCase()]);
      if (existing.isNotEmpty) {
        return {
          'success': false,
          'message': 'Category name already exists.',
        };
      }

      final id = await db.insert('categories', {
        'name': name.trim(),
        'description': description?.trim(),
        'status': status,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      final category = CategoryModel(
        id: id,
        name: name.trim(),
        description: description?.trim(),
        status: status,
      );

      LocalSyncServer.instance.broadcastEvent('CATEGORY_CREATED', category.toJson());

      return {
        'success': true,
        'message': 'Category created successfully.',
        'category': category,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error creating category: $e',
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
    try {
      final db = DatabaseService.instance.db;

      await db.update(
        'categories',
        {
          'name': name.trim(),
          'description': description?.trim(),
          'status': status,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      final category = CategoryModel(
        id: id,
        name: name.trim(),
        description: description?.trim(),
        status: status,
      );

      LocalSyncServer.instance.broadcastEvent('CATEGORY_UPDATED', category.toJson());

      return {
        'success': true,
        'message': 'Category updated successfully.',
        'category': category,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating category: $e',
      };
    }
  }

  // ── Delete Category ──
  Future<Map<String, dynamic>> deleteCategory(int id) async {
    try {
      final db = DatabaseService.instance.db;
      await db.delete('categories', where: 'id = ?', whereArgs: [id]);
      LocalSyncServer.instance.broadcastEvent('CATEGORY_DELETED', {'id': id});

      return {
        'success': true,
        'message': 'Category deleted successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error deleting category: $e',
      };
    }
  }
}
