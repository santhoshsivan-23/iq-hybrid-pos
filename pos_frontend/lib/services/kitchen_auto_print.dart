import 'dart:async';

import 'package:flutter/foundation.dart';

import 'order_service.dart';
import 'print_gate.dart';
import 'printer_service.dart';
import 'receipt_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Prints the kitchen copy of orders that arrive from another terminal.
///
/// Only the **Primary Terminal** auto-prints kitchen tickets when an incoming order
/// arrives from another station (Sub-terminal or Smart Ordering).
/// Sub-terminals stay silent.
///
/// Deliberately a service rather than a widget. Printing must not depend on
/// which screen happens to be open — an order arriving while the cashier is in
/// Inventory has to reach the kitchen just the same — and a widget's lifetime
/// is exactly the wrong thing to hang that on.
///
/// Duplicate protection is guaranteed through server-side claims:
/// - [ReceiptService.printKitchenDelta] claims via `claimKitchenBatch`
/// - [ReceiptService.printKitchenTicket] claims via `claimKitchenPrint`
/// Only the winning terminal gets to print the kitchen copy.
class KitchenAutoPrint {
  KitchenAutoPrint._();
  static final KitchenAutoPrint instance = KitchenAutoPrint._();

  StreamSubscription<OrderEvent>? _sub;

  /// Orders currently being fetched-and-printed to avoid redundant round trips.
  final Set<int> _inFlight = {};

  bool get isRunning => _sub != null;

  /// Begins watching the live order feed. Safe to call more than once.
  void start() {
    if (_sub != null) return;
    _sub = SocketService.instance.onOrderChanged.listen(_handle);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _inFlight.clear();
  }

  Future<void> _handle(OrderEvent event) async {
    // Only the Primary terminal auto-prints kitchen tickets for external orders.
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;
    if (!PrintGate.allowed) return;

    // For Dine-In orders, KitchenAutoPrint acts only when entering the kitchen (KitchenIn / Pending / New).
    // A Dine-In order reaching Completed status must NEVER trigger an automatic kitchen print
    // because the kitchen already received the food ticket during Kitchen In.
    if (event.isDineIn && event.isCompleted) return;

    // An order this terminal placed/handled itself has already printed through
    // the local screen's own print path.
    final mine = event.terminalId;
    final here = currentTerminal.id;
    if (mine != null && here != null && mine == here) return;

    // Check if receipt/ticket printing is enabled for the originating terminal.
    if (!event.printReceipt) return;
    if (!TerminalService.instance.isReceiptPrintEnabledForTerminal(event.terminalId)) {
      return;
    }

    // Check if this device actually has an active kitchen printer configured.
    // If no kitchen printer is connected to this terminal, skip quietly.
    if (!await PrinterService.instance.hasKitchenPrinter()) return;

    final orderId = event.orderId;
    if (orderId <= 0 || !_inFlight.add(orderId)) return;

    try {
      // The broadcast carries a summary; fetch full order details for line items.
      final res = await OrderService.instance.getOrderById(orderId);
      if (res['success'] != true) return;

      final order = res['order'] is Map
          ? Map<String, dynamic>.from(res['order'] as Map)
          : null;
      if (order == null) return;

      if (event.isDineIn) {
        await ReceiptService.printKitchenDelta(order: order);
      } else {
        await ReceiptService.printKitchenTicket(order: order);
      }
    } catch (err) {
      // A failed auto-print must never crash the app. The order is still in DB
      // and kitchen boards, and can be reprinted manually.
      debugPrint('Kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
