import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/models.dart';
import 'auth_service.dart';
import 'sync/local_sync_client.dart';

class CategoryFetch {
  final bool ok;
  final String? error;
  final List<CategoryModel> categories;

  const CategoryFetch._({required this.ok, this.error, this.categories = const []});
  const CategoryFetch.ok(List<CategoryModel> categories) : this._(ok: true, categories: categories);
  const CategoryFetch.failed(String error) : this._(ok: false, error: error);

  bool get failed => !ok;
}

class ProductPageFetch {
  final bool ok;
  final String? error;
  final List<ProductModel> products;
  final int totalPages;

  const ProductPageFetch._({
    required this.ok,
    this.error,
    this.products = const [],
    this.totalPages = 1,
  });

  const ProductPageFetch.ok(List<ProductModel> products, {int totalPages = 1})
      : this._(ok: true, products: products, totalPages: totalPages);

  const ProductPageFetch.failed(String error) : this._(ok: false, error: error);

  bool get failed => !ok;
}

class ActiveTableOrder {
  final bool found;
  final bool unavailable;
  final Map<String, dynamic>? order;

  const ActiveTableOrder._({
    required this.found,
    required this.unavailable,
    this.order,
  });

  const ActiveTableOrder.none() : this._(found: false, unavailable: false);
  const ActiveTableOrder.unavailable() : this._(found: false, unavailable: true);
  const ActiveTableOrder.found(Map<String, dynamic> order)
      : this._(found: true, unavailable: false, order: order);

  bool get available => !unavailable;
}

class PosService {
  PosService._();
  static final PosService instance = PosService._();

  static const String typeDineIn    = 'DineIn';
  static const String typeQuickSale = 'QuickSale';

  static const String statusPending   = 'Pending';
  static const String statusKitchenIn = 'KitchenIn';
  static const String statusCompleted = 'Completed';

  TerminalModel? _terminal;
  TerminalModel? get terminal => _terminal;

  Future<TerminalModel?> loadStoredTerminal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.prefTerminal);
    if (raw == null || raw.isEmpty) return _terminal = null;

    try {
      return _terminal = TerminalModel.fromJsonString(raw);
    } catch (_) {
      await prefs.remove(AppConstants.prefTerminal);
      return _terminal = null;
    }
  }

  Future<void> selectTerminal(TerminalModel terminal) async {
    _terminal = terminal;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefTerminal, terminal.toJsonString());
  }

  Future<void> clearTerminal() async {
    _terminal = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefTerminal);
  }

  Future<Map<String, dynamic>> fetchSubTerminals() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'terminals',
        where: "status = 'Active' AND terminal_type = 'Sub'",
        orderBy: 'id ASC',
      );

      final terminals = rows.map((r) => TerminalModel.fromJson(r)).toList();
      return {'success': true, 'terminals': terminals};
    } catch (e) {
      return {'success': true, 'terminals': <TerminalModel>[]};
    }
  }

  // ── Categories & Products from Local SQLite ──

  Future<CategoryFetch> fetchCategories() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('categories', where: "status = 'Active'", orderBy: 'id ASC');
      final categories = rows.map((r) => CategoryModel.fromJson(r)).toList();
      return CategoryFetch.ok(categories);
    } catch (e) {
      return CategoryFetch.failed('Error reading categories: $e');
    }
  }

  Future<ProductPageFetch> fetchProductPage({
    int page = 1,
    int limit = 500,
    DateTime? updatedSince,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final offset = (page - 1) * limit;

      final countRes = await db.rawQuery("SELECT COUNT(*) as cnt FROM products WHERE status = 'Active'");
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final rows = await db.query(
        'products',
        where: "status = 'Active'",
        orderBy: 'name ASC',
        limit: limit,
        offset: offset,
      );

      final products = rows.map((r) => ProductModel.fromJson(r)).toList();
      final totalPages = (total / limit).ceil();

      return ProductPageFetch.ok(products, totalPages: totalPages > 0 ? totalPages : 1);
    } catch (e) {
      return ProductPageFetch.failed('Error reading products: $e');
    }
  }

  // ── Floor Plan from Local SQLite ──

  Future<List<FloorModel>> fetchFloors() async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('floors', orderBy: 'id ASC');
      return rows.map((r) => FloorModel.fromJson(r)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TableModel>> fetchTables({int? floorId}) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClause = floorId != null ? 't.floor_id = ?' : null;
      final whereArgs = floorId != null ? [floorId] : null;

      final rows = await db.rawQuery('''
        SELECT t.*, f.name AS floor_name
        FROM tables t
        LEFT JOIN floors f ON t.floor_id = f.id
        ${whereClause != null ? 'WHERE $whereClause' : ''}
        ORDER BY t.id ASC
      ''', whereArgs);

      return rows.map((r) => TableModel.fromJson(r)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> setTableStatus(int tableId, String status) async {
    try {
      final db = DatabaseService.instance.db;
      await db.update('tables', {'status': status, 'updated_at': DateTime.now().toIso8601String()}, where: 'id = ?', whereArgs: [tableId]);

      LocalSyncClient.instance.dispatchEvent('TABLE_STATUS_CHANGED', {
        'table_id': tableId,
        'status': status,
      });

      return true;
    } catch (_) {
      return false;
    }
  }

  // ── Orders & Dispatch ──

  Future<ActiveTableOrder> fetchActiveOrderForTable(int tableId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'orders',
        where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
        orderBy: 'id DESC',
        limit: 1,
      );

      if (rows.isEmpty) return const ActiveTableOrder.none();

      final orderMap = Map<String, dynamic>.from(rows.first);
      final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderMap['id']]);
      orderMap['items'] = items;

      return ActiveTableOrder.found(orderMap);
    } catch (e) {
      return const ActiveTableOrder.unavailable();
    }
  }

  String _generateOrderNumber() {
    final rand = Random();
    return 'SUB-${100000 + rand.nextInt(900000)}';
  }

  Future<Map<String, dynamic>> placeOrder({
    required List<CartItem> items,
    required String orderType,
    required String orderStatus,
    String? businessId,
    double taxPercentage = 5.0,
    int? floorId,
    String? floorName,
    int? tableId,
    String? tableName,
    String? customerName,
    String paymentMethod = 'Cash',
    String discountType = 'none',
    double discountValue = 0,
  }) async {
    if (items.isEmpty) {
      return {'success': false, 'message': 'Add at least one item first.'};
    }

    final subtotal = items.fold<double>(0, (sum, i) => sum + i.lineTotal);

    double discountAmount = 0;
    if (discountType == 'fixed') {
      discountAmount = discountValue > subtotal ? subtotal : discountValue;
    } else if (discountType == 'percentage') {
      discountAmount = (subtotal * discountValue / 100).clamp(0, subtotal);
    }

    final taxable = (subtotal - discountAmount).clamp(0, double.infinity);
    final taxAmount = taxable * taxPercentage / 100;
    final grandTotal = taxable + taxAmount;

    try {
      final db = DatabaseService.instance.db;
      final nowStr = DateTime.now().toIso8601String();
      final user = await AuthService.instance.getStoredUser();

      int orderId = 0;
      String orderNumber = '';

      // Check if table already has an active Dine-In order
      if (orderType == typeDineIn && tableId != null) {
        final existing = await db.query(
          'orders',
          where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
          orderBy: 'id DESC',
          limit: 1,
        );

        if (existing.isNotEmpty) {
          orderId = existing.first['id'] as int;
          orderNumber = existing.first['order_number'] as String;

          await db.update(
            'orders',
            {
              'subtotal': subtotal,
              'discount_type': discountType,
              'discount_value': discountValue,
              'discount_amount': discountAmount,
              'tax_percentage': taxPercentage,
              'tax_amount': taxAmount,
              'grand_total': grandTotal,
              'order_status': orderStatus,
              'customer_name': customerName,
              'payment_method': paymentMethod,
              'updated_at': nowStr,
            },
            where: 'id = ?',
            whereArgs: [orderId],
          );

          await db.delete('order_items', where: 'order_id = ?', whereArgs: [orderId]);
        }
      }

      final isUpdate = orderId > 0;
      if (orderId == 0) {
        orderNumber = _generateOrderNumber();
        orderId = await db.insert('orders', {
          'order_number': orderNumber,
          'business_id': businessId ?? user?.businessId ?? '100',
          'order_type': orderType,
          'floor_id': floorId,
          'floor_name': floorName,
          'table_id': tableId,
          'table_name': tableName,
          'customer_name': customerName,
          'terminal_id': _terminal?.id,
          'terminal_name': _terminal?.terminalName ?? 'Handheld Sub Terminal',
          'terminal_type': 'Sub',
          'username': user?.username ?? 'Staff',
          'subtotal': subtotal,
          'discount_type': discountType,
          'discount_value': discountValue,
          'discount_amount': discountAmount,
          'tax_percentage': taxPercentage,
          'tax_amount': taxAmount,
          'grand_total': grandTotal,
          'payment_status': 'Paid',
          'payment_method': paymentMethod,
          'order_status': orderStatus,
          'created_at': nowStr,
          'updated_at': nowStr,
        });
      }

      final rawItems = items.map((i) => i.toOrderItem()).toList();
      for (final it in rawItems) {
        await db.insert('order_items', {
          'order_id': orderId,
          'product_id': it['product_id'],
          'product_name': it['product_name'],
          'quantity': it['quantity'],
          'price': it['price'],
          'total': it['total'],
        });
      }

      if (orderType == typeDineIn && tableId != null) {
        await db.update('tables', {
          'status': 'Reserved',
          'has_active_order': 1,
          'active_order_id': orderId,
          'active_order_number': orderNumber,
        }, where: 'id = ?', whereArgs: [tableId]);
      }

      final payload = {
        'id': orderId,
        'order_number': orderNumber,
        'order_type': orderType,
        'order_status': orderStatus,
        'subtotal': subtotal,
        'discount_type': discountType,
        'discount_value': discountValue,
        'discount_amount': discountAmount,
        'tax_percentage': taxPercentage,
        'tax_amount': taxAmount,
        'grand_total': grandTotal,
        'floor_id': floorId,
        'floor_name': floorName,
        'table_id': tableId,
        'table_name': tableName,
        'customer_name': customerName,
        'payment_method': paymentMethod,
        'terminal_id': _terminal?.id,
        'terminal_name': _terminal?.terminalName ?? 'Handheld Sub Terminal',
        'items': rawItems,
        'created_at': nowStr,
      };

      // Dispatch event to Primary POS via WebSocket / Offline Queue
      await LocalSyncClient.instance.dispatchEvent(
        isUpdate ? 'ORDER_UPDATED' : 'ORDER_CREATED',
        payload,
      );

      return {
        'success': true,
        'message': isUpdate ? 'Order updated and sent to kitchen.' : 'Order created and queued for sync.',
        'order_id': orderId,
        'order_number': orderNumber,
        'order': payload,
      };
    } catch (e) {
      debugPrint('[PosService Subterminal] placeOrder error: $e');
      return {
        'success': false,
        'message': 'Could not save order locally: $e',
      };
    }
  }
}
