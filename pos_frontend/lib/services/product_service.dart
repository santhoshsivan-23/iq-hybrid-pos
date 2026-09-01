import 'package:flutter/foundation.dart';
import '../data/database_service.dart';
import '../models/product_model.dart';
import '../models/product_modifier_model.dart';
import 'sync/local_sync_server.dart';

class ProductService {
  ProductService._();
  static final ProductService instance = ProductService._();

  // ── Helper: Attach Modifiers & Combo items to Product ──
  Future<ProductModel> _hydrateProduct(Map<String, dynamic> row) async {
    final db = DatabaseService.instance.db;
    final prodId = row['id'] as int;

    final modRows = await db.query(
      'product_modifiers',
      where: 'product_id = ?',
      whereArgs: [prodId],
    );
    final modifiers = modRows.map((m) => ProductModifierModel.fromJson(m)).toList();

    final comboRows = await db.rawQuery('''
      SELECT p.*
      FROM combo_items ci
      JOIN products p ON ci.item_product_id = p.id
      WHERE ci.combo_id = ?
    ''', [prodId]);
    final comboItems = comboRows.map((c) => ProductModel.fromJson(c)).toList();

    return ProductModel.fromJson({
      ...row,
      'modifiers': modifiers.map((m) => m.toJson()).toList(),
      'combo_items': comboItems.map((c) => c.toJson()).toList(),
    });
  }

  // ── Get Products (Paginated) ──
  Future<Map<String, dynamic>> getProducts({
    int page = 1,
    int limit = 40,
    String search = '',
    String status = '',
    String categoryId = '',
    DateTime? updatedSince,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (search.trim().isNotEmpty) {
        whereClauses.add('(LOWER(name) LIKE ? OR LOWER(sku) LIKE ? OR LOWER(barcode) LIKE ?)');
        final term = '%${search.trim().toLowerCase()}%';
        whereArgs.addAll([term, term, term]);
      }
      if (status.trim().isNotEmpty && status != 'all') {
        whereClauses.add('status = ?');
        whereArgs.add(status.trim());
      }
      if (categoryId.trim().isNotEmpty && categoryId != 'all') {
        whereClauses.add('category_id = ?');
        whereArgs.add(int.tryParse(categoryId) ?? 0);
      }

      final whereStr = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;

      final countRes = await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM products ${whereStr != null ? 'WHERE $whereStr' : ''}',
        whereArgs,
      );
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final offset = (page - 1) * limit;
      final rows = await db.query(
        'products',
        where: whereStr,
        whereArgs: whereArgs,
        orderBy: 'id DESC',
        limit: limit,
        offset: offset,
      );

      final products = await Future.wait(rows.map((r) => _hydrateProduct(r)));

      // Stats
      final totalAll = (await db.rawQuery('SELECT COUNT(*) as cnt FROM products')).first['cnt'] as int? ?? 0;
      final totalCats = (await db.rawQuery('SELECT COUNT(*) as cnt FROM categories')).first['cnt'] as int? ?? 0;
      final activeItems = (await db.rawQuery("SELECT COUNT(*) as cnt FROM products WHERE status = 'Active'")).first['cnt'] as int? ?? 0;

      final stats = InventoryStats(
        totalProducts: totalAll,
        totalCategories: totalCats,
        activeItems: activeItems,
      );

      final totalPages = (total / limit).ceil();

      return {
        'success': true,
        'products': products,
        'pagination': {
          'total': total,
          'page': page,
          'limit': limit,
          'totalPages': totalPages > 0 ? totalPages : 1,
        },
        'stats': stats,
      };
    } catch (e) {
      debugPrint('[ProductService] Error loading products: $e');
      return {
        'success': false,
        'message': 'Error loading products: $e',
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
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (categoryId != 'all' && categoryId.isNotEmpty) {
        whereClauses.add('category_id = ?');
        whereArgs.add(int.tryParse(categoryId) ?? 0);
      }
      if (search.trim().isNotEmpty) {
        whereClauses.add('(LOWER(name) LIKE ? OR LOWER(sku) LIKE ?)');
        final term = '%${search.trim().toLowerCase()}%';
        whereArgs.addAll([term, term]);
      }
      if (status.isNotEmpty && status != 'all') {
        whereClauses.add('status = ?');
        whereArgs.add(status);
      }
      if (productType.isNotEmpty && productType != 'all') {
        whereClauses.add('product_type = ?');
        whereArgs.add(productType);
      }

      final whereStr = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;

      final countRes = await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM products ${whereStr != null ? 'WHERE $whereStr' : ''}',
        whereArgs,
      );
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final offset = (page - 1) * limit;
      final rows = await db.query(
        'products',
        where: whereStr,
        whereArgs: whereArgs,
        orderBy: 'name ASC',
        limit: limit,
        offset: offset,
      );

      final products = await Future.wait(rows.map((r) => _hydrateProduct(r)));
      final totalPages = (total / limit).ceil();

      return {
        'success': true,
        'products': products,
        'pagination': {
          'total': total,
          'page': page,
          'limit': limit,
          'totalPages': totalPages > 0 ? totalPages : 1,
        },
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error loading filtered products: $e',
        'products': <ProductModel>[],
      };
    }
  }

  // ── Add Product ──
  Future<Map<String, dynamic>> addProduct({
    required String name,
    String? subtitle,
    int? categoryId,
    String? sku,
    String? barcode,
    String? brand,
    required double price,
    int stock = 0,
    String stockStatus = 'InStock',
    String productType = 'normal',
    String status = 'Active',
    String? imageUrl,
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
    List<Map<String, dynamic>>? comboItems,
  }) async {
    try {
      final db = DatabaseService.instance.db;

      if (sku != null && sku.trim().isNotEmpty) {
        final dupes = await db.query('products', where: 'sku = ?', whereArgs: [sku.trim()]);
        if (dupes.isNotEmpty) {
          return {
            'success': false,
            'message': 'A product with this SKU already exists.',
          };
        }
      }

      final prodId = await db.insert('products', {
        'name': name.trim(),
        'subtitle': subtitle?.trim(),
        'category_id': categoryId,
        'sku': sku?.trim(),
        'barcode': barcode?.trim(),
        'brand': brand?.trim(),
        'price': price,
        'stock': stock,
        'stock_status': stockStatus,
        'product_type': productType,
        'status': status,
        'image_url': imageUrl,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      // Insert modifiers
      if (modifiers != null) {
        for (final m in modifiers) {
          await db.insert('product_modifiers', {
            'product_id': prodId,
            'name': m['name'],
            'price': m['price'] ?? 0.0,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }

      // Insert combo items
      if (comboItemIds != null) {
        for (final itemProdId in comboItemIds) {
          await db.insert('combo_items', {
            'combo_id': prodId,
            'item_product_id': itemProdId,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      } else if (comboItems != null) {
        for (final cb in comboItems) {
          await db.insert('combo_items', {
            'combo_id': prodId,
            'item_product_id': cb['item_product_id'] ?? cb['id'],
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }

      final row = (await db.query('products', where: 'id = ?', whereArgs: [prodId])).first;
      final product = await _hydrateProduct(row);

      LocalSyncServer.instance.broadcastEvent('PRODUCT_CREATED', product.toJson());

      return {
        'success': true,
        'message': 'Product added successfully.',
        'product': product.toJson(),
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error adding product: $e',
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
    String? barcode,
    String? brand,
    required double price,
    int stock = 0,
    String stockStatus = 'InStock',
    String productType = 'normal',
    String status = 'Active',
    String? imageUrl,
    List<Map<String, dynamic>>? modifiers,
    List<int>? comboItemIds,
    List<Map<String, dynamic>>? comboItems,
  }) async {
    try {
      final db = DatabaseService.instance.db;

      if (sku != null && sku.trim().isNotEmpty) {
        final dupes = await db.query('products', where: 'sku = ? AND id != ?', whereArgs: [sku.trim(), id]);
        if (dupes.isNotEmpty) {
          return {
            'success': false,
            'message': 'A product with this SKU already exists.',
          };
        }
      }

      await db.update(
        'products',
        {
          'name': name.trim(),
          'subtitle': subtitle?.trim(),
          'category_id': categoryId,
          'sku': sku?.trim(),
          'barcode': barcode?.trim(),
          'brand': brand?.trim(),
          'price': price,
          'stock': stock,
          'stock_status': stockStatus,
          'product_type': productType,
          'status': status,
          'image_url': imageUrl,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      // Re-insert modifiers
      if (modifiers != null) {
        await db.delete('product_modifiers', where: 'product_id = ?', whereArgs: [id]);
        for (final m in modifiers) {
          await db.insert('product_modifiers', {
            'product_id': id,
            'name': m['name'],
            'price': m['price'] ?? 0.0,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }

      // Re-insert combo items
      if (comboItemIds != null) {
        await db.delete('combo_items', where: 'combo_id = ?', whereArgs: [id]);
        for (final itemProdId in comboItemIds) {
          await db.insert('combo_items', {
            'combo_id': id,
            'item_product_id': itemProdId,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      } else if (comboItems != null) {
        await db.delete('combo_items', where: 'combo_id = ?', whereArgs: [id]);
        for (final cb in comboItems) {
          await db.insert('combo_items', {
            'combo_id': id,
            'item_product_id': cb['item_product_id'] ?? cb['id'],
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }

      final row = (await db.query('products', where: 'id = ?', whereArgs: [id])).first;
      final product = await _hydrateProduct(row);

      LocalSyncServer.instance.broadcastEvent('PRODUCT_UPDATED', product.toJson());

      return {
        'success': true,
        'message': 'Product updated successfully.',
        'product': product.toJson(),
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating product: $e',
      };
    }
  }

  // ── Update Stock Status ──
  Future<Map<String, dynamic>> updateStockStatus({
    required int id,
    bool? outOfStock,
    String? stockStatus,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final resolvedStatus = stockStatus ?? (outOfStock == true ? 'OutOfStock' : 'InStock');

      await db.update(
        'products',
        {'stock_status': resolvedStatus, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );

      final row = (await db.query('products', where: 'id = ?', whereArgs: [id])).first;
      final product = await _hydrateProduct(row);

      LocalSyncServer.instance.broadcastEvent('PRODUCT_STOCK_CHANGED', {
        'id': id,
        'stock_status': resolvedStatus,
      });

      return {
        'success': true,
        'message': 'Stock status updated successfully.',
        'product': product.toJson(),
        'stock_status': resolvedStatus,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating stock status: $e',
      };
    }
  }

  // ── Delete Product ──
  Future<Map<String, dynamic>> deleteProduct(int id) async {
    try {
      final db = DatabaseService.instance.db;
      await db.delete('products', where: 'id = ?', whereArgs: [id]);
      await db.delete('product_modifiers', where: 'product_id = ?', whereArgs: [id]);
      await db.delete('combo_items', where: 'combo_id = ? OR item_product_id = ?', whereArgs: [id, id]);

      LocalSyncServer.instance.broadcastEvent('PRODUCT_DELETED', {'id': id});

      return {
        'success': true,
        'message': 'Product deleted successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error deleting product: $e',
      };
    }
  }
}
