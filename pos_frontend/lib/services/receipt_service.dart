import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../models/receipt_model.dart';
import '../printing/esc_pos.dart';
import '../widgets/receipt_preview_dialog.dart';
import 'auth_service.dart';
import 'order_service.dart';
import 'print_gate.dart';
import 'printer_service.dart';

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
  ///
  /// Silently does nothing on a Sub terminal. Printing belongs to the Primary
  /// station: it owns the receipt and kitchen printers, and a Sub terminal that
  /// printed too would put a second copy of every ticket in the kitchen. The
  /// check lives here rather than on each button so no future call site can
  /// forget it — [canPrintHere] is what the UI uses to hide those buttons.
  static Future<void> printOrderReceipt({
    required BuildContext context,
    required Map<String, dynamic> order,
    String? businessName,
  }) async {
    // Bail before the detail fetch — a Sub terminal has no use for the round
    // trip. showReceiptPreview enforces the same rule for callers that build
    // their receipt themselves and never come through here.
    if (!PrintGate.allowed) {
      PrintGate.explain(context);
      return;
    }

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

  /// Prints an order's kitchen copy, exactly once across the whole system.
  ///
  /// Every route to a kitchen printer comes through here — auto-print when an
  /// order arrives from a sub terminal, Kitchen In on the Dine-In screen,
  /// Kitchen In on a board, and Complete pressed without any of those. Each
  /// asks the server to claim the print first, and only the winner prints, so
  /// the pass ends up with one ticket no matter how many of those fire.
  ///
  /// Unlike [printOrderReceipt] there is no preview dialog: nobody proofreads a
  /// kitchen ticket, and a modal between Kitchen In and the next order is
  /// friction the pass does not need.
  ///
  /// Returns null when nothing was printed, which is the ordinary case rather
  /// than a fault — this is a Sub terminal, no printer takes kitchen tickets,
  /// or the copy was already printed. Callers use that to stay quiet instead of
  /// reporting a success that never happened.
  static Future<PrintResult?> printKitchenTicket({
    required Map<String, dynamic> order,
    String? businessName,
  }) async {
    if (!PrintGate.allowed) return null;

    final orderId = AppConstants.parseInt(order['id']);
    if (orderId <= 0) return null;

    // Checked before claiming: a site with kitchen printing switched off
    // everywhere must not consume the claim, or the first terminal to see the
    // order would permanently mark it printed and a later Kitchen In — after
    // someone turns a printer back on — would produce nothing.
    if (!await PrinterService.instance.hasKitchenPrinter()) return null;

    if (!await OrderService.instance.claimKitchenPrint(orderId)) return null;

    final full = await fetchFullOrder(order);
    final resolvedName = businessName ?? await resolveBusinessName();

    final defaultPrinter = await PrinterService.instance.getDefaultPrinterInfo();

    return PrinterService.instance.printReceipt(
      ReceiptData(
        businessName: resolvedName,
        order: ReceiptOrder.fromOrderMap(full),
        items: ReceiptData.itemsFromOrderMap(full),
        paperSize: defaultPrinter?.paperSize ?? PaperSize.mm80,
        document: PrintDocument.kitchenTicket,
      ),
    );
  }

  /// Whether this device is the Primary terminal and may print.
  ///
  /// Read it before offering a print action so the button is hidden rather
  /// than shown and then refused.
  static bool get canPrintHere => PrintGate.allowed;

  /// The logged-in company name, used when no printer defines its own
  /// business name (same fallback chain as `currentUser?.businessName`).
  static Future<String?> resolveBusinessName() async {
    final user = await AuthService.instance.getStoredUser();
    return user?.companyName;
  }
}
