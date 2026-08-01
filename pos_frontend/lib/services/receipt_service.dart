import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../models/receipt_model.dart';
import '../widgets/receipt_preview_dialog.dart';
import 'auth_service.dart';
import 'order_service.dart';

// ══════════════════════════════════════════════════════
//  RECEIPT SERVICE
//
//  Bridges a backend order row and the ESC/POS printing stack. Mirrors the
//  `handlePrint` helpers in `pages/OrderHistory.jsx` / `pages/Orders.jsx`:
//  collect the full order, map it to the receipt shape, then show the preview
//  which fires the print job.
// ══════════════════════════════════════════════════════

class ReceiptService {
  ReceiptService._();

  /// Pulls the complete order record so nothing the JavaScript receipt prints
  /// is missing: subtotal, discount, tax amount, tax percentage, grand total,
  /// created_at and the full item list with combo / modifier sub-lines.
  ///
  /// Falls back to the row already in hand when the detail endpoint is not
  /// available, and never lets a null detail field erase a known list value.
  static Future<Map<String, dynamic>> fetchFullOrder(
      Map<String, dynamic> row) async {
    final id = AppConstants.parseInt(row['id']);
    if (id <= 0) return row;

    final res = await OrderService.instance.getOrderById(id);
    if (res['success'] != true) return row;

    Map<String, dynamic>? detail;
    if (res['order'] is Map) {
      detail = Map<String, dynamic>.from(res['order'] as Map);
    } else if (res['data'] is Map) {
      detail = Map<String, dynamic>.from(res['data'] as Map);
    }
    if (detail == null) return row;

    final merged = Map<String, dynamic>.from(row);
    detail.forEach((key, value) {
      if (value != null) merged[key] = value;
    });

    // An empty item list from the detail endpoint must not drop the items the
    // list endpoint already returned.
    final detailItems = detail['items'];
    if (detailItems is! List || detailItems.isEmpty) {
      if (row['items'] is List && (row['items'] as List).isNotEmpty) {
        merged['items'] = row['items'];
      }
    }
    return merged;
  }

  /// Builds the receipt payload for an order row and shows the preview, which
  /// sends the job to every enabled USB / LAN printer.
  static Future<void> printOrderReceipt({
    required BuildContext context,
    required Map<String, dynamic> order,
    String? businessName,
  }) async {
    final full = await fetchFullOrder(order);
    final resolvedName = businessName ?? await resolveBusinessName();
    if (!context.mounted) return;

    await showReceiptPreview(
      context: context,
      order: ReceiptOrder.fromOrderMap(full),
      items: ReceiptData.itemsFromOrderMap(full),
      businessName: resolvedName,
    );
  }

  /// The logged-in company name, used when no printer defines its own
  /// business name (same fallback chain as `currentUser?.businessName`).
  static Future<String?> resolveBusinessName() async {
    final user = await AuthService.instance.getStoredUser();
    return user?.companyName;
  }
}
