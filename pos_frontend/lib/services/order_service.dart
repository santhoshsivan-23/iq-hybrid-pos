import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../state/floor_plan_state.dart';
import '../utils/kitchen_delta.dart';
import 'socket_service.dart';
import 'sync/local_sync_server.dart';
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
    final raw = '${productId ?? 0}|$name|${price.toStringAsFixed(2)}';
    return sha1.convert(utf8.encode(raw)).toString();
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
    try {
      final db = DatabaseService.instance.db;
      final existing = await db.query(
        'kitchen_tickets',
        where: 'order_id = ? OR order_number = ?',
        whereArgs: [orderId, orderNumber],
        limit: 1,
      );
      final itemsJson = jsonEncode(items);

      if (existing.isNotEmpty) {
        final tid = existing.first['id'] as int;
        await db.update(
          'kitchen_tickets',
          {
            'order_id': orderId,
            'order_number': orderNumber,
            'kitchen_ticket_status': 'KitchenIn',
            'items': itemsJson,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [tid],
        );
        return tid;
      } else {
        final tid = await db.insert('kitchen_tickets', {
          'order_id': orderId,
          'order_number': orderNumber,
          'order_type': orderType,
          'business_id': '100',
          'table_id': tableId,
          'table_name': tableName,
          'customer_name': customerName,
          'kitchen_ticket_status': 'KitchenIn',
          'items': itemsJson,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
        return tid;
      }
    } catch (_) {
      return 0;
    }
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
        whereClauses.add('created_at >= ?');
        whereArgs.add('$startDate 00:00:00');
      }
      if (endDate.isNotEmpty) {
        whereClauses.add('created_at <= ?');
        whereArgs.add('$endDate 23:59:59');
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

  Future<Map<String, dynamic>> getOrderStats() async {
    try {
      final db = DatabaseService.instance.db;
      final all = (await db.rawQuery('SELECT COUNT(*) as cnt FROM orders')).first['cnt'] as int? ?? 0;
      final completed = (await db.rawQuery("SELECT COUNT(*) as cnt FROM orders WHERE order_status = 'Completed'")).first['cnt'] as int? ?? 0;
      final pending = (await db.rawQuery("SELECT COUNT(*) as cnt FROM orders WHERE order_status IN ('Pending', 'KitchenIn')")).first['cnt'] as int? ?? 0;
      final cancelled = (await db.rawQuery("SELECT COUNT(*) as cnt FROM orders WHERE order_status = 'Cancelled'")).first['cnt'] as int? ?? 0;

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

      // Synchronize associated kitchen ticket status in local SQLite
      // Note: Completed orders keep their tickets on ODS/KDS until staff clicks "Close Ticket" in ODS or KDS.
      // Cancelled orders immediately close the kitchen ticket.
      if (newStatus == statusCancelled) {
        await db.update(
          'kitchen_tickets',
          {'kitchen_ticket_status': 'Closed', 'updated_at': nowIso},
          where: 'order_id = ? OR order_number = ?',
          whereArgs: [orderId, orderNumber],
        );
      } else if (newStatus == statusKitchenIn) {
        await db.update(
          'kitchen_tickets',
          {'kitchen_ticket_status': 'KitchenIn', 'updated_at': nowIso},
          where: 'order_id = ? OR order_number = ?',
          whereArgs: [orderId, orderNumber],
        );
      }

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
      if (currentItems.isEmpty) return null;

      final sentRows = await db.query('order_kitchen_items', where: 'order_id = ?', whereArgs: [orderId]);
      final sentMap = <String, int>{};
      for (final s in sentRows) {
        sentMap[s['item_key'] as String] = (s['sent_quantity'] as int?) ?? 0;
      }

      final toPrintLines = <KitchenLine>[];
      for (final it in currentItems) {
        final prodId = it['product_id'] as int?;
        final prodName = it['product_name'] as String;
        final qty = it['quantity'] as int;
        final price = (it['price'] as num).toDouble();

        final key = _itemKeyFor(prodId, prodName, price);
        final sentQty = sentMap[key] ?? 0;
        final deltaQty = qty - sentQty;

        if (deltaQty > 0) {
          toPrintLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: deltaQty,
          ));
        }
      }

      if (toPrintLines.isEmpty) return null; // No new items to cook

      final delta = KitchenDelta(newItems: toPrintLines);

      final batchId = await db.insert('kitchen_print_batches', {
        'order_id': orderId,
        'status': 'Claimed',
        'payload': jsonEncode(toPrintLines.map((l) => {
          'item_key': l.itemKey,
          'product_id': l.productId,
          'product_name': l.productName,
          'price': l.price,
          'quantity': l.quantity,
        }).toList()),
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

        final key = _itemKeyFor(prodId, prodName, price);

        final existing = await db.query(
          'order_kitchen_items',
          where: 'order_id = ? AND item_key = ?',
          whereArgs: [orderId, key],
        );

        if (existing.isNotEmpty) {
          final currentSent = (existing.first['sent_quantity'] as int?) ?? 0;
          await db.update(
            'order_kitchen_items',
            {'sent_quantity': currentSent + qty, 'updated_at': DateTime.now().toIso8601String()},
            where: 'order_id = ? AND item_key = ?',
            whereArgs: [orderId, key],
          );
        } else {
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

      final deltaLines = <KitchenLine>[];
      for (final it in currentItems) {
        final prodId = it['product_id'] as int?;
        final prodName = it['product_name'] as String;
        final qty = it['quantity'] as int;
        final price = (it['price'] as num).toDouble();

        final key = _itemKeyFor(prodId, prodName, price);
        final sentQty = sentMap[key] ?? 0;
        final diff = qty - sentQty;
        if (diff > 0) {
          deltaLines.add(KitchenLine(
            itemKey: key,
            productId: prodId,
            productName: prodName,
            price: price,
            quantity: diff,
          ));
        }
      }

      return KitchenDelta(newItems: deltaLines);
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

  // ── Kitchen Ticket KDS / ODS Management ──────────────────────

  Future<Map<String, dynamic>> getKitchenTickets({
    String status = '',
    String orderType = '',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (status.isNotEmpty) {
        whereClauses.add('kitchen_ticket_status = ?');
        whereArgs.add(status);
      } else {
        whereClauses.add("kitchen_ticket_status != 'Closed'");
      }
      if (orderType.isNotEmpty) {
        whereClauses.add('order_type = ?');
        whereArgs.add(orderType);
      }

      final rows = await db.query(
        'kitchen_tickets',
        where: whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null,
        whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
        orderBy: 'id ASC',
      );

      final mappedRows = <Map<String, dynamic>>[];
      for (final r in rows) {
        final m = Map<String, dynamic>.from(r);
        m['ticket_id'] = r['id'];

        // Hydrate items list safely
        List<dynamic> itemsList = [];
        if (r['items'] != null && r['items'] is String && (r['items'] as String).trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(r['items'] as String);
            if (decoded is List) {
              itemsList = decoded;
            }
          } catch (_) {}
        } else if (r['items'] is List) {
          itemsList = r['items'] as List<dynamic>;
        }

        // If itemsList is empty, look up from order_items table
        final orderId = r['order_id'] as int? ?? 0;
        final orderNum = r['order_number'] as String? ?? '';
        if (itemsList.isEmpty) {
          if (orderId > 0) {
            final dbItems = await db.query('order_items', where: 'order_id = ?', whereArgs: [orderId]);
            if (dbItems.isNotEmpty) {
              itemsList = dbItems;
            }
          } else if (orderNum.isNotEmpty) {
            final orderRows = await db.query('orders', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);
            if (orderRows.isNotEmpty) {
              final oId = orderRows.first['id'] as int;
              final dbItems = await db.query('order_items', where: 'order_id = ?', whereArgs: [oId]);
              if (dbItems.isNotEmpty) {
                itemsList = dbItems;
              }
            }
          }
        }

        m['items'] = itemsList;

        // Hydrate grand_total, table_name, customer_name from orders if missing
        final currentGrandTotal = AppConstants.parseDouble(m['grand_total']);
        final currentTableName = (m['table_name'] as String?)?.trim() ?? '';
        final currentCustomerName = (m['customer_name'] as String?)?.trim() ?? '';

        if (currentGrandTotal == 0 || currentTableName.isEmpty || currentCustomerName.isEmpty) {
          Map<String, dynamic>? linkedOrder;
          if (orderId > 0) {
            final oRows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
            if (oRows.isNotEmpty) linkedOrder = oRows.first;
          }
          if (linkedOrder == null && orderNum.isNotEmpty) {
            final oRows = await db.query('orders', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);
            if (oRows.isNotEmpty) linkedOrder = oRows.first;
          }
          if (linkedOrder != null) {
            if (currentGrandTotal == 0) {
              m['grand_total'] = linkedOrder['grand_total'];
            }
            if (currentTableName.isEmpty) {
              m['table_name'] = linkedOrder['table_name'];
            }
            if (currentCustomerName.isEmpty) {
              m['customer_name'] = linkedOrder['customer_name'];
            }
          }
        }

        mappedRows.add(m);
      }

      return {'success': true, 'tickets': mappedRows};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e', 'tickets': []};
    }
  }

  Future<Map<String, dynamic>> markTicketReady(int? ticketId, {String? orderNumber, int? orderId}) async {
    try {
      final db = DatabaseService.instance.db;
      final nowIso = DateTime.now().toIso8601String();

      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];
      if (ticketId != null && ticketId > 0) {
        whereClauses.add('id = ?');
        whereArgs.add(ticketId);
      } else if (orderNumber != null && orderNumber.isNotEmpty) {
        whereClauses.add('order_number = ?');
        whereArgs.add(orderNumber);
      } else if (orderId != null && orderId > 0) {
        whereClauses.add('order_id = ?');
        whereArgs.add(orderId);
      }

      if (whereClauses.isEmpty) return {'success': false, 'message': 'No ticket identifier provided.'};

      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Ready', 'updated_at': nowIso},
        where: whereClauses.join(' AND '),
        whereArgs: whereArgs,
      );

      final ticketRows = await db.query('kitchen_tickets', where: whereClauses.join(' AND '), whereArgs: whereArgs, limit: 1);
      if (ticketRows.isNotEmpty) {
        final r = ticketRows.first;
        final resolvedTicketId = r['id'] as int;
        final resolvedOrderId = r['order_id'] as int? ?? 0;
        final resolvedOrderNumber = r['order_number'] as String? ?? '';
        final ticketEvent = KitchenTicketEvent(
          ticketId: resolvedTicketId,
          orderId: resolvedOrderId,
          orderNumber: resolvedOrderNumber,
          orderType: r['order_type'] as String? ?? 'QuickSale',
          tableId: r['table_id'] as int?,
          tableName: r['table_name'] as String?,
          customerName: r['customer_name'] as String?,
          kitchenTicketStatus: 'Ready',
          receivedAt: DateTime.now(),
        );
        SocketService.instance.dispatchTicketReady(ticketEvent);

        PeerMeshSyncService.instance.broadcastEvent('KITCHEN_TICKET_UPDATED', {
          'ticket_id': resolvedTicketId,
          'order_id': resolvedOrderId,
          'order_number': resolvedOrderNumber,
          'status': 'Ready',
        });
      }

      return {'success': true, 'message': 'Ticket marked as Ready.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> markTicketPreparing(int? ticketId, {String? orderNumber, int? orderId}) async {
    try {
      final db = DatabaseService.instance.db;
      final nowIso = DateTime.now().toIso8601String();

      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];
      if (ticketId != null && ticketId > 0) {
        whereClauses.add('id = ?');
        whereArgs.add(ticketId);
      } else if (orderNumber != null && orderNumber.isNotEmpty) {
        whereClauses.add('order_number = ?');
        whereArgs.add(orderNumber);
      } else if (orderId != null && orderId > 0) {
        whereClauses.add('order_id = ?');
        whereArgs.add(orderId);
      }

      if (whereClauses.isEmpty) return {'success': false, 'message': 'No ticket identifier provided.'};

      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'KitchenIn', 'updated_at': nowIso},
        where: whereClauses.join(' AND '),
        whereArgs: whereArgs,
      );

      final ticketRows = await db.query('kitchen_tickets', where: whereClauses.join(' AND '), whereArgs: whereArgs, limit: 1);
      if (ticketRows.isNotEmpty) {
        final r = ticketRows.first;
        final resolvedTicketId = r['id'] as int;
        final resolvedOrderId = r['order_id'] as int? ?? 0;
        final resolvedOrderNumber = r['order_number'] as String? ?? '';
        final ticketEvent = KitchenTicketEvent(
          ticketId: resolvedTicketId,
          orderId: resolvedOrderId,
          orderNumber: resolvedOrderNumber,
          orderType: r['order_type'] as String? ?? 'QuickSale',
          tableId: r['table_id'] as int?,
          tableName: r['table_name'] as String?,
          customerName: r['customer_name'] as String?,
          kitchenTicketStatus: 'KitchenIn',
          receivedAt: DateTime.now(),
        );
        SocketService.instance.dispatchTicketCreated(ticketEvent);

        PeerMeshSyncService.instance.broadcastEvent('KITCHEN_TICKET_UPDATED', {
          'ticket_id': resolvedTicketId,
          'order_id': resolvedOrderId,
          'order_number': resolvedOrderNumber,
          'status': 'KitchenIn',
        });
      }

      return {'success': true, 'message': 'Ticket moved back to Preparing.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> closeTicket(int? ticketId, {String? orderNumber, int? orderId}) async {
    try {
      final db = DatabaseService.instance.db;
      final nowIso = DateTime.now().toIso8601String();

      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];
      if (ticketId != null && ticketId > 0) {
        whereClauses.add('id = ?');
        whereArgs.add(ticketId);
      } else if (orderNumber != null && orderNumber.isNotEmpty) {
        whereClauses.add('order_number = ?');
        whereArgs.add(orderNumber);
      } else if (orderId != null && orderId > 0) {
        whereClauses.add('order_id = ?');
        whereArgs.add(orderId);
      }

      if (whereClauses.isEmpty) return {'success': false, 'message': 'No ticket identifier provided.'};

      final ticketRows = await db.query('kitchen_tickets', where: whereClauses.join(' AND '), whereArgs: whereArgs, limit: 1);

      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': 'Closed', 'updated_at': nowIso},
        where: whereClauses.join(' AND '),
        whereArgs: whereArgs,
      );

      if (ticketRows.isNotEmpty) {
        final r = ticketRows.first;
        final resolvedTicketId = r['id'] as int;
        final resolvedOrderId = r['order_id'] as int? ?? 0;
        final resolvedOrderNumber = r['order_number'] as String? ?? '';
        final ticketEvent = KitchenTicketEvent(
          ticketId: resolvedTicketId,
          orderId: resolvedOrderId,
          orderNumber: resolvedOrderNumber,
          orderType: r['order_type'] as String? ?? 'QuickSale',
          tableId: r['table_id'] as int?,
          tableName: r['table_name'] as String?,
          customerName: r['customer_name'] as String?,
          kitchenTicketStatus: 'Closed',
          receivedAt: DateTime.now(),
        );
        SocketService.instance.dispatchTicketClosed(ticketEvent);

        PeerMeshSyncService.instance.broadcastEvent('KITCHEN_TICKET_UPDATED', {
          'ticket_id': resolvedTicketId,
          'order_id': resolvedOrderId,
          'order_number': resolvedOrderNumber,
          'status': 'Closed',
        });
      }

      return {'success': true, 'message': 'Ticket closed.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }
}
