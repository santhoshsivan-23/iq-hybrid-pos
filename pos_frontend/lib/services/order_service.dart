import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../data/floor_table_repository.dart';
import '../models/floor_table_model.dart';
import '../utils/kitchen_delta.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'receipt_auto_print.dart';
import 'socket_service.dart';
import 'terminal_service.dart';
import '../state/floor_plan_state.dart';

/// A kitchen print this terminal has claimed and now owes an answer for.
///
/// Held between the claim and the settle so the caller cannot lose track of a
/// batch it has taken — every one of these must end in
/// [OrderService.settleKitchenBatch], or the lines sit unprintable on the
/// server until the claim ages out.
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

  /// Overridable for tests; defaults to a plain client.
  http.Client client = http.Client();

  /// Headers that identify who is placing the order.
  ///
  /// The backend reads the user from this token rather than from the body, so
  /// an order cannot claim to have been rung up by someone else. It stays
  /// optional: the order still saves without a token, just unattributed.
  Future<Map<String, String>> _authedJsonHeaders() async {
    final token = await AuthService.instance.getToken();
    return {
      ...AppConstants.jsonHeaders,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  // ── Valid statuses ────────────────────────────────────────────
  static const String statusPending    = 'Pending';
  static const String statusKitchenIn  = 'KitchenIn';
  static const String statusPlaced     = 'Placed';
  static const String statusProcessing = 'Processing';
  static const String statusCompleted  = 'Completed';
  static const String statusCancelled  = 'Cancelled';

  /// Whether an order status represents an active, unclosed dining session.
  static bool isActiveStatus(String? status) {
    if (status == null) return false;
    final s = status.toLowerCase().trim();
    return s == 'kitchenin' ||
        s == 'pending' ||
        s == 'placed' ||
        s == 'processing';
  }

  /// Whether an order status represents a finalized (paid or voided) order.
  static bool isClosedStatus(String? status) {
    if (status == null) return false;
    final s = status.toLowerCase().trim();
    return s == 'completed' || s == 'cancelled' || s == 'canceled' || s == 'closed';
  }

  // ── Valid types ───────────────────────────────────────────────
  static const String typeQuickSale = 'QuickSale';
  static const String typeDineIn    = 'DineIn';

  // Which station rang an order — mirrors terminals.terminal_type.
  static const String terminalTypePrimary = 'Primary';
  static const String terminalTypeSub     = 'Sub';

  // ── Valid payment methods ─────────────────────────────────────
  /// Shown in the dashboard's Recent Orders table.
  static const List<String> paymentMethods = [
    'Cash',
    'Credit Card',
    'Debit Card',
    'UPI',
    'Wallet',
    'Other',
  ];

  /// The tenant this device belongs to.
  Future<String> _resolveBusinessId() async {
    final user = await AuthService.instance.getStoredUser();
    final id = user?.businessId.trim() ?? '';
    return id.isEmpty ? '100' : id;
  }

  Future<DocumentReference<Map<String, dynamic>>?> _findTableDocRef(
      String businessId, int id) async {
    final ref = PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(businessId)
        .collection('tables');
    final directDoc = ref.doc(id.toString());
    final directSnap = await directDoc.get();
    if (directSnap.exists) return directDoc;

    final qSnap = await ref.where('id', isEqualTo: id).get();
    if (qSnap.docs.isNotEmpty) return qSnap.docs.first.reference;

    final allDocs = await ref.get();
    for (final doc in allDocs.docs) {
      final docHash = (doc.id.hashCode.abs() % 900000) + 100000;
      if (docHash == id) return doc.reference;
    }
    return null;
  }

  Future<DocumentReference<Map<String, dynamic>>?> _findOrderDocRef(
      String businessId, dynamic orderId) async {
    if (orderId == null) return null;
    final ref = PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(businessId)
        .collection('orders');
    final directDoc = ref.doc(orderId.toString());
    final directSnap = await directDoc.get();
    if (directSnap.exists) return directDoc;

    var qSnap = await ref.where('id', isEqualTo: orderId).get();
    if (qSnap.docs.isNotEmpty) return qSnap.docs.first.reference;
    qSnap = await ref.where('id', isEqualTo: orderId.toString()).get();
    if (qSnap.docs.isNotEmpty) return qSnap.docs.first.reference;

    var qSnapOrd = await ref.where('order_id', isEqualTo: orderId).get();
    if (qSnapOrd.docs.isNotEmpty) return qSnapOrd.docs.first.reference;
    qSnapOrd = await ref.where('order_id', isEqualTo: orderId.toString()).get();
    if (qSnapOrd.docs.isNotEmpty) return qSnapOrd.docs.first.reference;

    var qSnapNum = await ref.where('order_number', isEqualTo: orderId.toString()).get();
    if (qSnapNum.docs.isNotEmpty) return qSnapNum.docs.first.reference;

    final parsedInt = int.tryParse(orderId.toString());
    final allDocs = await ref.get();
    for (final doc in allDocs.docs) {
      final docHash = doc.id.hashCode.abs() % 1000000;
      final docData = doc.data();
      if ((parsedInt != null && docHash == parsedInt) ||
          doc.id == orderId.toString() ||
          docData['order_number']?.toString() == orderId.toString()) {
        return doc.reference;
      }
    }
    return null;
  }

  // ── Local In-Flight / Placed Order Tracking ────────────────────
  static final Set<int> _locallyPlacedOrderIds = <int>{};

  /// Registers an order ID as placed/updated on THIS device instance.
  void registerLocalOrder(int orderId) {
    if (orderId > 0) {
      _locallyPlacedOrderIds.add(orderId);
      // Auto-expire after 60 seconds so future updates from external devices are not masked
      Future.delayed(const Duration(seconds: 60), () {
        _locallyPlacedOrderIds.remove(orderId);
      });
    }
  }

  /// Whether [orderId] was placed locally on this machine within the last 60 seconds.
  bool wasLocallyPlaced(int orderId) => _locallyPlacedOrderIds.contains(orderId);

  /// Resolves the canonical DocumentReference for a kitchen ticket by order ID or ticket ID.
  Future<DocumentReference<Map<String, dynamic>>?> _findKitchenTicketDocRef(
      String businessId, int orderId, {int? ticketId}) async {
    final ref = PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(businessId)
        .collection('kitchen_tickets');

    // 1. Check computed ticketId
    final expectedTicketId = (orderId + 1000) % 100000000;
    try {
      final doc1 = await ref.doc(expectedTicketId.toString()).get();
      if (doc1.exists) return doc1.reference;
    } catch (_) {}

    // 2. Check orderId as doc id
    try {
      final doc2 = await ref.doc(orderId.toString()).get();
      if (doc2.exists) return doc2.reference;
    } catch (_) {}

    // 3. Check explicit ticketId if given
    if (ticketId != null && ticketId > 0 && ticketId != expectedTicketId) {
      try {
        final doc3 = await ref.doc(ticketId.toString()).get();
        if (doc3.exists) return doc3.reference;
      } catch (_) {}
    }

    // 4. Query by order_id
    try {
      final q1 = await ref.where('order_id', isEqualTo: orderId).limit(1).get();
      if (q1.docs.isNotEmpty) return q1.docs.first.reference;
    } catch (_) {}

    try {
      final q2 = await ref.where('order_id', isEqualTo: orderId.toString()).limit(1).get();
      if (q2.docs.isNotEmpty) return q2.docs.first.reference;
    } catch (_) {}

    try {
      final q3 = await ref.where('orderId', isEqualTo: orderId).limit(1).get();
      if (q3.docs.isNotEmpty) return q3.docs.first.reference;
    } catch (_) {}

    return null;
  }

  // Helper to construct a canonical item key matching kitchen_delta.dart
  String _itemKey(Map<String, dynamic> item) {
    final prodId = item['product_id'] == null
        ? (item['id'] == null ? null : AppConstants.parseInt(item['id']))
        : AppConstants.parseInt(item['product_id']);
    final name = (item['product_name'] ?? item['name'] ?? 'Product').toString();
    final price = AppConstants.parseDouble(item['price']);
    return kitchenItemKey(prodId, name, price);
  }

  // ── Place Order ───────────────────────────────────────────────
  Future<Map<String, dynamic>> placeOrder({
    int? orderId,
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _placeOrderFirebase(
        orderId: orderId,
        businessId: businessId,
        items: items,
        subtotal: subtotal,
        discountType: discountType,
        discountValue: discountValue,
        discountAmount: discountAmount,
        taxPercentage: taxPercentage,
        taxAmount: taxAmount,
        grandTotal: grandTotal,
        orderStatus: orderStatus,
        floorId: floorId,
        floorName: floorName,
        tableId: tableId,
        tableName: tableName,
        orderType: orderType,
        customerName: customerName,
        paymentMethod: paymentMethod,
      );
    }
    return _placeOrderHttp(
      orderId: orderId,
      businessId: businessId,
      items: items,
      subtotal: subtotal,
      discountType: discountType,
      discountValue: discountValue,
      discountAmount: discountAmount,
      taxPercentage: taxPercentage,
      taxAmount: taxAmount,
      grandTotal: grandTotal,
      orderStatus: orderStatus,
      floorId: floorId,
      floorName: floorName,
      tableId: tableId,
      tableName: tableName,
      orderType: orderType,
      customerName: customerName,
      paymentMethod: paymentMethod,
    );
  }

  Future<Map<String, dynamic>> _placeOrderFirebase({
    int? orderId,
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
      final resolvedBusinessId = businessId ?? await _resolveBusinessId();
      final currentTerminal = TerminalService.instance.current ??
          await TerminalService.instance.loadStoredTerminal();
      final terminalId = currentTerminal?.id;
      final now = DateTime.now();
      final firestore = PosFirebaseService.instance.firestore;

      final ordersRef = firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders');

      // Check if updating an existing active order for this table or by orderId
      int? targetOrderId = (orderId != null && orderId > 0) ? orderId : null;
      if (targetOrderId == null && tableId != null && tableId > 0 && orderType == typeDineIn) {
        try {
          final tableDocRef = await _findTableDocRef(resolvedBusinessId, tableId);
          if (tableDocRef != null) {
            final tableDoc = await tableDocRef.get();
            if (tableDoc.exists) {
              final tData = tableDoc.data();
              final activeId = tData?['active_order_id'] ?? tData?['activeOrderId'];
              if (activeId != null) {
                final parsedActiveId = AppConstants.parseInt(activeId);
                if (parsedActiveId > 0) {
                  targetOrderId = parsedActiveId;
                }
              }
            }
          }
        } catch (_) {}
      }

      DocumentSnapshot<Map<String, dynamic>>? existingOrderDoc;
      if (targetOrderId != null && targetOrderId > 0) {
        try {
          final docRef = await _findOrderDocRef(resolvedBusinessId, targetOrderId);
          if (docRef != null) {
            final doc = await docRef.get();
            if (doc.exists) {
              final docData = doc.data() ?? {};
              final existingStatus = docData['order_status']?.toString() ?? '';
              if (existingStatus != statusCompleted && existingStatus != statusCancelled) {
                existingOrderDoc = doc;
              }
            }
          }
        } catch (_) {}
      }

      final prefix = orderType == typeDineIn ? 'DI' : 'QS';
      final dateStr =
          '${now.year.toString().substring(2)}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

      final int finalOrderId;
      final String orderNumber;
      final dynamic createdAt;
      final dynamic createdAtServer;
      final List<dynamic> existingBatches;
      final List<dynamic> existingSentItems;

      if (existingOrderDoc != null) {
        final existingData = existingOrderDoc.data() ?? {};
        finalOrderId = targetOrderId!;
        orderNumber = existingData['order_number']?.toString() ??
            existingData['orderNumber']?.toString() ??
            '$prefix-$dateStr-${(finalOrderId % 1000).toString().padLeft(3, '0')}';
        createdAt = existingData['created_at'] ?? now.toIso8601String();
        createdAtServer = existingData['createdAt'] ?? FieldValue.serverTimestamp();
        existingBatches = (existingData['kitchen_batches'] as List<dynamic>?) ?? [];
        existingSentItems = (existingData['kitchen_sent_items'] as List<dynamic>?) ?? [];
      } else {
        finalOrderId = targetOrderId ?? (now.millisecondsSinceEpoch % 100000000);
        orderNumber = '$prefix-$dateStr-${(finalOrderId % 1000).toString().padLeft(3, '0')}';
        createdAt = now.toIso8601String();
        createdAtServer = FieldValue.serverTimestamp();
        existingBatches = <Map<String, dynamic>>[];
        existingSentItems = <Map<String, dynamic>>[];
      }

      // Verify and associate product category on all items before saving
      final enrichedItems = <Map<String, dynamic>>[];
      Map<String, Map<String, dynamic>>? catalogProductMap;

      for (final rawItem in items) {
        final item = Map<String, dynamic>.from(rawItem);
        final rawCatName = item['category_name']?.toString().trim();
        final catId = item['category_id'];

        if (rawCatName == null || rawCatName.isEmpty || rawCatName == 'General' || catId == null) {
          if (catalogProductMap == null) {
            catalogProductMap = {};
            try {
              final prodsSnapshot = await firestore
                  .collection('businesses')
                  .doc(resolvedBusinessId)
                  .collection('products')
                  .get();
              for (final pDoc in prodsSnapshot.docs) {
                final pData = pDoc.data();
                final pId = pData['id']?.toString() ?? pDoc.id;
                final pName = (pData['name'] ?? '').toString().trim().toLowerCase();
                final pCatId = pData['category_id'] ?? pData['categoryId'];
                final pCatName = pData['category_name'] ?? pData['categoryName'];
                if (pCatName != null && pCatName.toString().trim().isNotEmpty) {
                  catalogProductMap[pId] = {'category_id': pCatId, 'category_name': pCatName.toString().trim()};
                  if (pName.isNotEmpty) {
                    catalogProductMap['name:$pName'] = {'category_id': pCatId, 'category_name': pCatName.toString().trim()};
                  }
                }
              }
            } catch (_) {}
          }

          final prodId = item['product_id']?.toString() ?? item['id']?.toString();
          final rawProdName = (item['product_name'] ?? item['name'] ?? '')
              .toString()
              .split('\n')
              .first
              .trim()
              .toLowerCase();

          final match = (prodId != null ? catalogProductMap[prodId] : null) ?? catalogProductMap['name:$rawProdName'];
          if (match != null) {
            item['category_id'] = item['category_id'] ?? match['category_id'];
            item['category_name'] = match['category_name'];
          }
        }

        if (item['category_name'] == null || item['category_name'].toString().trim().isEmpty) {
          item['category_name'] = 'General';
        }
        enrichedItems.add(item);
      }

      final orderData = <String, dynamic>{
        'id': finalOrderId,
        'order_id': finalOrderId,
        'order_number': orderNumber,
        'orderNumber': orderNumber,
        'business_id': resolvedBusinessId,
        'businessId': resolvedBusinessId,
        'terminal_id': terminalId,
        'terminal_name': currentTerminal?.terminalName,
        'terminal_type': currentTerminal?.terminalType,
        'items': enrichedItems,
        'item_count': enrichedItems.fold<int>(
          0,
          (acc, i) => acc + (AppConstants.parseInt(i['quantity']) > 0 ? AppConstants.parseInt(i['quantity']) : 1),
        ),
        'subtotal': subtotal,
        'discount_type': discountType,
        'discount_value': discountValue,
        'discount_amount': discountAmount,
        'tax_percentage': taxPercentage,
        'tax_amount': taxAmount,
        'grand_total': grandTotal,
        'order_status': orderStatus,
        'orderStatus': orderStatus,
        'floor_id': floorId,
        'floor_name': floorName,
        'table_id': tableId,
        'table_name': tableName,
        'order_type': orderType,
        'orderType': orderType,
        'customer_name': customerName,
        'payment_method': paymentMethod,
        'print_receipt': currentTerminal?.printReceipt ?? true,
        'created_at': createdAt,
        'createdAt': createdAtServer,
        'updated_at': now.toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
        'kitchen_batches': existingBatches,
        'kitchen_sent_items': existingSentItems,
      };

      await ordersRef.doc(finalOrderId.toString()).set(orderData);
      registerLocalOrder(finalOrderId);

      // If Dine-In table, update table status in Firestore and local SQLite cache
      if (tableId != null && tableId > 0) {
        final hasActive = (orderStatus == statusKitchenIn || orderStatus == statusPending);
        final tableUpdate = {
          'has_active_order': hasActive,
          'hasActiveOrder': hasActive,
          'active_order_id': hasActive ? finalOrderId : null,
          'activeOrderId': hasActive ? finalOrderId : null,
          'status': hasActive ? 'Reserved' : 'Available',
          'updated_at': now.toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        final tableDocRef = await _findTableDocRef(resolvedBusinessId, tableId);
        if (tableDocRef != null) {
          await tableDocRef.set(tableUpdate, SetOptions(merge: true));
        } else {
          await firestore
              .collection('businesses')
              .doc(resolvedBusinessId)
              .collection('tables')
              .doc(tableId.toString())
              .set(tableUpdate, SetOptions(merge: true));
        }

        try {
          final localTable = TableModel(
            id: tableId,
            floorId: floorId ?? 0,
            tableName: tableName ?? 'Table $tableId',
            hasActiveOrder: hasActive,
            activeOrderId: hasActive ? finalOrderId : null,
          );
          await FloorTableRepository.instance.upsertTablesLocally(
            resolvedBusinessId,
            [localTable],
          );
        } catch (_) {}
      }

      // Automatically generate or update kitchen ticket if order is in kitchen or pending
      if (orderStatus == statusKitchenIn || orderStatus == statusPending) {
        final ticketDocRef = await _findKitchenTicketDocRef(resolvedBusinessId, finalOrderId);
        final defaultTicketId = (finalOrderId + 1000) % 100000000;
        final targetRef = ticketDocRef ??
            firestore
                .collection('businesses')
                .doc(resolvedBusinessId)
                .collection('kitchen_tickets')
                .doc(defaultTicketId.toString());

        final existingTicketDoc = await targetRef.get();
        final existingTicket = existingTicketDoc.data() ?? {};
        final ticketId = existingTicket['ticket_id'] ??
            existingTicket['ticketId'] ??
            (int.tryParse(targetRef.id) ?? defaultTicketId);

        final ticketData = <String, dynamic>{
          'ticket_id': ticketId,
          'ticketId': ticketId,
          'order_id': finalOrderId,
          'orderId': finalOrderId,
          'order_number': orderNumber,
          'order_type': orderType,
          'table_id': tableId,
          'table_name': tableName,
          'customer_name': customerName,
          'terminal_id': terminalId,
          'items': enrichedItems, // Accurately reflects current items including reductions/voids
          'item_count': enrichedItems.fold<int>(
            0,
            (acc, i) => acc + (AppConstants.parseInt(i['quantity']) > 0 ? AppConstants.parseInt(i['quantity']) : 1),
          ),
          'grand_total': grandTotal,
          // When Kitchen In is triggered or order is placed in kitchen, ticket is ALWAYS active/reopened to KitchenIn
          'kitchen_ticket_status': 'KitchenIn',
          'kitchenTicketStatus': 'KitchenIn',
          'created_at': existingTicket['created_at'] ?? now.toIso8601String(),
          'createdAt': existingTicket['createdAt'] ?? FieldValue.serverTimestamp(),
          'updated_at': now.toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        await targetRef.set(ticketData, SetOptions(merge: false));

        // Clean up any duplicate ticket documents for this order
        try {
          final dupes = await firestore
              .collection('businesses')
              .doc(resolvedBusinessId)
              .collection('kitchen_tickets')
              .where('order_id', isEqualTo: finalOrderId)
              .get();
          for (final d in dupes.docs) {
            if (d.id != targetRef.id) {
              await d.reference.delete();
            }
          }
        } catch (_) {}
      }

      // If completed immediately (e.g. QuickSale completed upon placement), pre-aggregate into daily_summaries
      if (orderStatus == statusCompleted) {
        await recordOrderInDailySummary(resolvedBusinessId, orderData);
      }

      return {
        'success': true,
        'message': 'Order placed successfully.',
        'order': orderData,
        'order_id': finalOrderId,
        'orderId': finalOrderId,
        'order_number': orderNumber,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error creating order in Firestore: $e',
      };
    }
  }

  /// Atomically aggregates completed orders into daily_summaries/{YYYY-MM-DD}
  /// for instant (<100ms, 2-read) dashboard loading.
  Future<void> recordOrderInDailySummary(
    String businessId,
    Map<String, dynamic> order,
  ) async {
    try {
      final firestore = PosFirebaseService.instance.firestore;
      final createdAtRaw = order['created_at'] ?? order['createdAt'];
      String dateStr = '';
      String hourStr = '00';

      if (createdAtRaw is String && createdAtRaw.length >= 10) {
        dateStr = createdAtRaw.substring(0, 10);
        if (createdAtRaw.length >= 13 && createdAtRaw.contains('T')) {
          final timePart = createdAtRaw.split('T')[1];
          if (timePart.length >= 2) {
            hourStr = timePart.substring(0, 2);
          }
        }
      } else {
        final now = DateTime.now();
        dateStr =
            '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        hourStr = now.hour.toString().padLeft(2, '0');
      }

      final summaryRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('daily_summaries')
          .doc(dateStr);

      final grandTotal = AppConstants.parseDouble(order['grand_total'] ?? order['grandTotal']);
      final subtotal = AppConstants.parseDouble(order['subtotal'] ?? grandTotal);
      final discountAmount = AppConstants.parseDouble(order['discount_amount'] ?? order['discountAmount']);
      final taxAmount = AppConstants.parseDouble(order['tax_amount'] ?? order['taxAmount']);
      final netSales = (subtotal - discountAmount) > 0 ? (subtotal - discountAmount) : (grandTotal - taxAmount);
      final paymentMethod = order['payment_method']?.toString() ?? 'Cash';
      final orderType = order['order_type']?.toString() ?? 'QuickSale';

      final itemsRaw = order['items'];
      final List<Map<String, dynamic>> items = [];
      if (itemsRaw is List) {
        for (final it in itemsRaw) {
          if (it is Map) {
            items.add(Map<String, dynamic>.from(it));
          }
        }
      }

      final docSnap = await summaryRef.get();
      Map<String, dynamic> current = {};
      if (docSnap.exists) {
        current = docSnap.data() ?? {};
      }

      final curTotalSales = AppConstants.parseDouble(current['total_sales'] ?? current['totalSales']);
      final curTotalRevenue = AppConstants.parseDouble(current['total_revenue'] ?? current['totalRevenue']);
      final curTotalOrders = AppConstants.parseInt(current['total_orders'] ?? current['totalOrders']);
      final curCompletedOrders = AppConstants.parseInt(current['completed_orders'] ?? current['completedOrders']);
      final curTotalDiscount = AppConstants.parseDouble(current['total_discount'] ?? current['totalDiscount']);
      final curTotalTax = AppConstants.parseDouble(current['total_tax'] ?? current['totalTax']);
      final curNetSales = AppConstants.parseDouble(current['net_sales'] ?? current['netSales']);

      final newTotalSales = curTotalSales + grandTotal;
      final newTotalRevenue = curTotalRevenue + grandTotal;
      final newTotalOrders = curTotalOrders + 1;
      final newCompletedOrders = curCompletedOrders + 1;
      final newTotalDiscount = curTotalDiscount + discountAmount;
      final newTotalTax = curTotalTax + taxAmount;
      final newNetSales = curNetSales + netSales;
      final newAvgOrderValue = newCompletedOrders > 0 ? (newTotalSales / newCompletedOrders) : 0.0;
      final newDiscountRate = newTotalSales > 0 ? ((newTotalDiscount / newTotalSales) * 100) : 0.0;
      final newTaxRate = newNetSales > 0 ? ((newTotalTax / newNetSales) * 100) : 0.0;

      // Hourly aggregation
      final Map<String, dynamic> salesByHour = Map<String, dynamic>.from(current['sales_by_hour'] ?? {});
      final curHourSales = AppConstants.parseDouble(salesByHour[hourStr]);
      salesByHour[hourStr] = curHourSales + grandTotal;

      final Map<String, dynamic> ordersByHour = Map<String, dynamic>.from(current['orders_by_hour'] ?? {});
      final curHourOrders = AppConstants.parseInt(ordersByHour[hourStr]);
      ordersByHour[hourStr] = curHourOrders + 1;

      // Payment method breakdown
      final Map<String, dynamic> paymentMethods = Map<String, dynamic>.from(current['payment_methods'] ?? {});
      final curPayRaw = paymentMethods[paymentMethod];
      double curPayAmount = 0.0;
      int curPayCount = 0;
      if (curPayRaw is num) {
        curPayAmount = curPayRaw.toDouble();
        curPayCount = 1;
      } else if (curPayRaw is Map) {
        curPayAmount = AppConstants.parseDouble(curPayRaw['amount'] ?? curPayRaw['revenue'] ?? curPayRaw['total_amount']);
        curPayCount = AppConstants.parseInt(curPayRaw['count'] ?? curPayRaw['order_count'] ?? curPayRaw['transaction_count']);
      }
      paymentMethods[paymentMethod] = {
        'amount': curPayAmount + grandTotal,
        'revenue': curPayAmount + grandTotal,
        'total_amount': curPayAmount + grandTotal,
        'count': curPayCount + 1,
        'order_count': curPayCount + 1,
        'transaction_count': curPayCount + 1,
      };

      // Order type breakdown
      final Map<String, dynamic> orderTypes = Map<String, dynamic>.from(current['order_types'] ?? {});
      final curTypeRaw = orderTypes[orderType];
      double curTypeAmount = 0.0;
      int curTypeCount = 0;
      if (curTypeRaw is num) {
        curTypeAmount = curTypeRaw.toDouble();
        curTypeCount = 1;
      } else if (curTypeRaw is Map) {
        curTypeAmount = AppConstants.parseDouble(curTypeRaw['amount'] ?? curTypeRaw['revenue'] ?? curTypeRaw['total_amount']);
        curTypeCount = AppConstants.parseInt(curTypeRaw['count'] ?? curTypeRaw['order_count'] ?? curTypeRaw['transaction_count']);
      }
      orderTypes[orderType] = {
        'amount': curTypeAmount + grandTotal,
        'revenue': curTypeAmount + grandTotal,
        'total_amount': curTypeAmount + grandTotal,
        'count': curTypeCount + 1,
        'order_count': curTypeCount + 1,
        'transaction_count': curTypeCount + 1,
      };

      // Top products map accumulation
      final Map<String, Map<String, dynamic>> productMap = {};
      final existingTopProducts = current['top_products'];
      if (existingTopProducts is List) {
        for (final p in existingTopProducts) {
          if (p is Map) {
            final name = p['name']?.toString() ?? p['product_name']?.toString() ?? '';
            if (name.isNotEmpty) {
              final u = AppConstants.parseInt(p['units_sold'] ?? p['unitsSold'] ?? p['total_units_sold']);
              final r = AppConstants.parseDouble(p['revenue'] ?? p['total_sales'] ?? p['total_sales_value']);
              productMap[name] = {
                'id': p['id'] ?? p['product_id'],
                'name': name,
                'product_name': name,
                'units_sold': u,
                'total_units_sold': u,
                'revenue': r,
                'total_sales': r,
                'total_sales_value': r,
                'image_url': p['image_url'] ?? p['imageUrl'] ?? '',
                'category_name': p['category_name'] ?? p['categoryName'] ?? '',
              };
            }
          }
        }
      }

      for (final item in items) {
        final name = item['product_name']?.toString() ?? item['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final qty = AppConstants.parseInt(item['quantity']) > 0 ? AppConstants.parseInt(item['quantity']) : 1;
        final price = AppConstants.parseDouble(item['price']);
        final rev = AppConstants.parseDouble(item['total'] ?? item['subtotal']) > 0
            ? AppConstants.parseDouble(item['total'] ?? item['subtotal'])
            : (price * qty);
        final img = item['image_url']?.toString() ?? item['image']?.toString() ?? '';
        final cat = item['category_name']?.toString() ?? item['category']?.toString() ?? 'General';

        if (productMap.containsKey(name)) {
          final existing = productMap[name]!;
          final newQty = (existing['units_sold'] as int) + qty;
          final newRev = (existing['revenue'] as double) + rev;
          productMap[name] = {
            ...existing,
            'units_sold': newQty,
            'total_units_sold': newQty,
            'revenue': newRev,
            'total_sales': newRev,
            'total_sales_value': newRev,
            if (img.isNotEmpty) 'image_url': img,
          };
        } else {
          productMap[name] = {
            'id': item['product_id'] ?? item['id'] ?? name.hashCode.abs() % 100000,
            'name': name,
            'product_name': name,
            'units_sold': qty,
            'total_units_sold': qty,
            'revenue': rev,
            'total_sales': rev,
            'total_sales_value': rev,
            'image_url': img,
            'category_name': cat,
          };
        }
      }

      final sortedTopProducts = productMap.values.toList()
        ..sort((a, b) => (b['units_sold'] as int).compareTo(a['units_sold'] as int));

      // Category breakdown map
      final Map<String, Map<String, dynamic>> categoryMap = {};
      final existingCatSales = current['category_sales'];
      if (existingCatSales is Map) {
        existingCatSales.forEach((k, v) {
          if (v is Map) {
            categoryMap[k.toString()] = Map<String, dynamic>.from(v);
          }
        });
      }

      for (final item in items) {
        var catName = item['category_name']?.toString().trim();
        var catId = item['category_id'];
        final qty = AppConstants.parseInt(item['quantity']) > 0 ? AppConstants.parseInt(item['quantity']) : 1;
        final price = AppConstants.parseDouble(item['price']);
        final rev = AppConstants.parseDouble(item['total'] ?? item['subtotal']) > 0
            ? AppConstants.parseDouble(item['total'] ?? item['subtotal'])
            : (price * qty);

        catName = (catName != null && catName.isNotEmpty) ? catName : 'General';
        final curCat = categoryMap[catName];
        final curCatSales = curCat != null ? AppConstants.parseDouble(curCat['sales'] ?? curCat['revenue'] ?? curCat['total_sales_value']) : 0.0;
        final curCatOrders = curCat != null ? AppConstants.parseInt(curCat['orders'] ?? curCat['orders_count'] ?? curCat['order_count']) : 0;
        final curCatUnits = curCat != null ? AppConstants.parseInt(curCat['units_sold'] ?? curCat['total_units_sold']) : 0;

        categoryMap[catName] = {
          'category_name': catName,
          'category_id': curCat?['category_id'] ?? catId ?? 0,
          'sales': curCatSales + rev,
          'sales_amount': curCatSales + rev,
          'revenue': curCatSales + rev,
          'total_sales_value': curCatSales + rev,
          'orders': curCatOrders + 1,
          'orders_count': curCatOrders + 1,
          'order_count': curCatOrders + 1,
          'units_sold': curCatUnits + qty,
          'total_units_sold': curCatUnits + qty,
          'color': curCat?['color'] ?? '#FF5722',
        };
      }

      categoryMap.forEach((k, v) {
        final catSales = AppConstants.parseDouble(v['sales']);
        v['share'] = newTotalSales > 0 ? ((catSales / newTotalSales) * 100) : 0.0;
      });

      // Recent orders rolling list (capped at 20)
      final List<dynamic> recentOrders = (current['recent_orders'] as List<dynamic>? ?? []).toList();
      recentOrders.removeWhere((o) => (o is Map) && (o['id'] == order['id'] || o['order_id'] == order['id']));
      recentOrders.insert(0, {
        'id': order['id'] ?? order['order_id'] ?? (DateTime.now().millisecondsSinceEpoch % 1000000),
        'order_number': order['order_number'] ?? 'QS-${order['id'] ?? '1'}',
        'customer_name': order['customer_name'] ?? 'Walk-in Customer',
        'order_type': order['order_type'] ?? 'QuickSale',
        'grand_total': grandTotal,
        'payment_method': order['payment_method'] ?? 'Cash',
        'order_status': 'Completed',
        'created_at': order['created_at'] ?? DateTime.now().toIso8601String(),
        'items_count': items.length,
      });
      if (recentOrders.length > 20) {
        recentOrders.removeRange(20, recentOrders.length);
      }

      final summaryData = {
        'date': dateStr,
        'total_sales': newTotalSales,
        'totalSales': newTotalSales,
        'total_revenue': newTotalRevenue,
        'totalRevenue': newTotalRevenue,
        'total_orders': newTotalOrders,
        'totalOrders': newTotalOrders,
        'completed_orders': newCompletedOrders,
        'completedOrders': newCompletedOrders,
        'total_discount': newTotalDiscount,
        'totalDiscount': newTotalDiscount,
        'total_tax': newTotalTax,
        'totalTax': newTotalTax,
        'net_sales': newNetSales,
        'netSales': newNetSales,
        'avg_order_value': newAvgOrderValue,
        'avgOrderValue': newAvgOrderValue,
        'discount_rate': newDiscountRate,
        'discountRate': newDiscountRate,
        'tax_rate': newTaxRate,
        'taxRate': newTaxRate,
        'sales_by_hour': salesByHour,
        'orders_by_hour': ordersByHour,
        'payment_methods': paymentMethods,
        'order_types': orderTypes,
        'top_products': sortedTopProducts,
        'category_sales': categoryMap,
        'recent_orders': recentOrders,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await summaryRef.set(summaryData, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[OrderService] Error recording daily summary pre-aggregation: $e');
    }
  }

  Future<Map<String, dynamic>> _placeOrderHttp({
    int? orderId,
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
      final uri = Uri.parse('${AppConstants.baseUrl}/api/orders');
      final currentTerminal = TerminalService.instance.current ??
          await TerminalService.instance.loadStoredTerminal();
      final terminalId = currentTerminal?.id;
      final resolvedBusinessId = businessId ?? await _resolveBusinessId();
      final response = await client
          .post(
            uri,
            headers: await _authedJsonHeaders(),
            body: jsonEncode({
              if (orderId != null && orderId > 0) 'order_id': orderId,
              'business_id':    resolvedBusinessId,
              'terminal_id':    terminalId,
              'terminal_name':  currentTerminal?.terminalName,
              'terminal_type':  currentTerminal?.terminalType,
              'items':          items,
              'subtotal':       subtotal,
              'discount_type':  discountType,
              'discount_value': discountValue,
              'discount_amount': discountAmount,
              'tax_percentage': taxPercentage,
              'tax_amount':     taxAmount,
              'grand_total':    grandTotal,
              'order_status':   orderStatus,
              'floor_id':       floorId,
              'floor_name':     floorName,
              'table_id':       tableId,
              'table_name':     tableName,
              'order_type':     orderType,
              'customer_name':  customerName,
              'payment_method': paymentMethod,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final respOrdId = AppConstants.parseInt(body['order_id'] ?? body['orderId'] ?? body['id']);
      if (respOrdId > 0) {
        registerLocalOrder(respOrdId);
      }
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Get Orders ────────────────────────────────────────────────
  Future<Map<String, dynamic>> getOrders({
    int page       = 1,
    int limit      = 40,
    String status  = '',
    int? floorId,
    int? tableId,
    String orderType = '',
    String startDate = '',
    String endDate   = '',
    String terminalType = '',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getOrdersFirebase(
        page: page,
        limit: limit,
        status: status,
        floorId: floorId,
        tableId: tableId,
        orderType: orderType,
        startDate: startDate,
        endDate: endDate,
        terminalType: terminalType,
      );
    }
    return _getOrdersHttp(
      page: page,
      limit: limit,
      status: status,
      floorId: floorId,
      tableId: tableId,
      orderType: orderType,
      startDate: startDate,
      endDate: endDate,
      terminalType: terminalType,
    );
  }

  Future<Map<String, dynamic>> _getOrdersFirebase({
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
      final resolvedBusinessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final querySnapshot = await firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .get();

      var orders = querySnapshot.docs.map((d) {
        final data = d.data();
        return {
          ...data,
          'id': data['id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
          'order_id': data['order_id'] ?? data['id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
        };
      }).toList();

      if (status.isNotEmpty) {
        orders = orders
            .where((o) => (o['order_status']?.toString().toLowerCase()) == status.toLowerCase())
            .toList();
      }
      if (floorId != null) {
        orders = orders.where((o) => o['floor_id'] == floorId).toList();
      }
      if (tableId != null) {
        orders = orders.where((o) => o['table_id'] == tableId).toList();
      }
      if (orderType.isNotEmpty) {
        orders = orders
            .where((o) => (o['order_type']?.toString().toLowerCase()) == orderType.toLowerCase())
            .toList();
      }
      if (startDate.isNotEmpty) {
        orders = orders.where((o) {
          final createdAt = o['created_at']?.toString() ?? '';
          return createdAt.compareTo(startDate) >= 0;
        }).toList();
      }
      if (endDate.isNotEmpty) {
        orders = orders.where((o) {
          final createdAt = o['created_at']?.toString() ?? '';
          return createdAt.compareTo('$endDate\uFFFF') <= 0;
        }).toList();
      }
      if (terminalType.isNotEmpty) {
        orders = orders
            .where((o) => (o['terminal_type']?.toString().toLowerCase()) == terminalType.toLowerCase())
            .toList();
      }

      orders.sort((a, b) {
        final aCreated = a['created_at']?.toString() ?? '';
        final bCreated = b['created_at']?.toString() ?? '';
        return bCreated.compareTo(aCreated);
      });

      final total = orders.length;
      final totalPages = limit > 0 ? (total / limit).ceil() : 1;

      List<dynamic> pagedOrders = orders;
      if (limit > 0) {
        final startIndex = (page - 1) * limit;
        if (startIndex >= total) {
          pagedOrders = [];
        } else {
          final endIndex = (startIndex + limit) > total ? total : (startIndex + limit);
          pagedOrders = orders.sublist(startIndex, endIndex);
        }
      }

      return {
        'success': true,
        'orders': pagedOrders,
        'pagination': {
          'total': total,
          'page': page,
          'limit': limit,
          'totalPages': totalPages,
        },
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error reading orders from Firestore: $e',
        'orders': [],
      };
    }
  }

  Future<Map<String, dynamic>> _getOrdersHttp({
    int page       = 1,
    int limit      = 40,
    String status  = '',
    int? floorId,
    int? tableId,
    String orderType = '',
    String startDate = '',
    String endDate   = '',
    String terminalType = '',
  }) async {
    try {
      final qParams = <String>[
        'page=$page',
        'limit=$limit',
        if (status.isNotEmpty)    'status=$status',
        if (floorId != null)      'floor_id=$floorId',
        if (tableId != null)      'table_id=$tableId',
        if (orderType.isNotEmpty) 'order_type=$orderType',
        if (startDate.isNotEmpty) 'start_date=$startDate',
        if (endDate.isNotEmpty)   'end_date=$endDate',
        if (terminalType.isNotEmpty) 'terminal_type=$terminalType',
      ];
      final uri      = Uri.parse('${AppConstants.baseUrl}/api/orders?${qParams.join("&")}');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body     = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'orders': [],
      };
    }
  }

  // ── Get Single Order ──────────────────────────────────────────
  Future<Map<String, dynamic>> getOrderById(int orderId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getOrderByIdFirebase(orderId);
    }
    return _getOrderByIdHttp(orderId);
  }

  Future<Map<String, dynamic>> _getOrderByIdFirebase(int orderId) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final doc = await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString())
          .get();

      if (!doc.exists) {
        return {'success': false, 'message': 'Order not found.'};
      }

      final data = doc.data() ?? {};
      return {
        'success': true,
        'order': {
          ...data,
          'id': data['id'] ?? orderId,
          'order_id': data['order_id'] ?? orderId,
        },
      };
    } catch (e) {
      return {'success': false, 'message': 'Error fetching order: $e'};
    }
  }

  Future<Map<String, dynamic>> _getOrderByIdHttp(int orderId) async {
    try {
      final uri      = Uri.parse('${AppConstants.baseUrl}/api/orders/$orderId');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body     = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Order Stats ───────────────────────────────────────────────
  Future<Map<String, dynamic>> getOrderStats() async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getOrderStatsFirebase();
    }
    return _getOrderStatsHttp();
  }

  Future<Map<String, dynamic>> _getOrderStatsFirebase() async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final querySnapshot = await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .get();

      int all = 0;
      int completed = 0;
      int pending = 0;
      int cancelled = 0;

      for (final doc in querySnapshot.docs) {
        all++;
        final status = doc.data()['order_status']?.toString();
        if (status == statusCompleted) {
          completed++;
        } else if (status == statusPending || status == statusKitchenIn) {
          pending++;
        } else if (status == statusCancelled) {
          cancelled++;
        }
      }

      return {
        'success': true,
        'stats': {
          'all': all,
          'completed': completed,
          'pending': pending,
          'cancelled': cancelled,
        },
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error fetching order stats: $e',
        'stats': {'all': 0, 'completed': 0, 'pending': 0, 'cancelled': 0},
      };
    }
  }

  Future<Map<String, dynamic>> _getOrderStatsHttp() async {
    try {
      final uri      = Uri.parse('${AppConstants.baseUrl}/api/orders/stats');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body     = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'stats': {'all': 0, 'completed': 0, 'pending': 0, 'cancelled': 0},
      };
    }
  }

  // ── Delete Cancelled Orders ───────────────────────────────────
  Future<Map<String, dynamic>> deleteCancelledOrders() async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _deleteCancelledOrdersFirebase();
    }
    return _deleteCancelledOrdersHttp();
  }

  Future<Map<String, dynamic>> _deleteCancelledOrdersFirebase() async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final query = await firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .where('order_status', isEqualTo: statusCancelled)
          .get();

      final batch = firestore.batch();
      for (final doc in query.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      return {
        'success': true,
        'message': 'Cancelled orders permanently deleted.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error deleting cancelled orders: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _deleteCancelledOrdersHttp() async {
    try {
      final uri      = Uri.parse('${AppConstants.baseUrl}/api/orders/cancelled');
      final response = await client.delete(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body     = jsonDecode(response.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Convenience Order Queries ─────────────────────────────────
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
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getActiveOrderForTableFirebase(tableId);
    }
    return _getActiveOrderForTableHttp(tableId);
  }

  Future<Map<String, dynamic>?> _getActiveOrderForTableFirebase(int tableId) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();

      // 1. Check in-memory FloorPlanState first
      final memoryTable = FloorPlanState.instance.tableById(tableId);
      if (memoryTable != null &&
          memoryTable.status.toLowerCase() == 'available' &&
          !memoryTable.hasActiveOrder &&
          (memoryTable.activeOrderId == null || memoryTable.activeOrderId! <= 0)) {
        return null;
      }

      // 2. Check the table document in Firestore
      final tableRef = await _findTableDocRef(resolvedBusinessId, tableId);
      dynamic rawActiveId;
      int? activeOrderId;
      bool hasActiveOrder = false;
      String tableStatus = 'available';

      if (tableRef != null) {
        final tableSnap = await tableRef.get();
        if (tableSnap.exists) {
          final tData = tableSnap.data() ?? {};
          tableStatus = (tData['status']?.toString() ?? 'Available').toLowerCase();
          rawActiveId = tData['active_order_id'] ?? tData['activeOrderId'];
          if (rawActiveId != null &&
              rawActiveId.toString().trim().isNotEmpty &&
              rawActiveId.toString() != '0') {
            activeOrderId = int.tryParse(rawActiveId.toString()) ??
                (rawActiveId.toString().hashCode.abs() % 1000000);
          }
          hasActiveOrder = tData['has_active_order'] == true ||
              tData['hasActiveOrder'] == true ||
              tData['has_active_order'] == 1 ||
              tData['has_active_order'] == '1' ||
              tableStatus == 'occupied' ||
              tableStatus == 'reserved' ||
              (activeOrderId != null && activeOrderId > 0);
        }
      }

      // If the table is Available and has no active order flag, return null
      if (tableStatus == 'available' && !hasActiveOrder && (activeOrderId == null || activeOrderId <= 0)) {
        return null;
      }

      // 3. If the table points to a specific active order, verify that order
      if (rawActiveId != null || (activeOrderId != null && activeOrderId > 0)) {
        final orderDocRef = await _findOrderDocRef(resolvedBusinessId, rawActiveId ?? activeOrderId);
        if (orderDocRef != null) {
          final orderSnap = await orderDocRef.get();
          if (orderSnap.exists) {
            final orderData = orderSnap.data() ?? {};
            final orderStatus = (orderData['order_status'] ?? orderData['orderStatus'])?.toString().toLowerCase() ?? '';
            // If the order is Completed or Cancelled, it's NOT an active order!
            if (isClosedStatus(orderStatus)) {
              final tableUpdate = {
                'has_active_order': false,
                'hasActiveOrder': false,
                'active_order_id': null,
                'activeOrderId': null,
                'active_order_number': null,
                'activeOrderNumber': null,
                'status': 'Available',
                'updated_at': DateTime.now().toIso8601String(),
                'updatedAt': FieldValue.serverTimestamp(),
              };
              if (tableRef != null) {
                await tableRef.set(tableUpdate, SetOptions(merge: true));
              }
              await FloorPlanState.instance.onTableReleased(tableId: tableId);
              return null;
            }

            if (isActiveStatus(orderStatus)) {
              final resolvedId = AppConstants.parseInt(orderData['id'] ?? orderData['order_id']) > 0
                  ? AppConstants.parseInt(orderData['id'] ?? orderData['order_id'])
                  : (activeOrderId ?? (int.tryParse(orderData['order_number']?.toString() ?? '') ?? (orderSnap.id.hashCode.abs() % 1000000)));

              return {
                ...orderData,
                'id': resolvedId,
                'order_id': resolvedId,
                'order_number': orderData['order_number'] ?? orderData['orderNumber'] ?? 'ORD-$resolvedId',
              };
            }
          }
        }
      }

      // 4. Fallback: query active orders for this table directly
      if (hasActiveOrder || tableStatus != 'available') {
        final firestore = PosFirebaseService.instance.firestore;
        final ordersCol = firestore
            .collection('businesses')
            .doc(resolvedBusinessId)
            .collection('orders');

        final queries = [
          ordersCol.where('table_id', isEqualTo: tableId).limit(5),
          ordersCol.where('table_id', isEqualTo: tableId.toString()).limit(5),
        ];

        for (final q in queries) {
          try {
            final snap = await q.get();
            for (final doc in snap.docs) {
              final data = doc.data();
              final st = (data['order_status'] ?? data['orderStatus'])?.toString().toLowerCase() ?? '';
              if (isActiveStatus(st)) {
                final resolvedId = AppConstants.parseInt(data['id'] ?? data['order_id']) > 0
                    ? AppConstants.parseInt(data['id'] ?? data['order_id'])
                    : (int.tryParse(data['order_number']?.toString() ?? '') ?? (doc.id.hashCode.abs() % 1000000));
                return {
                  ...data,
                  'id': resolvedId,
                  'order_id': resolvedId,
                  'order_number': data['order_number'] ?? data['orderNumber'] ?? 'ORD-$resolvedId',
                };
              }
            }
          } catch (_) {}
        }
      }

      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _getActiveOrderForTableHttp(int tableId) async {
    try {
      final memoryTable = FloorPlanState.instance.tableById(tableId);
      if (memoryTable != null &&
          memoryTable.status.toLowerCase() == 'available' &&
          !memoryTable.hasActiveOrder &&
          (memoryTable.activeOrderId == null || memoryTable.activeOrderId! <= 0)) {
        return null;
      }
      final res = await getOrders(
        tableId: tableId,
        status: statusKitchenIn,
        orderType: typeDineIn,
        limit: 1,
      );
      if (res['success'] == true) {
        final orders = res['orders'] as List<dynamic>? ?? [];
        if (orders.isNotEmpty) {
          final first = orders.first as Map<String, dynamic>;
          final st = (first['order_status'] ?? first['orderStatus'])?.toString().toLowerCase() ?? '';
          if (isActiveStatus(st)) {
            return first;
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Ensures a synchronized kitchen ticket exists in Firestore for an active order
  /// (used for Smart Ordering and Subterminal real-time order synchronization).
  Future<void> ensureKitchenTicketForOrder({
    required String businessId,
    required Map<String, dynamic> orderData,
  }) async {
    try {
      final firestore = PosFirebaseService.instance.firestore;
      final rawOrderId = orderData['id'] ?? orderData['order_id'];
      final orderNumber = (orderData['order_number'] ?? orderData['orderNumber'])?.toString() ?? '';
      int resolvedOrderId = AppConstants.parseInt(rawOrderId);
      if (resolvedOrderId <= 0) {
        resolvedOrderId = int.tryParse(orderNumber) ??
            (orderData['doc_id']?.toString().hashCode.abs() ?? 0) % 1000000;
      }
      if (resolvedOrderId <= 0) return;

      final existingTicketRef = await _findKitchenTicketDocRef(businessId, resolvedOrderId);
      final defaultTicketId = (resolvedOrderId + 1000) % 100000000;
      final targetRef = existingTicketRef ??
          firestore
              .collection('businesses')
              .doc(businessId)
              .collection('kitchen_tickets')
              .doc((orderNumber.isNotEmpty ? orderNumber : defaultTicketId.toString()));

      final snap = await targetRef.get();
      if (snap.exists) {
        final existing = snap.data() ?? {};
        final existingStatus = (existing['kitchen_ticket_status'] ?? existing['kitchenTicketStatus'])?.toString();
        // If ticket already exists and is active, avoid duplicate overwrites
        if (existingStatus == 'KitchenIn' || existingStatus == 'Ready') {
          return;
        }
      }

      final itemsRaw = orderData['items'] as List<dynamic>? ?? [];
      final enrichedItems = itemsRaw.map((i) => Map<String, dynamic>.from(i as Map)).toList();

      final ticketData = <String, dynamic>{
        'ticket_id': resolvedOrderId,
        'ticketId': resolvedOrderId,
        'order_id': resolvedOrderId,
        'orderId': resolvedOrderId,
        'order_number': orderNumber,
        'order_type': orderData['order_type'] ?? 'DineIn',
        'table_id': orderData['table_id'],
        'table_name': orderData['table_name'],
        'customer_name': orderData['customer_name'] ?? 'Guest',
        'terminal_name': orderData['terminal_name'] ?? 'Smart Ordering',
        'terminal_type': orderData['terminal_type'] ?? 'SmartOrdering',
        'items': enrichedItems,
        'item_count': enrichedItems.fold<int>(
          0,
          (acc, i) => acc + (AppConstants.parseInt(i['quantity']) > 0 ? AppConstants.parseInt(i['quantity']) : 1),
        ),
        'grand_total': AppConstants.parseDouble(orderData['grand_total']),
        'kitchen_ticket_status': 'KitchenIn',
        'kitchenTicketStatus': 'KitchenIn',
        'created_at': DateTime.now().toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await targetRef.set(ticketData, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[OrderService] ensureKitchenTicketForOrder warning: $e');
    }
  }

  /// Mirrors an external order (e.g. from Subterminal via Socket.IO) into
  /// Cloud Firestore so that all connected devices stay in sync.
  Future<void> syncExternalOrderToFirebase(OrderEvent event, Map<String, dynamic> rawData) async {
    if (!AppConstants.useFirebaseBackend || !PosFirebaseService.instance.isInitialized) return;
    try {
      final businessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final now = DateTime.now();

      registerLocalOrder(event.orderId);

      final ordersRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('orders');

      final itemsRaw = (rawData['items'] as List<dynamic>?) ?? [];
      final items = itemsRaw.map((i) => Map<String, dynamic>.from(i as Map)).toList();

      final orderDocData = <String, dynamic>{
        'id': event.orderId,
        'order_id': event.orderId,
        'order_number': event.orderNumber,
        'orderNumber': event.orderNumber,
        'business_id': businessId,
        'businessId': businessId,
        'terminal_id': event.terminalId,
        'terminal_name': event.terminalName,
        'terminal_type': event.terminalType,
        'order_type': event.orderType,
        'orderType': event.orderType,
        'order_status': event.orderStatus,
        'orderStatus': event.orderStatus,
        'table_id': event.tableId,
        'table_name': event.tableName,
        'customer_name': event.customerName,
        'grand_total': event.grandTotal,
        'item_count': event.itemCount > 0 ? event.itemCount : items.length,
        'items': items,
        'print_receipt': event.printReceipt,
        'created_at': now.toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
        'updated_at': now.toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await ordersRef.doc(event.orderId.toString()).set(orderDocData, SetOptions(merge: true));

      // If Dine-In, update table document
      if (event.isDineIn && event.tableId != null && event.tableId! > 0) {
        final isClosed = isClosedStatus(event.orderStatus);
        final tableUpdate = <String, dynamic>{
          'has_active_order': !isClosed,
          'hasActiveOrder': !isClosed,
          'active_order_id': isClosed ? null : event.orderId,
          'activeOrderId': isClosed ? null : event.orderId,
          'active_order_number': isClosed ? null : event.orderNumber,
          'status': isClosed ? 'Available' : 'Reserved',
          'updated_at': now.toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        final tableRef = await _findTableDocRef(businessId, event.tableId!);
        if (tableRef != null) {
          await tableRef.set(tableUpdate, SetOptions(merge: true));
        } else {
          await firestore
              .collection('businesses')
              .doc(businessId)
              .collection('tables')
              .doc(event.tableId.toString())
              .set(tableUpdate, SetOptions(merge: true));
        }
      }

      // Ensure kitchen ticket is in Firestore
      if (event.orderStatus == statusKitchenIn ||
          event.orderStatus == statusPending ||
          event.orderStatus == statusPlaced ||
          event.orderStatus == statusProcessing) {
        await ensureKitchenTicketForOrder(businessId: businessId, orderData: {
          ...rawData,
          'id': event.orderId,
          'order_id': event.orderId,
          'order_number': event.orderNumber,
          'order_type': event.orderType,
          'table_id': event.tableId,
          'table_name': event.tableName,
          'customer_name': event.customerName,
          'terminal_name': event.terminalName,
          'terminal_type': event.terminalType,
          'items': items,
          'grand_total': event.grandTotal,
        });
      }
    } catch (e) {
      debugPrint('[OrderService] syncExternalOrderToFirebase error: $e');
    }
  }

  // ── Claim Kitchen Print ───────────────────────────────────────
  Future<bool> claimKitchenPrint(int orderId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _claimKitchenPrintFirebase(orderId);
    }
    return _claimKitchenPrintHttp(orderId);
  }

  Future<bool> _claimKitchenPrintFirebase(int orderId) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final docRef = PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString());

      return await PosFirebaseService.instance.firestore.runTransaction((tx) async {
        final snapshot = await tx.get(docRef);
        if (!snapshot.exists) return false;
        final data = snapshot.data() ?? {};
        final claimed = data['kitchen_print_claimed'] == true;
        if (claimed) return false;

        tx.set(docRef, {
          'kitchen_print_claimed': true,
          'kitchen_print_claimed_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  Future<bool> _claimKitchenPrintHttp(int orderId) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/orders/$orderId/kitchen-print');
      final response = await client
          .post(uri, headers: AppConstants.jsonHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['claimed'] == true;
    } catch (_) {
      return false;
    }
  }

  // ── Incremental Kitchen In / Claims ───────────────────────────
  Future<KitchenBatch?> claimKitchenBatch(int orderId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _claimKitchenBatchFirebase(orderId);
    }
    return _claimKitchenBatchHttp(orderId);
  }

  Future<KitchenBatch?> _claimKitchenBatchFirebase(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final docRef = PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString());

      final doc = await docRef.get();
      if (!doc.exists) return null;
      final data = doc.data() ?? {};
      final rawItems = (data['items'] as List<dynamic>?) ?? [];
      final existingBatches = (data['kitchen_batches'] as List<dynamic>?) ?? [];

      // Check if another terminal/process is currently printing an in-flight batch (lock)
      final now = DateTime.now();
      for (final b in existingBatches) {
        if (b is Map && b['claimed'] == true && b['printed'] != true) {
          final claimedAtStr = b['claimed_at']?.toString();
          if (claimedAtStr != null) {
            final claimedAt = DateTime.tryParse(claimedAtStr);
            if (claimedAt != null && now.difference(claimedAt).inSeconds < 30) {
              return null; // Another terminal / thread is actively printing this batch
            }
          }
        }
      }

      // Compute previously sent quantities (printed OR currently claimed)
      final sentMap = <String, int>{};
      final sentItemDetails = <String, Map<String, dynamic>>{};

      for (final b in existingBatches) {
        if (b is Map && (b['printed'] == true || b['claimed'] == true)) {
          final bNew = (b['new_items'] ?? b['items']) as List<dynamic>? ?? [];
          for (final bi in bNew) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) + qty;
              sentItemDetails[key] = itemMap;
            }
          }
          final bVoid = (b['void_items']) as List<dynamic>? ?? [];
          for (final bi in bVoid) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) - qty;
              if ((sentMap[key] ?? 0) <= 0) {
                sentMap.remove(key);
              }
            }
          }
        }
      }

      // If no batches exist yet, check kitchen_sent_items
      if (existingBatches.isEmpty) {
        final rawSent = data['kitchen_sent_items'];
        if (rawSent is List && rawSent.isNotEmpty) {
          for (final entry in rawSent) {
            if (entry is Map) {
              final itemMap = Map<String, dynamic>.from(entry);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) + qty;
              sentItemDetails[key] = itemMap;
            }
          }
        }
      }

      final currentMap = <String, int>{};
      final currentItemDetails = <String, Map<String, dynamic>>{};

      for (final rawItem in rawItems) {
        if (rawItem is Map) {
          final itemMap = Map<String, dynamic>.from(rawItem);
          final key = _itemKey(itemMap);
          final qty = AppConstants.parseInt(itemMap['quantity']);
          currentMap[key] = (currentMap[key] ?? 0) + qty;
          currentItemDetails[key] = itemMap;
        }
      }

      final newItems = <Map<String, dynamic>>[];
      final voidItems = <Map<String, dynamic>>[];

      // Items added or quantity increased
      for (final entry in currentMap.entries) {
        final key = entry.key;
        final currentQty = entry.value;
        final prevSent = sentMap[key] ?? 0;
        if (currentQty > prevSent) {
          final addedQty = currentQty - prevSent;
          final item = currentItemDetails[key]!;
          newItems.add({
            ...item,
            'item_key': key,
            'quantity': addedQty,
            'added_quantity': addedQty,
          });
        }
      }

      // Items removed or quantity decreased
      for (final entry in sentMap.entries) {
        final key = entry.key;
        final sentQty = entry.value;
        final currentQty = currentMap[key] ?? 0;
        if (sentQty > currentQty) {
          final removedQty = sentQty - currentQty;
          final item = currentItemDetails[key] ?? sentItemDetails[key] ?? {};
          voidItems.add({
            ...item,
            'item_key': key,
            'quantity': removedQty,
            'void_quantity': removedQty,
          });
        }
      }

      if (newItems.isEmpty && voidItems.isEmpty) return null;

      final isFirstSend = existingBatches.isEmpty &&
          (data['kitchen_sent_items'] == null ||
              (data['kitchen_sent_items'] as List).isEmpty);

      final batchId = DateTime.now().millisecondsSinceEpoch % 100000000;
      final newBatch = {
        'batch_id': batchId,
        'new_items': newItems,
        'void_items': voidItems,
        'items': newItems,
        'claimed': true,
        'printed': false,
        'claimed_at': DateTime.now().toIso8601String(),
      };

      await docRef.set({
        'kitchen_batches': [...existingBatches, newBatch],
      }, SetOptions(merge: true));

      return KitchenBatch(
        orderId: orderId,
        batchId: batchId,
        delta: KitchenDelta.fromResponse({
          'batch_id': batchId,
          'new_items': newItems,
          'void_items': voidItems,
          'first_send': isFirstSend,
        }),
      );
    } catch (_) {
      return null;
    }
  }

  Future<KitchenBatch?> _claimKitchenBatchHttp(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/orders/$orderId/kitchen-batch');
      final response = await client
          .post(
            uri,
            headers: await _authedJsonHeaders(),
            body: jsonEncode({
              'terminal_id': TerminalService.instance.current?.id,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['claimed'] != true) return null;

      final batchId = AppConstants.parseInt(body['batch_id']);
      if (batchId <= 0) return null;

      return KitchenBatch(
        orderId: orderId,
        batchId: batchId,
        delta: KitchenDelta.fromResponse(body),
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> settleKitchenBatch(
    int orderId,
    int batchId, {
    required bool printed,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _settleKitchenBatchFirebase(orderId, batchId, printed: printed);
    }
    return _settleKitchenBatchHttp(orderId, batchId, printed: printed);
  }

  Future<bool> _settleKitchenBatchFirebase(
    int orderId,
    int batchId, {
    required bool printed,
  }) async {
    if (orderId <= 0 || batchId <= 0) return false;
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final docRef = PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString());

      final doc = await docRef.get();
      if (!doc.exists) return false;
      final data = doc.data() ?? {};
      final batches = (data['kitchen_batches'] as List<dynamic>?) ?? [];

      final updatedBatches = <Map<String, dynamic>>[];
      for (final b in batches) {
        if (b is Map<String, dynamic>) {
          if (AppConstants.parseInt(b['batch_id']) == batchId) {
            if (printed) {
              updatedBatches.add({
                ...b,
                'claimed': false,
                'printed': true,
                'settled_at': DateTime.now().toIso8601String(),
              });
            }
            // If not printed, drop batch so it can be reclaimed
          } else {
            updatedBatches.add(b);
          }
        }
      }

      // Recompute kitchen_sent_items from all printed batches
      final updatedSentMap = <String, Map<String, dynamic>>{};
      for (final b in updatedBatches) {
        if (b['printed'] == true) {
          final bNew = (b['new_items'] ?? b['items']) as List<dynamic>? ?? [];
          for (final bi in bNew) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              final existing = updatedSentMap[key];
              final curQty = existing != null ? AppConstants.parseInt(existing['quantity']) : 0;
              updatedSentMap[key] = {
                ...itemMap,
                'quantity': curQty + qty,
              };
            }
          }
          final bVoid = (b['void_items']) as List<dynamic>? ?? [];
          for (final bi in bVoid) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              final existing = updatedSentMap[key];
              if (existing != null) {
                final curQty = AppConstants.parseInt(existing['quantity']);
                final newQty = curQty - qty;
                if (newQty > 0) {
                  updatedSentMap[key] = {
                    ...existing,
                    'quantity': newQty,
                  };
                } else {
                  updatedSentMap.remove(key);
                }
              }
            }
          }
        }
      }

      final kitchenSentItems = updatedSentMap.values.toList();

      await docRef.set({
        'kitchen_batches': updatedBatches,
        if (printed) 'kitchen_sent_items': kitchenSentItems,
        if (printed) 'kitchen_print_claimed': true,
        if (printed) 'kitchen_print_claimed_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _settleKitchenBatchHttp(
    int orderId,
    int batchId, {
    required bool printed,
  }) async {
    if (orderId <= 0 || batchId <= 0) return false;
    try {
      final uri = Uri.parse(
          '${AppConstants.baseUrl}/api/orders/$orderId/kitchen-batch/$batchId/settle');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'printed': printed}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<KitchenDelta> getKitchenPending(int orderId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getKitchenPendingFirebase(orderId);
    }
    return _getKitchenPendingHttp(orderId);
  }

  Future<KitchenDelta> _getKitchenPendingFirebase(int orderId) async {
    if (orderId <= 0) return KitchenDelta.empty;
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final doc = await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString())
          .get();

      if (!doc.exists) return KitchenDelta.empty;
      final data = doc.data() ?? {};
      final rawItems = (data['items'] as List<dynamic>?) ?? [];
      final existingBatches = (data['kitchen_batches'] as List<dynamic>?) ?? [];

      final sentMap = <String, int>{};
      final sentItemDetails = <String, Map<String, dynamic>>{};

      for (final b in existingBatches) {
        if (b is Map && b['printed'] == true) {
          final bNew = (b['new_items'] ?? b['items']) as List<dynamic>? ?? [];
          for (final bi in bNew) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) + qty;
              sentItemDetails[key] = itemMap;
            }
          }
          final bVoid = (b['void_items']) as List<dynamic>? ?? [];
          for (final bi in bVoid) {
            if (bi is Map) {
              final itemMap = Map<String, dynamic>.from(bi);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) - qty;
              if ((sentMap[key] ?? 0) <= 0) {
                sentMap.remove(key);
              }
            }
          }
        }
      }

      if (existingBatches.isEmpty) {
        final rawSent = data['kitchen_sent_items'];
        if (rawSent is List && rawSent.isNotEmpty) {
          for (final entry in rawSent) {
            if (entry is Map) {
              final itemMap = Map<String, dynamic>.from(entry);
              final key = _itemKey(itemMap);
              final qty = AppConstants.parseInt(itemMap['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) + qty;
              sentItemDetails[key] = itemMap;
            }
          }
        }
      }

      final currentMap = <String, int>{};
      final currentItemDetails = <String, Map<String, dynamic>>{};

      for (final rawItem in rawItems) {
        if (rawItem is Map) {
          final itemMap = Map<String, dynamic>.from(rawItem);
          final key = _itemKey(itemMap);
          final qty = AppConstants.parseInt(itemMap['quantity']);
          currentMap[key] = (currentMap[key] ?? 0) + qty;
          currentItemDetails[key] = itemMap;
        }
      }

      final pendingNew = <Map<String, dynamic>>[];
      final pendingVoid = <Map<String, dynamic>>[];

      for (final entry in currentMap.entries) {
        final key = entry.key;
        final curQty = entry.value;
        final sentQty = sentMap[key] ?? 0;
        if (curQty > sentQty) {
          final added = curQty - sentQty;
          pendingNew.add({
            ...currentItemDetails[key]!,
            'item_key': key,
            'quantity': added,
            'added_quantity': added,
          });
        }
      }

      for (final entry in sentMap.entries) {
        final key = entry.key;
        final sentQty = entry.value;
        final curQty = currentMap[key] ?? 0;
        if (sentQty > curQty) {
          final removed = sentQty - curQty;
          final item = currentItemDetails[key] ?? sentItemDetails[key] ?? {};
          pendingVoid.add({
            ...item,
            'item_key': key,
            'quantity': removed,
            'void_quantity': removed,
          });
        }
      }

      if (pendingNew.isEmpty && pendingVoid.isEmpty) return KitchenDelta.empty;

      final isFirstSend = existingBatches.isEmpty &&
          (data['kitchen_sent_items'] == null ||
              (data['kitchen_sent_items'] as List).isEmpty);

      return KitchenDelta.fromResponse({
        'new_items': pendingNew,
        'void_items': pendingVoid,
        'first_send': isFirstSend,
      });
    } catch (_) {
      return KitchenDelta.empty;
    }
  }

  Future<KitchenDelta> _getKitchenPendingHttp(int orderId) async {
    if (orderId <= 0) return KitchenDelta.empty;
    try {
      final uri = Uri.parse(
          '${AppConstants.baseUrl}/api/orders/$orderId/kitchen-pending');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return KitchenDelta.empty;
      return KitchenDelta.fromResponse(body);
    } catch (_) {
      return KitchenDelta.empty;
    }
  }

  Future<Map<String, int>?> getKitchenSentQuantities(int orderId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getKitchenSentQuantitiesFirebase(orderId);
    }
    return _getKitchenSentQuantitiesHttp(orderId);
  }

  Future<Map<String, int>?> _getKitchenSentQuantitiesFirebase(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final doc = await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('orders')
          .doc(orderId.toString())
          .get();

      if (!doc.exists) return null;
      final data = doc.data() ?? {};

      // Prefer kitchen_sent_items if present
      final rawSent = data['kitchen_sent_items'];
      if (rawSent is List && rawSent.isNotEmpty) {
        final out = <String, int>{};
        for (final entry in rawSent) {
          if (entry is Map) {
            final itemMap = Map<String, dynamic>.from(entry);
            final key = _itemKey(itemMap);
            final qty = AppConstants.parseInt(itemMap['quantity']);
            if (qty > 0) {
              out[key] = (out[key] ?? 0) + qty;
            }
          }
        }
        return out;
      }

      final existingBatches = (data['kitchen_batches'] as List<dynamic>?) ?? [];
      final sentMap = <String, int>{};
      for (final b in existingBatches) {
        if (b is Map && b['printed'] == true) {
          final bNew = (b['new_items'] ?? b['items']) as List<dynamic>? ?? [];
          for (final bi in bNew) {
            if (bi is Map) {
              final key = _itemKey(Map<String, dynamic>.from(bi));
              final qty = AppConstants.parseInt(bi['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) + qty;
            }
          }
          final bVoid = (b['void_items']) as List<dynamic>? ?? [];
          for (final bi in bVoid) {
            if (bi is Map) {
              final key = _itemKey(Map<String, dynamic>.from(bi));
              final qty = AppConstants.parseInt(bi['quantity']);
              sentMap[key] = (sentMap[key] ?? 0) - qty;
              if ((sentMap[key] ?? 0) <= 0) {
                sentMap.remove(key);
              }
            }
          }
        }
      }
      return sentMap;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, int>?> _getKitchenSentQuantitiesHttp(int orderId) async {
    if (orderId <= 0) return null;
    try {
      final uri = Uri.parse(
          '${AppConstants.baseUrl}/api/orders/$orderId/kitchen-pending');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return null;
      return kitchenSentFromOrder(body);
    } catch (_) {
      return null;
    }
  }

  // ── Update Order Status ───────────────────────────────────────
  Future<Map<String, dynamic>> updateOrderStatus(int orderId, String newStatus) async {
    // If Primary POS is completing this order, pre-mark as printed to prevent socket race duplicates
    if (newStatus == statusCompleted &&
        (TerminalService.instance.current?.isPrimary ?? false) &&
        orderId > 0) {
      ReceiptAutoPrint.instance.markAsPrinted(orderId);
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateOrderStatusFirebase(orderId, newStatus);
    }
    return _updateOrderStatusHttp(orderId, newStatus);
  }

  Future<Map<String, dynamic>> _updateOrderStatusFirebase(int orderId, String newStatus) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final orderRef = await _findOrderDocRef(resolvedBusinessId, orderId) ??
          firestore
              .collection('businesses')
              .doc(resolvedBusinessId)
              .collection('orders')
              .doc(orderId.toString());

      final doc = await orderRef.get();
      if (!doc.exists) {
        return {'success': false, 'message': 'Order $orderId not found.'};
      }

      final orderData = doc.data() ?? {};
      final tableId = orderData['table_id'] == null ? null : AppConstants.parseInt(orderData['table_id']);
      final floorId = orderData['floor_id'] == null ? null : AppConstants.parseInt(orderData['floor_id']);
      final tableName = orderData['table_name']?.toString();

      final now = DateTime.now();
      final currentTerminal = TerminalService.instance.current ??
          await TerminalService.instance.loadStoredTerminal();
      await orderRef.set({
        'order_status': newStatus,
        'orderStatus': newStatus,
        if (currentTerminal != null) ...{
          'terminal_id': currentTerminal.id,
          'terminal_name': currentTerminal.terminalName,
          'terminal_type': currentTerminal.terminalType,
        },
        'updated_at': now.toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      registerLocalOrder(orderId);

      // When transitioning to KitchenIn, automatically create or reopen kitchen ticket
      if (newStatus == statusKitchenIn) {
        try {
          final ordNum = orderData['order_number']?.toString() ??
              orderData['orderNumber']?.toString() ??
              'ORD-$orderId';
          final ordType = orderData['order_type']?.toString() ??
              orderData['orderType']?.toString() ??
              typeQuickSale;
          final custName = orderData['customer_name'] ?? orderData['customerName'];
          final termId = orderData['terminal_id'] ?? orderData['terminalId'];
          final gTotal = AppConstants.parseDouble(orderData['grand_total'] ?? orderData['grandTotal']);
          final rawItems = (orderData['items'] as List<dynamic>?) ?? [];
          final ordItems = rawItems.map((e) => Map<String, dynamic>.from(e as Map)).toList();

          final ticketDocRef = await _findKitchenTicketDocRef(resolvedBusinessId, orderId);
          final defaultTicketId = (orderId + 1000) % 100000000;
          final targetRef = ticketDocRef ??
              firestore
                  .collection('businesses')
                  .doc(resolvedBusinessId)
                  .collection('kitchen_tickets')
                  .doc(defaultTicketId.toString());

          final existingTicketDoc = await targetRef.get();
          final existingTicket = existingTicketDoc.data() ?? {};
          final ticketId = existingTicket['ticket_id'] ??
              existingTicket['ticketId'] ??
              (int.tryParse(targetRef.id) ?? defaultTicketId);

          final ticketData = <String, dynamic>{
            'ticket_id': ticketId,
            'ticketId': ticketId,
            'order_id': orderId,
            'orderId': orderId,
            'order_number': ordNum,
            'order_type': ordType,
            'table_id': tableId,
            'table_name': tableName,
            'customer_name': custName,
            'terminal_id': termId,
            'items': ordItems,
            'item_count': ordItems.fold<int>(
              0,
              (acc, i) => acc + (AppConstants.parseInt(i['quantity']) > 0 ? AppConstants.parseInt(i['quantity']) : 1),
            ),
            'grand_total': gTotal,
            // Reopen or set ticket to KitchenIn
            'kitchen_ticket_status': 'KitchenIn',
            'kitchenTicketStatus': 'KitchenIn',
            'created_at': existingTicket['created_at'] ?? now.toIso8601String(),
            'createdAt': existingTicket['createdAt'] ?? FieldValue.serverTimestamp(),
            'updated_at': now.toIso8601String(),
            'updatedAt': FieldValue.serverTimestamp(),
          };

          await targetRef.set(ticketData, SetOptions(merge: false));

          // Clean up any duplicate ticket documents for this order
          try {
            final dupes = await firestore
                .collection('businesses')
                .doc(resolvedBusinessId)
                .collection('kitchen_tickets')
                .where('order_id', isEqualTo: orderId)
                .get();
            for (final d in dupes.docs) {
              if (d.id != targetRef.id) {
                await d.reference.delete();
              }
            }
          } catch (_) {}
        } catch (ktErr) {
          debugPrint('[OrderService] Error creating/reopening ticket on KitchenIn: $ktErr');
        }
      }

      // If order is completed or cancelled, release table in Firestore & SQLite
      if ((newStatus == statusCompleted || newStatus == statusCancelled) && tableId != null && tableId > 0) {
        final tableDocRef = await _findTableDocRef(resolvedBusinessId, tableId);
        final tableUpdate = {
          'has_active_order': false,
          'hasActiveOrder': false,
          'active_order_id': null,
          'activeOrderId': null,
          'active_order_number': null,
          'activeOrderNumber': null,
          'status': 'Available',
          'updated_at': now.toIso8601String(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        if (tableDocRef != null) {
          await tableDocRef.set(tableUpdate, SetOptions(merge: true));
        } else {
          await firestore
              .collection('businesses')
              .doc(resolvedBusinessId)
              .collection('tables')
              .doc(tableId.toString())
              .set(tableUpdate, SetOptions(merge: true));
        }

        try {
          final localTable = TableModel(
            id: tableId,
            floorId: floorId ?? 0,
            tableName: tableName ?? 'Table $tableId',
            status: 'Available',
            hasActiveOrder: false,
            activeOrderId: null,
            activeOrderNumber: null,
          );
          await FloorTableRepository.instance.upsertTablesLocally(
            resolvedBusinessId,
            [localTable],
          );
          await FloorPlanState.instance.onTableReleased(tableId: tableId);
        } catch (_) {}

        // Close associated kitchen ticket in kitchen_tickets collection
        try {
          final ticketDocRef = await _findKitchenTicketDocRef(resolvedBusinessId, orderId);
          if (ticketDocRef != null) {
            await ticketDocRef.set({
              'kitchen_ticket_status': 'Closed',
              'kitchenTicketStatus': 'Closed',
              'status': 'Closed',
              'updated_at': now.toIso8601String(),
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          }
          final qTicket = await firestore
              .collection('businesses')
              .doc(resolvedBusinessId)
              .collection('kitchen_tickets')
              .where('order_id', isEqualTo: orderId)
              .get();
          for (final d in qTicket.docs) {
            await d.reference.set({
              'kitchen_ticket_status': 'Closed',
              'kitchenTicketStatus': 'Closed',
              'status': 'Closed',
              'updated_at': now.toIso8601String(),
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          }
        } catch (_) {}
      }

      // If order is completed, update daily_summaries aggregation document
      if (newStatus == statusCompleted) {
        final completedOrderData = {
          ...orderData,
          'order_status': newStatus,
          'orderStatus': newStatus,
        };
        await recordOrderInDailySummary(resolvedBusinessId, completedOrderData);
      }

      return {
        'success': true,
        'message': 'Order status updated to $newStatus.',
        'order_status': newStatus,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error updating order status in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _updateOrderStatusHttp(int orderId, String newStatus) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/orders/$orderId/status');
      final currentTerminal = TerminalService.instance.current ??
          await TerminalService.instance.loadStoredTerminal();
      final response = await client
          .put(
            uri,
            headers: await _authedJsonHeaders(),
            body: jsonEncode({
              'order_status': newStatus,
              if (currentTerminal != null) ...{
                'terminal_id': currentTerminal.id,
                'terminal_name': currentTerminal.terminalName,
                'terminal_type': currentTerminal.terminalType,
              },
            }),
          )
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      registerLocalOrder(orderId);
      return body;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Kitchen Ticket API ────────────────────────────────────────
  Future<Map<String, dynamic>> getKitchenTickets({
    String status    = '',
    String orderType = '',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getKitchenTicketsFirebase(status: status, orderType: orderType);
    }
    return _getKitchenTicketsHttp(status: status, orderType: orderType);
  }

  Future<Map<String, dynamic>> _getKitchenTicketsFirebase({
    String status    = '',
    String orderType = '',
  }) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final querySnapshot = await firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('kitchen_tickets')
          .get();

      var tickets = querySnapshot.docs.map((d) {
        final data = d.data();
        return {
          ...data,
          'ticket_id': data['ticket_id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
        };
      }).toList();

      if (status.isEmpty) {
        tickets = tickets
            .where((t) => t['kitchen_ticket_status']?.toString() != 'Closed')
            .toList();
      } else {
        tickets = tickets
            .where((t) => (t['kitchen_ticket_status']?.toString().toLowerCase()) == status.toLowerCase())
            .toList();
      }

      if (orderType.isNotEmpty) {
        tickets = tickets
            .where((t) => (t['order_type']?.toString().toLowerCase()) == orderType.toLowerCase())
            .toList();
      }

      tickets.sort((a, b) {
        final aAt = a['created_at']?.toString() ?? '';
        final bAt = b['created_at']?.toString() ?? '';
        return bAt.compareTo(aAt);
      });

      return {
        'success': true,
        'tickets': tickets,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error reading kitchen tickets from Firestore: $e',
        'tickets': <dynamic>[],
      };
    }
  }

  Future<Map<String, dynamic>> _getKitchenTicketsHttp({
    String status    = '',
    String orderType = '',
  }) async {
    try {
      final qParams = <String>[
        if (status.isNotEmpty)    'status=$status',
        if (orderType.isNotEmpty) 'order_type=$orderType',
      ];
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/kitchen-tickets'
        '${qParams.isNotEmpty ? '?${qParams.join('&')}' : ''}',
      );
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'tickets': <dynamic>[],
      };
    }
  }

  Future<Map<String, dynamic>> markTicketReady(int ticketId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _markTicketReadyFirebase(ticketId);
    }
    return _markTicketReadyHttp(ticketId);
  }

  Future<Map<String, dynamic>> _markTicketReadyFirebase(int ticketId) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final now = DateTime.now();
      await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('kitchen_tickets')
          .doc(ticketId.toString())
          .set({
            'kitchen_ticket_status': 'Ready',
            'kitchenTicketStatus': 'Ready',
            'updated_at': now.toIso8601String(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

      return {
        'success': true,
        'message': 'Ticket marked as ready.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error marking ticket ready in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _markTicketReadyHttp(int ticketId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/kitchen-tickets/$ticketId/ready',
      );
      final response = await client
          .post(uri, headers: AppConstants.jsonHeaders)
          .timeout(const Duration(seconds: 15));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  Future<Map<String, dynamic>> closeTicket(int ticketId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _closeTicketFirebase(ticketId);
    }
    return _closeTicketHttp(ticketId);
  }

  Future<Map<String, dynamic>> _closeTicketFirebase(int ticketId) async {
    try {
      final resolvedBusinessId = await _resolveBusinessId();
      final now = DateTime.now();
      await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(resolvedBusinessId)
          .collection('kitchen_tickets')
          .doc(ticketId.toString())
          .set({
            'kitchen_ticket_status': 'Closed',
            'kitchenTicketStatus': 'Closed',
            'updated_at': now.toIso8601String(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

      return {
        'success': true,
        'message': 'Ticket closed successfully.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error closing ticket in Firestore: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _closeTicketHttp(int ticketId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/kitchen-tickets/$ticketId/close',
      );
      final response = await client
          .post(uri, headers: AppConstants.jsonHeaders)
          .timeout(const Duration(seconds: 15));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
      };
    }
  }

  // ── Real-Time Reactive Streams ────────────────────────────────
  Stream<List<Map<String, dynamic>>> streamOrders({String status = '', String orderType = ''}) async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      yield* PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(businessId)
          .collection('orders')
          .snapshots()
          .map((snapshot) {
        var orders = snapshot.docs.map((d) {
          final data = d.data();
          return {
            ...data,
            'id': data['id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
            'order_id': data['order_id'] ?? data['id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
          };
        }).toList();

        if (status.isNotEmpty) {
          orders = orders
              .where((o) => (o['order_status']?.toString().toLowerCase()) == status.toLowerCase())
              .toList();
        }
        if (orderType.isNotEmpty) {
          orders = orders
              .where((o) => (o['order_type']?.toString().toLowerCase()) == orderType.toLowerCase())
              .toList();
        }

        orders.sort((a, b) {
          final aCreated = a['created_at']?.toString() ?? '';
          final bCreated = b['created_at']?.toString() ?? '';
          return bCreated.compareTo(aCreated);
        });

        return orders;
      });
    }
  }

  Stream<List<Map<String, dynamic>>> streamKitchenTickets({String status = '', String orderType = ''}) async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      yield* PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(businessId)
          .collection('kitchen_tickets')
          .snapshots()
          .map((snapshot) {
        var tickets = snapshot.docs.map((d) {
          final data = d.data();
          return {
            ...data,
            'ticket_id': data['ticket_id'] ?? (int.tryParse(d.id) ?? d.id.hashCode.abs() % 1000000),
          };
        }).toList();

        if (status.isEmpty) {
          tickets = tickets.where((t) => t['kitchen_ticket_status']?.toString() != 'Closed').toList();
        } else {
          tickets = tickets
              .where((t) => (t['kitchen_ticket_status']?.toString().toLowerCase()) == status.toLowerCase())
              .toList();
        }

        if (orderType.isNotEmpty) {
          tickets = tickets
              .where((t) => (t['order_type']?.toString().toLowerCase()) == orderType.toLowerCase())
              .toList();
        }

        tickets.sort((a, b) {
          final aAt = a['created_at']?.toString() ?? '';
          final bAt = b['created_at']?.toString() ?? '';
          return bAt.compareTo(aAt);
        });

        return tickets;
      });
    }
  }
}
