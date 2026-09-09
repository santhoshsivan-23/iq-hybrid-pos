import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../state/floor_plan_state.dart';
import '../utils/kitchen_delta.dart';
import 'socket_service.dart';
import 'sync/peer_mesh_sync_service.dart';
import 'terminal_service.dart';

class KitchenBatch {
  final int orderId;
  final int batchId;
  final KitchenDelta delta;

  const KitchenBatch({
    required this.orderId,
    required this.batchId,
    required this.delta,
  });
}

class OrderService {
  OrderService._();
  static final OrderService instance = OrderService._();

  static const String statusPending   = 'Pending';
  static const String statusKitchenIn = 'KitchenIn';
  static const String statusCompleted = 'Completed';
  static const String statusCancelled = 'Cancelled';

  static const String typeQuickSale = 'QuickSale';
  static const String typeDineIn    = 'DineIn';

  static const String terminalTypePrimary = 'Primary';
  static const String terminalTypeSub     = 'Sub';

  static const List<String> paymentMethods = [
    'Cash',
    'Credit Card',
    'Debit Card',
    'UPI',
    'Wallet',
    'Other',
  ];

  String _generateOrderNumber() {
    final rand = Random();
    final num = 100000 + rand.nextInt(900000);
    return 'ORD-$num';
  }

  String _itemKeyFor(int? productId, String name, double price) {
    return kitchenItemKey(productId, name, price);
  }

  // ── Place / Update Order ─────────────────────────────────────

  Future<Map<String, dynamic>> placeOrder({
    String? businessId,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    required String discountType,
    required double discountValue,
    required double discountAmount,
    required double taxPercentage,
    required double taxAmount,
    required double grandTotal,
    String orderStatus = statusPending,
    int? floorId,
    String? floorName,
    int? tableId,
    String? tableName,
    String orderType = typeQuickSale,
    String? customerName,
    String paymentMethod = 'Cash',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final nowStr = DateTime.now().toIso8601String();
      final currentTerminal = TerminalService.instance.current;

      int orderId = 0;
      String orderNumber = '';

      // Check if table already has an active Dine-In order
      if (orderType == typeDineIn && tableId != null) {
        final existing = await db.query(
          'orders',
          where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
          whereArgs: [tableId],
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

      if (orderId == 0) {
        orderNumber = _generateOrderNumber();
        orderId = await db.insert('orders', {
          'order_number': orderNumber,
          'business_id': businessId ?? '100',
          'order_type': orderType,
          'floor_id': floorId,
          'floor_name': floorName,
          'table_id': tableId,
          'table_name': tableName,
          'customer_name': customerName,
          'terminal_id': currentTerminal?.id,
          'terminal_name': currentTerminal?.terminalName ?? 'Primary Counter POS',
          'terminal_type': currentTerminal?.terminalType ?? 'Primary',
          'username': 'Admin',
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

      // Insert line items
      for (final rawItem in items) {
        final prodId = rawItem['product_id'] != null ? int.tryParse(rawItem['product_id'].toString()) : null;
        final prodName = rawItem['product_name'] as String? ?? 'Item';
        final qty = (rawItem['quantity'] as num?)?.toInt() ?? 1;
        final price = (rawItem['price'] as num?)?.toDouble() ?? 0.0;
        final total = (rawItem['total'] as num?)?.toDouble() ?? (price * qty);

        await db.insert('order_items', {
          'order_id': orderId,
          'product_id': prodId,
          'product_name': prodName,
          'quantity': qty,
          'price': price,
          'total': total,
        });
      }

      // Update table occupancy if Dine-In
      if (orderType == typeDineIn && tableId != null) {
        await db.update('tables', {
          'status': 'Reserved',
          'has_active_order': 1,
          'active_order_id': orderId,
          'active_order_number': orderNumber,
        }, where: 'id = ?', whereArgs: [tableId]);
        FloorPlanState.instance.setTableStatus(tableId, 'Reserved');
        FloorPlanState.instance.onTableOrderPlaced(
          tableId: tableId,
          orderId: orderId,
          orderNumber: orderNumber,
        );
        PeerMeshSyncService.instance.broadcastEvent('TABLE_STATUS_CHANGED', {
          'table_id': tableId,
          'status': 'Reserved',
          'has_active_order': 1,
          'active_order_id': orderId,
          'active_order_number': orderNumber,
        });
      }

      // Update / Create kitchen display ticket
      final ticketId = await _syncKitchenTicket(orderId, orderNumber, orderType, tableId, tableName, customerName, items);

      final orderPayload = {
        'id': orderId,
        'order_number': orderNumber,
        'order_type': orderType,
        'floor_id': floorId,
        'floor_name': floorName,
        'table_id': tableId,
        'table_name': tableName,
        'customer_name': customerName,
        'terminal_id': currentTerminal?.id,
        'terminal_name': currentTerminal?.terminalName ?? 'Primary Counter POS',
        'terminal_type': currentTerminal?.terminalType ?? 'Primary',
        'subtotal': subtotal,
        'grand_total': grandTotal,
        'order_status': orderStatus,
        'payment_status': 'Paid',
        'payment_method': paymentMethod,
        'created_at': nowStr,
        'items': items,
      };

      // Dispatch to local reactive UI streams immediately
      final orderEvent = OrderEvent(
        orderId: orderId,
        orderNumber: orderNumber,
        terminalId: currentTerminal?.id,
        terminalName: currentTerminal?.terminalName ?? 'Counter POS',
        terminalType: currentTerminal?.terminalType ?? 'Primary',
        orderType: orderType,
        orderStatus: orderStatus,
        tableId: tableId,
        tableName: tableName,
        customerName: customerName,
        username: 'Admin',
        itemCount: items.length,
        grandTotal: grandTotal,
        receivedAt: DateTime.now(),
      );

      final ticketEvent = KitchenTicketEvent(
        ticketId: ticketId,
        orderId: orderId,
        orderNumber: orderNumber,
        orderType: orderType,
        tableId: tableId,
        tableName: tableName,
        customerName: customerName,
        kitchenTicketStatus: 'KitchenIn',
        receivedAt: DateTime.now(),
      );

      SocketService.instance.dispatchOrderCreated(orderEvent);
      SocketService.instance.dispatchTicketCreated(ticketEvent);

      PeerMeshSyncService.instance.broadcastEvent('ORDER_CREATED', {
        'order': orderPayload,
        'items': items,
      });

      return {
        'success': true,
        'message': 'Order placed successfully.',
        'order_id': orderId,
        'order_number': orderNumber,
        'order': orderPayload,
      };
    } catch (e) {
      debugPrint('[OrderService] placeOrder error: $e');
      return {'success': false, 'message': 'Error placing order: $e'};
    }
  }

  Future<int> _syncKitchenTicket(
    int orderId,
    String orderNumber,
    String orderType,
    int? tableId,
    String? tableName,
    String? customerName,
    List<Map<String, dynamic>> items,
  ) async {
    return 0;
  }

  // ── Query Orders ─────────────────────────────────────────────

  Future<Map<String, dynamic>> getOrders({
    int page = 1,
    int limit = 40,
    String status = '',
    int? floorId,
    int? tableId,
    String orderType = '',
    String startDate = '',
    String endDate = '',
    String terminalType = '',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (status.isNotEmpty) {
        whereClauses.add('order_status = ?');
        whereArgs.add(status);
      }
      if (floorId != null) {
        whereClauses.add('floor_id = ?');
        whereArgs.add(floorId);
      }
      if (tableId != null) {
        whereClauses.add('table_id = ?');
        whereArgs.add(tableId);
      }
      if (orderType.isNotEmpty) {
        whereClauses.add('order_type = ?');
        whereArgs.add(orderType);
      }
      if (startDate.isNotEmpty) {
        whereClauses.add('substr(created_at, 1, 10) >= ?');
        whereArgs.add(startDate);
      }
      if (endDate.isNotEmpty) {
        whereClauses.add('substr(created_at, 1, 10) <= ?');
        whereArgs.add(endDate);
      }
      if (terminalType.isNotEmpty) {
        whereClauses.add('terminal_type = ?');
        whereArgs.add(terminalType);
      }

      final whereStr = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;

      final countRes = await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM orders ${whereStr != null ? 'WHERE $whereStr' : ''}',
        whereArgs.isNotEmpty ? whereArgs : null,
      );
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final offset = (page - 1) * limit;
      final rows = await db.query(
        'orders',
        where: whereStr,
        whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
        orderBy: 'id DESC',
        limit: limit,
        offset: offset,
      );

      // Hydrate order_items for each row
      final orders = <Map<String, dynamic>>[];
      for (final r in rows) {
        final orderId = r['id'] as int;
        final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
        orders.add({
          ...r,
          'items': items,
        });
      }

      return {
        'success': true,
        'orders': orders,
        'pagination': {
          'total': total,
          'page': page,
          'limit': limit,
          'totalPages': (total / limit).ceil(),
        },
      };
    } catch (e) {
      debugPrint('[OrderService] getOrders error: $e');
      return {'success': false, 'message': 'Error: $e', 'orders': []};
    }
  }

  Future<Map<String, dynamic>> getOrderById(int orderId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
      if (rows.isEmpty) {
        return {'success': false, 'message': 'Order not found.'};
      }

      final order = Map<String, dynamic>.from(rows.first);
      final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
      order['items'] = items;

      return {'success': true, 'order': order};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> getOrderStats({
    String startDate = '',
    String endDate = '',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (startDate.isNotEmpty) {
        whereClauses.add('substr(created_at, 1, 10) >= ?');
        whereArgs.add(startDate);
      }
      if (endDate.isNotEmpty) {
        whereClauses.add('substr(created_at, 1, 10) <= ?');
        whereArgs.add(endDate);
      }

      final whereStr = whereClauses.isNotEmpty ? 'WHERE ${whereClauses.join(' AND ')}' : '';

      final all = (await db.rawQuery('SELECT COUNT(*) as cnt FROM orders $whereStr', whereArgs)).first['cnt'] as int? ?? 0;
      final completed = (await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM orders ${whereClauses.isNotEmpty ? '$whereStr AND' : 'WHERE'} order_status = \'Completed\'',
        whereArgs,
      )).first['cnt'] as int? ?? 0;
      final pending = (await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM orders ${whereClauses.isNotEmpty ? '$whereStr AND' : 'WHERE'} order_status IN (\'Pending\', \'KitchenIn\')',
        whereArgs,
      )).first['cnt'] as int? ?? 0;
      final cancelled = (await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM orders ${whereClauses.isNotEmpty ? '$whereStr AND' : 'WHERE'} order_status = \'Cancelled\'',
        whereArgs,
      )).first['cnt'] as int? ?? 0;

      return {
        'success': true,
        'stats': {
          'all': all,
          'completed': completed,
          'pending': pending,
          'cancelled': cancelled,
        },
      };
    } catch (_) {
      return {'success': false, 'stats': {'all': 0, 'completed': 0, 'pending': 0, 'cancelled': 0}};
    }
  }

  Future<Map<String, dynamic>> deleteCancelledOrders() async {
    try {
      final db = DatabaseService.instance.db;
      await db.delete('orders', where: "order_status = 'Cancelled'");
      return {'success': true, 'message': 'Cancelled orders deleted.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  /// Deletes a specific order from SQLite database by ID and releases any reserved table.
  Future<Map<String, dynamic>> deleteOrder(int orderId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
      if (rows.isEmpty) {
        return {'success': false, 'message': 'Order not found.'};
      }

      final order = rows.first;
      final tableId = order['table_id'] as int?;
      final orderNumber = order['order_number'] as String? ?? '';
      final nowIso = DateTime.now().toIso8601String();

      if (tableId != null) {
        await db.update(
          'tables',
          {
            'status': 'Available',
            'has_active_order': 0,
            'active_order_id': null,
            'active_order_number': null,
            'updated_at': nowIso,
          },
          where: 'id = ? AND active_order_id = ?',
          whereArgs: [tableId, orderId],
        );
        FloorPlanState.instance.setTableStatus(tableId, 'Available');
        FloorPlanState.instance.onTableReleased(tableId: tableId);
      }

      await db.delete('orders', where: 'id = ?', whereArgs: [orderId]);
      await db.delete('order_items', where: 'order_id = ?', whereArgs: [orderId]);
      await db.delete('order_kitchen_items', where: 'order_id = ?', whereArgs: [orderId]);
      await db.delete('kitchen_print_batches', where: 'order_id = ?', whereArgs: [orderId]);

      final orderRow = Map<String, dynamic>.from(order);
      orderRow['order_status'] = statusCancelled;
      final orderEvent = OrderEvent.fromJson(orderRow);
      SocketService.instance.dispatchOrderChanged(orderEvent);

      PeerMeshSyncService.instance.broadcastEvent('ORDER_DELETED', {
        'order_id': orderId,
        'order_number': orderNumber,
      });

      return {'success': true, 'message': 'Order #$orderNumber deleted successfully.'};
    } catch (e) {
      debugPrint('[OrderService] deleteOrder error: $e');
      return {'success': false, 'message': 'Error deleting order: $e'};
    }
  }

  Future<Map<String, dynamic>> getKitchenInOrders() async {
    return getOrders(status: statusKitchenIn, orderType: typeDineIn);
  }

  Future<Map<String, dynamic>> getQuickSaleOrders({String status = ''}) async {
    return getOrders(status: status, orderType: typeQuickSale);
  }

  Future<Map<String, dynamic>> getDineInCompletedOrders() async {
    return getOrders(status: statusCompleted, orderType: typeDineIn);
  }

  Future<Map<String, dynamic>?> getActiveOrderForTable(int tableId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'orders',
        where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
        whereArgs: [tableId],
        orderBy: 'id DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final orderId = rows.first['id'] as int;
        final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
        return {
          ...rows.first,
          'items': items,
        };
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> updateOrderStatus(int orderId, String newStatus) async {
    try {
      final db = DatabaseService.instance.db;

      final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
      if (rows.isEmpty) return {'success': false, 'message': 'Order not found.'};

      final order = rows.first;
      final tableId = order['table_id'] as int?;
      final orderNumber = order['order_number'] as String? ?? '';
      final orderType = order['order_type'] as String? ?? typeQuickSale;

      final nowIso = DateTime.now().toIso8601String();
      await db.update(
        'orders',
        {'order_status': newStatus, 'updated_at': nowIso},
        where: 'id = ?',
        whereArgs: [orderId],
      );



      // If completing or cancelling Dine-In order, free the table
      if ((newStatus == statusCompleted || newStatus == statusCancelled) && tableId != null) {
        await db.update(
          'tables',
          {
            'status': 'Available',
            'has_active_order': 0,
            'active_order_id': null,
            'active_order_number': null,
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [tableId],
        );
        FloorPlanState.instance.setTableStatus(tableId, 'Available');
        FloorPlanState.instance.onTableReleased(tableId: tableId);
        PeerMeshSyncService.instance.broadcastEvent('TABLE_STATUS_CHANGED', {
          'table_id': tableId,
          'status': 'Available',
          'has_active_order': 0,
          'active_order_id': null,
          'active_order_number': null,
        });
      } else if (newStatus == statusKitchenIn && tableId != null) {
        await db.update(
          'tables',
          {
            'status': 'Reserved',
            'has_active_order': 1,
            'active_order_id': orderId,
            'active_order_number': orderNumber,
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [tableId],
        );
        FloorPlanState.instance.setTableStatus(tableId, 'Reserved');
        FloorPlanState.instance.onTableOrderPlaced(
          tableId: tableId,
          orderId: orderId,
          orderNumber: orderNumber,
        );
        PeerMeshSyncService.instance.broadcastEvent('TABLE_STATUS_CHANGED', {
          'table_id': tableId,
          'status': 'Reserved',
          'has_active_order': 1,
          'active_order_id': orderId,
          'active_order_number': orderNumber,
        });
      }

      final orderRow = Map<String, dynamic>.from(order);
      orderRow['order_status'] = newStatus;
      final orderEvent = OrderEvent.fromJson(orderRow);
      SocketService.instance.dispatchOrderChanged(orderEvent);

      PeerMeshSyncService.instance.broadcastEvent('ORDER_STATUS_CHANGED', {
        'order_id': orderId,
        'order_number': orderNumber,
        'order_type': orderType,
        'order_status': newStatus,
        'table_id': tableId,
      });

      return {'success': true, 'message': 'Status updated to $newStatus.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  // ── Incremental Kitchen Print Batch Engine ───────────────────

  Future<bool> claimKitchenPrint(int orderId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId]);
      if (rows.isEmpty) return false;

      final printedAt = rows.first['kitchen_printed_at'];
      if (printedAt != null) return false; // Already printed

      await db.update(
        'orders',
        {'kitchen_printed_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [orderId],
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<KitchenBatch?> claimKitchenBatch(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final db = DatabaseService.instance.db;

      final currentItems = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
      final sentRows = await db.query('order_kitchen_items', where: 'order_id = ?', whereArgs: [orderId]);

      final sentMap = <String, int>{};
      for (final s in sentRows) {
        sentMap[s['item_key'] as String] = (s['sent_quantity'] as int?) ?? 0;
      }

      final newLines = <KitchenLine>[];
      final voidLines = <KitchenLine>[];
      final currentKeySet = <String>{};

      for (final it in currentItems) {
        final prodId = it['product_id'] as int?;
        final prodName = it['product_name'] as String;
        final qty = it['quantity'] as int;
        final price = (it['price'] as num).toDouble();

        final key = _itemKeyFor(prodId, prodName, price);
        currentKeySet.add(key);

        final sentQty = sentMap[key] ?? 0;
        final deltaQty = qty - sentQty;

        if (deltaQty > 0) {
          newLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: deltaQty,
          ));
        } else if (deltaQty < 0) {
          voidLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: -deltaQty,
          ));
        }
      }

      // Check items that were previously sent to kitchen but now deleted from order
      for (final s in sentRows) {
        final key = s['item_key'] as String;
        final sentQty = (s['sent_quantity'] as int?) ?? 0;
        if (sentQty > 0 && !currentKeySet.contains(key)) {
          final prodId = s['product_id'] as int?;
          final prodName = s['product_name'] as String? ?? 'Product';
          final price = (s['price'] as num?)?.toDouble() ?? 0.0;
          voidLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: sentQty,
          ));
        }
      }

      if (newLines.isEmpty && voidLines.isEmpty) return null; // No changes to tell kitchen

      final isFirstSend = sentRows.isEmpty;
      final delta = KitchenDelta(
        newItems: newLines,
        voidItems: voidLines,
        isFirstSend: isFirstSend,
      );

      final payloadList = <Map<String, dynamic>>[];
      for (final l in newLines) {
        payloadList.add({
          'item_key': l.itemKey,
          'product_id': l.productId,
          'product_name': l.productName,
          'price': l.price,
          'quantity': l.quantity,
          'is_void': false,
        });
      }
      for (final l in voidLines) {
        payloadList.add({
          'item_key': l.itemKey,
          'product_id': l.productId,
          'product_name': l.productName,
          'price': l.price,
          'quantity': l.quantity,
          'is_void': true,
        });
      }

      final batchId = await db.insert('kitchen_print_batches', {
        'order_id': orderId,
        'status': 'Claimed',
        'payload': jsonEncode(payloadList),
        'created_at': DateTime.now().toIso8601String(),
      });

      return KitchenBatch(
        orderId: orderId,
        batchId: batchId,
        delta: delta,
      );
    } catch (e) {
      debugPrint('[OrderService] claimKitchenBatch error: $e');
      return null;
    }
  }

  Future<bool> settleKitchenBatch(int orderId, int batchId, {required bool printed}) async {
    if (orderId <= 0 || batchId <= 0) return false;
    try {
      final db = DatabaseService.instance.db;

      if (!printed) {
        await db.update('kitchen_print_batches', {'status': 'Abandoned'}, where: 'id = ?', whereArgs: [batchId]);
        return true;
      }

      final batchRows = await db.query('kitchen_print_batches', where: 'id = ?', whereArgs: [batchId]);
      if (batchRows.isEmpty) return false;

      final payloadJson = batchRows.first['payload'] as String;
      final linesList = jsonDecode(payloadJson) as List<dynamic>;

      for (final l in linesList) {
        final line = l as Map<String, dynamic>;
        final prodId = line['product_id'] as int?;
        final prodName = line['product_name'] as String;
        final price = (line['price'] as num?)?.toDouble() ?? 0.0;
        final qty = line['quantity'] as int;
        final isVoid = line['is_void'] == true;

        final key = _itemKeyFor(prodId, prodName, price);

        final existing = await db.query(
          'order_kitchen_items',
          where: 'order_id = ? AND item_key = ?',
          whereArgs: [orderId, key],
        );

        if (existing.isNotEmpty) {
          final currentSent = (existing.first['sent_quantity'] as int?) ?? 0;
          final updatedSent = isVoid ? (currentSent - qty).clamp(0, 999999) : (currentSent + qty);
          await db.update(
            'order_kitchen_items',
            {'sent_quantity': updatedSent, 'updated_at': DateTime.now().toIso8601String()},
            where: 'order_id = ? AND item_key = ?',
            whereArgs: [orderId, key],
          );
        } else if (!isVoid) {
          await db.insert('order_kitchen_items', {
            'order_id': orderId,
            'item_key': key,
            'product_id': prodId,
            'product_name': prodName,
            'price': price,
            'sent_quantity': qty,
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          });
        }
      }

      await db.update(
        'kitchen_print_batches',
        {'status': 'Printed', 'settled_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [batchId],
      );

      return true;
    } catch (e) {
      debugPrint('[OrderService] settleKitchenBatch error: $e');
      return false;
    }
  }

  Future<KitchenDelta> getKitchenPending(int orderId) async {
    if (orderId <= 0) return KitchenDelta.empty;
    try {
      final db = DatabaseService.instance.db;
      final currentItems = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
      final sentRows = await db.query('order_kitchen_items', where: 'order_id = ?', whereArgs: [orderId]);

      final sentMap = <String, int>{};
      for (final s in sentRows) {
        sentMap[s['item_key'] as String] = (s['sent_quantity'] as int?) ?? 0;
      }

      final newLines = <KitchenLine>[];
      final voidLines = <KitchenLine>[];
      final currentKeySet = <String>{};

      for (final it in currentItems) {
        final prodId = it['product_id'] as int?;
        final prodName = it['product_name'] as String;
        final qty = it['quantity'] as int;
        final price = (it['price'] as num).toDouble();

        final key = _itemKeyFor(prodId, prodName, price);
        currentKeySet.add(key);

        final sentQty = sentMap[key] ?? 0;
        final diff = qty - sentQty;
        if (diff > 0) {
          newLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: diff,
          ));
        } else if (diff < 0) {
          voidLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: -diff,
          ));
        }
      }

      for (final s in sentRows) {
        final key = s['item_key'] as String;
        final sentQty = (s['sent_quantity'] as int?) ?? 0;
        if (sentQty > 0 && !currentKeySet.contains(key)) {
          final prodId = s['product_id'] as int?;
          final prodName = s['product_name'] as String? ?? 'Product';
          final price = (s['price'] as num?)?.toDouble() ?? 0.0;
          voidLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: sentQty,
          ));
        }
      }

      return KitchenDelta(
        newItems: newLines,
        voidItems: voidLines,
        isFirstSend: sentRows.isEmpty,
      );
    } catch (_) {
      return KitchenDelta.empty;
    }
  }

  Future<Map<String, int>?> getKitchenSentQuantities(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final db = DatabaseService.instance.db;
      final sentRows = await db.query('order_kitchen_items', where: 'order_id = ?', whereArgs: [orderId]);
      final map = <String, int>{};
      for (final r in sentRows) {
        map[r['item_key'] as String] = (r['sent_quantity'] as int?) ?? 0;
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  // ── Kitchen Ticket KDS / ODS Management (Obsolete Stubs) ──────────────────────

  Future<Map<String, dynamic>> getKitchenTickets({
    String status = '',
    String orderType = '',
  }) async {
    return {
      'success': true,
      'tickets': <Map<String, dynamic>>[],
    };
  }

  Future<Map<String, dynamic>> markTicketReady(int? ticketId, {String? orderNumber, int? orderId}) async {
    return {'success': true, 'message': 'Ticket marked as Ready.'};
  }

  Future<Map<String, dynamic>> markTicketPreparing(int? ticketId, {String? orderNumber, int? orderId}) async {
    return {'success': true, 'message': 'Ticket moved back to Preparing.'};
  }

  Future<Map<String, dynamic>> closeTicket(int? ticketId, {String? orderNumber, int? orderId}) async {
    return {'success': true, 'message': 'Ticket closed.'};
  }
}
