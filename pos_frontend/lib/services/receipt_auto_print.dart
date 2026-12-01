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

  /// Active local Quick Sale checkouts currently placing a Completed order on
  /// this Primary terminal before [markAsPrinted] runs with the new `orderId`.
  ///
  /// Because the backend emits `order.created` over Socket.IO before the HTTP
  /// `POST /api/orders` response reaches [OrderService.placeOrder], incoming
  /// own-terminal Quick Sale events wait briefly for these checkouts to settle
  /// so [markAsPrinted] suppresses a duplicate auto-print.
  final Map<Object, Completer<void>> _localQuickSaleCheckouts = {};

  /// Orders this device has already put a customer receipt on paper for —
  /// either through this listener or through a local checkout screen that
  /// printed the receipt itself before saving the status change.
  ///
  /// This is the guard that actually matters for cross-terminal duplicates:
  /// `event.terminalId` on an `order.updated` broadcast reflects the order's
  /// *originating* terminal (set once, at creation), not whoever just
  /// changed its status. A table that was Kitchen In'd from a Sub Terminal
  /// and then completed on this Primary POS still carries the Sub's
  /// terminal id, so the `terminalId == here` check below cannot catch it —
  /// without this cache the local checkout print and this listener's print
  /// both fire for the same order.
  final Set<int> _printedOrderIds = {};

  /// Marks an in-flight local Quick Sale checkout so incoming own-terminal
  /// Quick Sale socket events wait until `orderId` is known and marked printed.
  Object beginLocalQuickSaleCheckout() {
    final token = Object();
    _localQuickSaleCheckouts[token] = Completer<void>();
    return token;
  }

  /// Releases a token obtained from [beginLocalQuickSaleCheckout].
  void endLocalQuickSaleCheckout(Object token) {
    final completer = _localQuickSaleCheckouts.remove(token);
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _completeAllLocalQuickSaleCheckouts() {
    if (_localQuickSaleCheckouts.isEmpty) return;
    final completers = _localQuickSaleCheckouts.values.toList(growable: false);
    _localQuickSaleCheckouts.clear();
    for (final c in completers) {
      if (!c.isCompleted) c.complete();
    }
  }

  Future<void> _waitForLocalQuickSaleCheckouts() async {
    while (_localQuickSaleCheckouts.isNotEmpty) {
      final pending = _localQuickSaleCheckouts.values
          .map((c) => c.future)
          .toList(growable: false);
      try {
        await Future.wait(pending).timeout(const Duration(seconds: 20));
      } catch (_) {
        break;
      }
    }
  }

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
    _completeAllLocalQuickSaleCheckouts();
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
    _printedOrderIds.clear();
    _completeAllLocalQuickSaleCheckouts();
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

    // If this Primary terminal is mid-flight placing a Completed Quick Sale
    // order, wait for placeOrder() to register markAsPrinted(orderId) first so
    // the socket broadcast cannot trigger a duplicate Order Receipt.
    final isOwnTerminalQuickSale = !event.isDineIn &&
        !event.isSmartOrdering &&
        (event.terminalId == null || event.terminalId == currentTerminal.id);
    if (isOwnTerminalQuickSale && _localQuickSaleCheckouts.isNotEmpty) {
      await _waitForLocalQuickSaleCheckouts();
    }

    // If local checkout UI on Primary POS already printed this order's receipt, skip.
    if (isAlreadyPrinted(orderId)) return;

    if (!_inFlight.add(orderId)) return;

    try {
      // Check that either Order Receipt role or a USB Label Printer is active
      // and re-verify printed cache after awaiting so a concurrent
      // markAsPrinted still suppresses duplicates.
      final roleActive =
          await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
      final labelActive =
          await PrinterService.instance.hasActiveUsbLabelPrinter();
      if ((!roleActive && !labelActive) || isAlreadyPrinted(orderId)) return;

      await _printReceiptForOrder(orderId);
    } finally {
      _inFlight.remove(orderId);
    }
  }

  Future<void> _printReceiptForOrder(int orderId) async {
    if (orderId <= 0) return;

    // Check that either Order Receipt role or USB Label Printer is enabled before fetch.
    final roleActive =
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt);
    final labelActive =
        await PrinterService.instance.hasActiveUsbLabelPrinter();
    if (!roleActive && !labelActive) return;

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
