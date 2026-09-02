import 'dart:async';

import '../models/receipt_model.dart';
import '../models/receipt_routing_model.dart';
import '../printing/esc_pos.dart';
import '../services/order_service.dart';
import '../services/print_gate.dart';
import '../services/printer_service.dart';
import '../services/receipt_service.dart';
import '../services/socket_service.dart';
import '../services/terminal_service.dart';

/// Listens on [SocketService.onOrderChanged] for orders whose originating
/// terminal has `print_receipt` enabled, then silently prints the customer
/// receipt on this Primary device's receipt printer.
///
/// Only the **Primary Terminal** auto-prints customer receipts for external orders;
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

  /// Order IDs that have already had an order receipt printed (either via
  /// auto-print or local payment completion).
  final Set<int> _printedOrderIds = {};

  static const int _maxHistory = 500;

  /// Marks an order ID as printed so ReceiptAutoPrint will never print a duplicate copy.
  void markAsPrinted(int orderId) {
    if (orderId <= 0) return;
    if (_printedOrderIds.length >= _maxHistory) {
      _printedOrderIds.clear();
    }
    _printedOrderIds.add(orderId);
  }

  /// Whether an order ID has already been marked as printed.
  bool isAlreadyPrinted(int orderId) => _printedOrderIds.contains(orderId);

  /// Clears the printed order cache (for testing or reset).
  void clearPrintedHistory() {
    _printedOrderIds.clear();
    _inFlight.clear();
  }

  /// Starts listening for completed Sub-terminal orders and prints their receipts.
  ///
  /// Safe to call multiple times; previous subscription is cancelled first.
  void start() {
    stop(); // cancel any lingering subscription from a previous session
    _running = true;

    // Listen on the unified order feed (which receives both order.created and order.updated).
    _sub = SocketService.instance.onOrderChanged.listen(_handleEvent);
  }

  /// Stops listening. Called on logout or when the app is disposed.
  void stop() {
    _running = false;
    _sub?.cancel();
    _sub = null;
    _inFlight.clear();
  }

  bool get isRunning => _running;

  // ── Core logic ────────────────────────────────────────────────────────────

  Future<void> _handleEvent(OrderEvent event) async {
    // Only the Primary terminal auto-prints customer receipts for external orders;
    // Sub-terminals stay silent.
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;
    if (!PrintGate.allowed) return;

    // Only act on orders that have reached Completed status.
    if (!event.isCompleted) return;

    final orderId = event.orderId;
    if (orderId <= 0) return;

    // Deduplication: if this order was already printed, skip it.
    if (_printedOrderIds.contains(orderId)) return;

    // Check if receipt printing is enabled for the originating terminal.
    if (!event.printReceipt) return;
    if (!TerminalService.instance.isReceiptPrintEnabledForTerminal(event.terminalId)) {
      return;
    }

    // By default, skip orders completed on this device — the payment/completion screen
    // already handled the direct receipt preview/print for the local operator.
    if (skipOwnTerminal) {
      final here = currentTerminal.id;
      if (event.terminalId != null && event.terminalId == here) return;
    }

    // Check that the Order Receipt role is active and a printer is available locally.
    final roleActive =
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
    if (!roleActive) return;

    if (!_inFlight.add(orderId)) return;

    try {
      await _printReceiptForOrder(orderId);
      markAsPrinted(orderId);
    } finally {
      _inFlight.remove(orderId);
    }
  }

  Future<void> _printReceiptForOrder(int orderId) async {
    if (orderId <= 0) return;

    // Check that the Order Receipt role is enabled before the expensive fetch.
    final roleActive =
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
    if (!roleActive) return;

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

    final businessName = await ReceiptService.resolveBusinessName();

    try {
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
      // Non-fatal: the order is already saved; a failed auto-print is logged
      // but must not surface as a crash or user-visible error.
      // ignore: avoid_print
      print('[ReceiptAutoPrint] Auto-print failed for order $orderId: $e');
    }
  }
}
