import 'dart:async';

import 'package:flutter/foundation.dart';

import 'order_service.dart';
import 'print_gate.dart';
import 'receipt_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Prints the kitchen copy of orders that arrive from another terminal.
///
/// Only the Primary terminal auto-prints incoming orders from external devices
/// (such as pos_subterminal_app or Smart Ordering). Sub terminals do not
/// auto-print incoming orders even if a printer is connected.
///
/// Deliberately a service rather than a widget. Printing must not depend on
/// which screen happens to be open — an order arriving while the cashier is in
/// Inventory has to reach the kitchen just the same — and a widget's lifetime
/// is exactly the wrong thing to hang that on.
///
/// Duplicate protection is not this class's job: every print goes through
/// [ReceiptService.printKitchenDelta], which claims what the order still owes
/// the kitchen on the server first. That is what makes it safe for this to fire
/// on the same order as a button press, or on a broadcast a reconnecting socket
/// delivers twice.
///
/// It is also what makes a waiter's second round work. The handheld sends the
/// whole table, but the kitchen has already been told about the first round, so
/// what prints here is the difference — the drinks that were just added, not
/// the meal already on the stove.
class KitchenAutoPrint {
  KitchenAutoPrint._();
  static final KitchenAutoPrint instance = KitchenAutoPrint._();

  StreamSubscription<OrderEvent>? _sub;

  /// Orders currently being fetched-and-printed, so a second broadcast for the
  /// same order cannot start a second round trip while the first is still in
  /// flight. The server claim would reject the duplicate anyway; this just
  /// avoids the wasted work and the confusing double request in the log.
  final Set<int> _inFlight = {};

  bool get isRunning => _sub != null;

  /// Begins watching the live order feed. Safe to call more than once.
  ///
  /// Call after the terminal is known — [PrintGate] is read per event rather
  /// than here, so a device that picks its terminal later starts behaving
  /// correctly without needing to be restarted.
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
    // Only the Primary terminal auto-prints incoming orders from other devices
    // (such as pos_subterminal_app, Smart Ordering, or other stations).
    // Sub terminals must NOT print receipts for external orders.
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;

    // Dine-In only. A Quick Sale rung on a handheld is acknowledged by hand on
    // the Kitchen In (T) board, where the operator decides when it starts
    // cooking — auto-printing those would take that decision away.
    if (!event.isDineIn) return;

    // An order this terminal placed itself has already printed through the
    // Dine-In screen's own Kitchen In path.
    final mine = event.terminalId;
    final here = PrintGate.terminalId;
    if (mine != null && here != null && mine == here) return;

    final orderId = event.orderId;
    if (orderId <= 0 || !_inFlight.add(orderId)) return;

    try {
      // The broadcast carries a summary, not the item list, and the kitchen
      // ticket is nothing but the item list — so the full row is fetched here.
      final res = await OrderService.instance.getOrderById(orderId);
      if (res['success'] != true) return;

      final order = res['order'] is Map
          ? Map<String, dynamic>.from(res['order'] as Map)
          : null;
      if (order == null) return;

      await ReceiptService.printKitchenDelta(order: order);
    } catch (err) {
      // A failed auto-print must never take the app down with it. The order is
      // still on the kitchen board and still printable by hand, which is the
      // fallback this quietly leaves intact.
      debugPrint('Kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
