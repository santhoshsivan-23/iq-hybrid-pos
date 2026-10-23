import 'dart:async';

import '../models/receipt_model.dart';
import '../models/receipt_routing_model.dart';
import '../printing/esc_pos.dart';
import '../services/dine_in_kitchen_auto_print.dart';
import '../services/order_service.dart';
import '../services/print_gate.dart';
import '../services/printer_service.dart';
import '../services/quick_sale_kitchen_auto_print.dart';
import '../services/receipt_service.dart';
import '../services/socket_service.dart';
import '../services/terminal_service.dart';

/// Listens on [SocketService.onOrderChanged] for orders arriving from other
/// stations (such as Subterminals or Smart Ordering).
///
/// When an order is completed, automatically prints:
/// 1. Kitchen Receipt (if kitchen printer exists and not already printed)
/// 2. Customer Order Receipt (if order receipt is enabled and terminal permits)
///
/// Only the **Primary Terminal** auto-prints receipts for external orders;
/// Sub-terminals stay silent.
class ReceiptAutoPrint {
  ReceiptAutoPrint._();
  static final ReceiptAutoPrint instance = ReceiptAutoPrint._();

  /// If true (default), orders placed on this very device will not trigger an
  /// auto-print. Set to false in tests or special configurations.
  bool skipOwnTerminal = true;

  StreamSubscription<OrderEvent>? _sub;

  bool _running = false;

  /// Orders currently in flight to prevent concurrent duplicate print jobs.
  final Set<int> _inFlight = {};

  /// Orders this device has already put a customer receipt on paper for —
  /// either through this listener or through a local checkout screen that
  /// printed the receipt itself before saving the status change.
  final Set<int> _printedOrderIds = {};

  /// Call right before (or immediately after) a local screen prints an
  /// order's customer receipt itself, so this listener does not print a
  /// second copy when the resulting `order.updated` event bounces back.
  void markAsPrinted(int orderId) {
    if (orderId > 0) _printedOrderIds.add(orderId);
  }

  /// Whether [orderId] has already had its customer receipt printed on this
  /// device this session.
  bool isAlreadyPrinted(int orderId) => _printedOrderIds.contains(orderId);

  /// Clears in-flight tasks and the printed-order cache.
  void clearPrintedHistory() {
    _inFlight.clear();
    _printedOrderIds.clear();
  }

  /// Starts listening for completed Sub-terminal orders and prints their receipts.
  ///
  /// Safe to call multiple times; previous subscription is cancelled first.
  void start() {
    stop(); // cancel any lingering subscription from a previous session
    _running = true;

    // Listen on the unified order feed (which receives order.created, order.updated, order.completed).
    _sub = SocketService.instance.onOrderChanged.listen(_handleEvent);
  }

  /// Stops listening. Called on logout or when the app is disposed.
  void stop() {
    _running = false;
    _sub?.cancel();
    _sub = null;
    _inFlight.clear();
    _printedOrderIds.clear();
  }

  bool get isRunning => _running;

  // ── Core logic ────────────────────────────────────────────────────────────

  Future<void> _handleEvent(OrderEvent event) async {
    // Only the Primary terminal auto-prints receipts for external orders;
    // Sub-terminals stay silent.
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;
    if (!PrintGate.allowed) return;

    // Auto-print on:
    // 1. Any order that has reached Completed status.
    // 2. Any incoming Quick Sale order placed from an external station (Pending or Completed).
    final isExternal = event.isExternalOrder(currentTerminal.id);
    final isExternalQuickSale = isExternal && !event.isDineIn;

    if (!event.isCompleted && !isExternalQuickSale) return;

    final orderId = event.orderId;
    if (orderId <= 0) return;

    // Do not auto-print orders placed locally on this very device
    if (skipOwnTerminal && !isExternal) return;

    // If local checkout UI on Primary POS already printed this order's receipt, skip.
    if (isAlreadyPrinted(orderId)) return;

    // Check if either Kitchen or Order Receipt printing is possible
    final hasKitchenPrinter = await PrinterService.instance.hasKitchenPrinter();
    final roleActive =
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
    if (!hasKitchenPrinter && !roleActive) return;

    if (!_inFlight.add(orderId)) return;

    try {
      await _processCompletedOrder(event);
    } finally {
      _inFlight.remove(orderId);
    }
  }

  Future<void> _processCompletedOrder(OrderEvent event) async {
    final orderId = event.orderId;
    if (orderId <= 0) return;

    // Fetch the full order so we have line items, totals, tax, etc.
    final res = await OrderService.instance.getOrderById(orderId);
    if (res['success'] != true) return;

    Map<String, dynamic>? orderMap;
    if (res['order'] is Map) {
      orderMap = Map<String, dynamic>.from(res['order'] as Map);
    } else if (res['data'] is Map) {
      orderMap = Map<String, dynamic>.from(res['data'] as Map);
    }
    if (orderMap == null) return;
    orderMap['id'] ??= orderId;

    // 1. Kitchen Receipt auto-printing:
    // Auto-prints Kitchen Receipt following the same functionality as orders
    // placed directly on the Primary Terminal.
    if (await PrinterService.instance.hasKitchenPrinter()) {
      try {
        if (event.isDineIn) {
          // If Dine-In order was already printed during Kitchen In, do not reprint.
          if (!DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId)) {
            final kitchenSent = orderMap['kitchen_sent_items'];
            final hadPreviousKitchenSent = kitchenSent is List && kitchenSent.isNotEmpty;
            if (hadPreviousKitchenSent) {
              await ReceiptService.printKitchenDelta(order: orderMap);
            } else {
              await ReceiptService.printKitchenTicket(order: orderMap);
            }
            DineInKitchenAutoPrint.instance.markAsPrinted(orderId);
          }
        } else {
          // Quick Sale order
          if (!QuickSaleKitchenAutoPrint.instance.isAlreadyPrinted(orderId) &&
              !DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId)) {
            await ReceiptService.printKitchenTicket(order: orderMap);
            QuickSaleKitchenAutoPrint.instance.markAsPrinted(orderId);
            DineInKitchenAutoPrint.instance.markAsPrinted(orderId);
          }
        }
      } catch (e) {
        // Non-fatal: order is saved; log error
        // ignore: avoid_print
        print('[ReceiptAutoPrint] Kitchen print failed for order $orderId: $e');
      }
    }

    // 2. Customer Order Receipt auto-printing:
    // Follows the same functionality as orders placed directly on Primary Terminal:
    // Prints if the Primary Terminal has an active order receipt printer and printing is enabled,
    // unless this specific subterminal was explicitly muted locally on this Primary Terminal.
    final isRoleActive =
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
    final isPrimaryPrintEnabled =
        TerminalService.instance.isCurrentTerminalReceiptPrintEnabled();
    final isTerminalAllowed =
        TerminalService.instance.isReceiptPrintEnabledForTerminal(event.terminalId) &&
        (event.isFromSubTerminal || event.printReceipt);

    if (isRoleActive && isPrimaryPrintEnabled && isTerminalAllowed) {
      try {
        final businessName = await ReceiptService.resolveBusinessName();
        await PrinterService.instance.printOrderReceipt(
          ReceiptData(
            businessName: businessName,
            order: ReceiptOrder.fromOrderMap(orderMap),
            items: ReceiptData.itemsFromOrderMap(orderMap),
            paperSize: PaperSize.mm80, // each printer overrides its own roll width
            document: PrintDocument.receipt,
          ),
        );
      } catch (e) {
        // Non-fatal: order is saved; log error
        // ignore: avoid_print
        print('[ReceiptAutoPrint] Order receipt auto-print failed for order $orderId: $e');
      }
    }

    // 3. Mark as printed on Primary POS to guard against duplicate events
    markAsPrinted(orderId);
  }
}
