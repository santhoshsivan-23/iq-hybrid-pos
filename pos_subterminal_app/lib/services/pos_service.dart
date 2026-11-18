import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import 'auth_service.dart';

/// Everything the Mobile POS reads and writes, in one service.
///
/// The handset touches a small, fixed slice of the API — terminals, the
/// catalogue, the floor plan and order creation — so splitting it across five
/// classes would be more files than behaviour.
/// The answer to "does this table already have an order open?".
///
/// Three states, not two. "I could not find out" has to be distinguishable
/// from "there is nothing there", because the two lead to opposite actions:
/// one refuses to open the cart, the other opens an empty one.
class ActiveTableOrder {
  /// Whether the server answered at all.
  final bool available;

  /// The open order, or null when the table has none.
  final Map<String, dynamic>? order;

  const ActiveTableOrder.found(Map<String, dynamic> this.order)
      : available = true;

  const ActiveTableOrder.none()
      : available = true,
        order = null;

  const ActiveTableOrder.unavailable()
      : available = false,
        order = null;

  bool get hasOrder => order != null;
}

/// One page of products, or the reason there is none.
class ProductPageFetch {
  final List<ProductModel> products;
  final int totalPages;
  final String? error;

  const ProductPageFetch.ok(this.products, {this.totalPages = 1})
      : error = null;

  const ProductPageFetch.failed(String this.error)
      : products = const [],
        totalPages = 1;

  bool get failed => error != null;
}

/// The category list, or the reason there is none.
class CategoryFetch {
  final List<CategoryModel> categories;
  final String? error;

  const CategoryFetch.ok(this.categories) : error = null;

  const CategoryFetch.failed(String this.error) : categories = const [];

  bool get failed => error != null;
}

class PosService {
  PosService._();
  static final PosService instance = PosService._();

  /// Overridable so tests can drive the screens without a live server, the
  /// same seam the tablet app's services use.
  @visibleForTesting
  http.Client client = http.Client();

  static const String typeQuickSale = 'QuickSale';
  static const String typeDineIn = 'DineIn';
  static const String statusPending = 'Pending';
  static const String statusKitchenIn = 'KitchenIn';

  // ── Selected terminal ─────────────────────────────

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

  /// Active Sub terminals only.
  ///
  /// The filter is applied by the server (`type=Sub`) and asserted again below.
  /// A phone must never operate as the Primary till: Primary owns the receipt
  /// and kitchen printers, which this app has no way to drive.
  Future<Map<String, dynamic>> fetchSubTerminals() async {
    try {
      final uri = Uri.parse(
          '${AppConstants.baseUrl}${AppConstants.terminalsEndpoint}?status=Active&type=Sub');
      final response = await client
          .get(uri, headers: await AuthService.instance.authHeaders())
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final raw = body['terminals'] as List<dynamic>? ?? [];
        final terminals = raw
            .map((e) => TerminalModel.fromJson(e as Map<String, dynamic>))
            .where((t) => t.isSub)
            .toList();
        return {'success': true, 'terminals': terminals};
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Could not load terminals.',
        'terminals': <TerminalModel>[],
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to reach the server. Check your connection.',
        'terminals': <TerminalModel>[],
      };
    }
  }

  /// Checks whether an active Cash Register shift is currently open on the Primary Terminal.
  Future<Map<String, dynamic>> checkCashRegisterStatus({int? terminalId}) async {
    try {
      final termQuery = terminalId != null ? '?terminal_id=$terminalId' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/cash-float/status$termQuery');
      final response = await client
          .get(uri, headers: await AuthService.instance.authHeaders())
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode >= 200 && response.statusCode < 300 && body['success'] == true) {
        return {
          'requestSucceeded': true,
          'isOpen': body['isOpen'] == true,
        };
      }

      return {
        'requestSucceeded': false,
        'isOpen': false,
        'message': body['message']?.toString() ?? 'Could not verify Cash Register status.',
      };
    } catch (_) {
      return {
        'requestSucceeded': false,
        'isOpen': false,
        'message': 'Unable to reach the server. Check your connection.',
      };
    }
  }

  // ── Catalogue ─────────────────────────────────────
  //
  // Both of these report failure rather than swallowing it into an empty list.
  // They used to return `[]` for "the wifi dropped" and for "this shop sells
  // nothing" alike, which was survivable while every screen refetched on open.
  // It is not survivable now that the answers are *stored*: a refresh that
  // failed would overwrite a working catalogue with nothing.

  Future<CategoryFetch> fetchCategories() async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/categories?all=true&limit=200');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) {
        return CategoryFetch.failed(
          body['message']?.toString() ?? 'Could not load categories.',
        );
      }

      return CategoryFetch.ok(
        (body['categories'] as List<dynamic>? ?? [])
            .map((e) => CategoryModel.fromJson(e as Map<String, dynamic>))
            .where((c) => c.isActive)
            .toList(),
      );
    } catch (_) {
      return CategoryFetch.failed('Could not reach the server.');
    }
  }

  /// One page of the product catalogue, active items only — a waiter must not
  /// be able to add a discontinued item to a ticket.
  ///
  /// Paged rather than "the first 200 and hope": a shop with 5,000 products had
  /// 4,800 of them simply unreachable from this handset. The repository walks
  /// the pages to the end and stores the result.
  /// Always includes the active Sub-Terminal's `terminal_id` (query param and
  /// `X-Terminal-Id` header) when selected so the backend knows which terminal
  /// fetched the product catalog.
  Future<ProductPageFetch> fetchProductPage({
    int page = 1,
    int limit = 500,
    DateTime? updatedSince,
  }) async {
    try {
      final tid = _terminal?.id;
      final since = updatedSince == null
          ? ''
          : '&updated_since=${Uri.encodeComponent(updatedSince.toUtc().toIso8601String())}';
      final termParam = (tid != null && tid > 0) ? '&terminal_id=$tid' : '';
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products'
        '?page=$page&limit=$limit&status=Active$since$termParam',
      );
      final headers = {
        ...(await AuthService.instance.authHeaders()),
        if (tid != null && tid > 0) 'X-Terminal-Id': '$tid',
      };
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 20));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) {
        return ProductPageFetch.failed(
          body['message']?.toString() ?? 'Could not load products.',
        );
      }

      final pagination = body['pagination'];
      return ProductPageFetch.ok(
        (body['products'] as List<dynamic>? ?? [])
            .map((e) => ProductModel.fromJson(e as Map<String, dynamic>))
            .where((p) => p.isActive)
            .toList(),
        totalPages: pagination is Map
            ? (int.tryParse('${pagination['totalPages']}') ?? 1)
            : 1,
      );
    } catch (_) {
      return ProductPageFetch.failed('Could not reach the server.');
    }
  }

  /// Checks `product_sync_tracking` on the backend for this Sub-Terminal before
  /// proceeding with Kitchen In or Pending Order.
  Future<Map<String, dynamic>> checkProductSyncStatus() async {
    final tid = _terminal?.id;
    if (tid == null || tid <= 0) {
      return {'sync_required': false, 'pending_count': 0};
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/sync-status?terminal_id=$tid',
      );
      final headers = {
        ...(await AuthService.instance.authHeaders()),
        'X-Terminal-Id': '$tid',
      };
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        return {'sync_required': false, 'pending_count': 0};
      }
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic> && body['success'] == true) {
        return body;
      }
      return {'sync_required': false, 'pending_count': 0};
    } catch (_) {
      return {'sync_required': false, 'pending_count': 0};
    }
  }

  /// Fetches ONLY newly added, updated, and deleted products pending for this
  /// Sub-Terminal from `GET /api/products/sync-delta?terminal_id=<id>`.
  Future<Map<String, dynamic>> fetchProductSyncDelta() async {
    final tid = _terminal?.id;
    if (tid == null || tid <= 0) {
      return {'success': false, 'unsupported': true};
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/sync-delta?terminal_id=$tid',
      );
      final headers = {
        ...(await AuthService.instance.authHeaders()),
        'X-Terminal-Id': '$tid',
      };
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        return {'success': false, 'unsupported': true};
      }
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic>) {
        return body;
      }
      return {'success': false, 'message': 'Unexpected sync response.'};
    } catch (_) {
      return {'success': false, 'message': 'Could not reach the server.'};
    }
  }

  /// Confirms to the backend that THIS Sub-Terminal has fetched the latest
  /// products from the Product API AND updated its local SQLite database.
  /// Removes ONLY this Sub-Terminal's ID from `product_sync_tracking`.
  Future<bool> acknowledgeProductSync({
    List<int>? productIds,
    String? syncedBefore,
  }) async {
    final tid = _terminal?.id;
    if (tid == null || tid <= 0) return true;

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/sync-ack');
      final headers = {
        ...(await AuthService.instance.authHeaders(json: true)),
        'X-Terminal-Id': '$tid',
      };
      final response = await client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'terminal_id': tid,
              if (productIds != null && productIds.isNotEmpty)
                'product_ids': productIds,
              if (syncedBefore != null && syncedBefore.trim().isNotEmpty)
                'synced_before': syncedBefore.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final body = jsonDecode(response.body);
      return body is Map && body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  // ── Floor plan ────────────────────────────────────

  Future<List<FloorModel>> fetchFloors() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return [];

      return (body['floors'] as List<dynamic>? ?? [])
          .map((e) => FloorModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TableModel>> fetchTables({int? floorId}) async {
    try {
      final query = floorId == null ? '' : '?floor_id=$floorId';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables$query');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return [];

      return (body['tables'] as List<dynamic>? ?? [])
          .map((e) => TableModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> setTableStatus(int tableId, String status) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$tableId/status');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'status': status}),
          )
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  // ── Orders ────────────────────────────────────────

  /// The order a seated table already has open, or null when it has none.
  ///
  /// A waiter walking back to a seated table is adding to what is there, not
  /// starting again — and the orders API replaces a table's line items with
  /// whatever is sent, so a handheld that sent only the new round would delete
  /// everything the party had already ordered. This is what the composer loads
  /// its cart from so the round is an addition rather than a replacement.
  ///
  /// The response carries `kitchen_sent_items` alongside the lines: what the
  /// kitchen has already been told, which is what the Kitchen In button is a
  /// comparison against.
  /// Answers with [ActiveTableOrder.unavailable] rather than "no order" when
  /// the server cannot be reached. The two are not interchangeable here:
  /// mistaking a dropped connection for an empty table would open a cart that
  /// looks correct and, on send, wipe the food the party is waiting for.
  Future<ActiveTableOrder> fetchActiveOrderForTable(int tableId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/orders'
        '?table_id=$tableId&status=KitchenIn&order_type=DineIn&limit=1',
      );
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return const ActiveTableOrder.unavailable();

      final orders = body['orders'] as List<dynamic>? ?? [];
      if (orders.isEmpty) return const ActiveTableOrder.none();

      return ActiveTableOrder.found(
        Map<String, dynamic>.from(orders.first as Map),
      );
    } catch (_) {
      return const ActiveTableOrder.unavailable();
    }
  }

  /// The tenant this handheld belongs to.
  ///
  /// Was hardcoded to '100'. business_id is a random 3-digit key assigned at
  /// registration, so on any other business that value resolved to no terminal
  /// and no socket room: the order saved, but the counter never heard about it
  /// and the kitchen ticket never printed. The server now prefers the session's
  /// id; this stops sending a wrong one alongside it.
  Future<String> _resolveBusinessId() async {
    final user = await AuthService.instance.getStoredUser();
    final id = user?.businessId.trim() ?? '';
    return id.isEmpty ? '100' : id;
  }

  /// Sends an order to the backend.
  ///
  /// Only `terminal_id` is sent for the terminal — the server resolves its name
  /// and type from the terminals table, so the handset cannot claim to be a
  /// station it is not. The bearer token is what records which waiter rang it.
  /// Once the row is committed the backend broadcasts `order.created`, which is
  /// how the Primary terminal learns to print the ticket.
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

    // Same order of operations as the tablet POS: discount comes off the
    // subtotal first, then tax applies to what is left. Computing it any other
    // way would make the same basket total differently depending on which app
    // rang it, and Sales History would show a figure the handheld never had.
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
      final uri = Uri.parse('${AppConstants.baseUrl}/api/orders');
      final response = await client
          .post(
            uri,
            headers: await AuthService.instance.authHeaders(json: true),
            body: jsonEncode({
              'business_id': businessId ?? await _resolveBusinessId(),
              'terminal_id': _terminal?.id,
              'items': items.map((i) => i.toOrderItem()).toList(),
              'subtotal': subtotal,
              'discount_type': discountType,
              'discount_value': discountValue,
              'discount_amount': discountAmount,
              'tax_percentage': taxPercentage,
              'tax_amount': taxAmount,
              'grand_total': grandTotal,
              'order_status': orderStatus,
              'order_type': orderType,
              'floor_id': floorId,
              'floor_name': floorName,
              'table_id': tableId,
              'table_name': tableName,
              'customer_name': customerName,
              'payment_method': paymentMethod,
            }),
          )
          .timeout(const Duration(seconds: 20));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Could not send the order. Check your connection.',
      };
    }
  }
}
