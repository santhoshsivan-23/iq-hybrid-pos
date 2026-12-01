import 'dart:async';

import 'package:flutter/foundation.dart';

import 'order_service.dart';
import 'print_gate.dart';
import 'printer_service.dart';
import 'receipt_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Dedicated auto-print service for Dine-In kitchen tickets.
///
/// Only the **Primary Terminal** auto-prints kitchen tickets when an incoming
/// Dine-In order/item arrives from another station (Sub-terminal or Smart Ordering).
/// Sub-terminals stay silent.
///
/// Uses [ReceiptService.printKitchenDelta] to send unsent items round-by-round
/// via `claimKitchenBatch`.
class DineInKitchenAutoPrint {
  DineInKitchenAutoPrint._();
  static final DineInKitchenAutoPrint instance = DineInKitchenAutoPrint._();

  StreamSubscription<OrderEvent>? _sub;
  final Set<int> _inFlight = {};

  bool get isRunning => _sub != null;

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
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;
    if (!PrintGate.allowed) return;

    // Dedicated filter: Only act on Dine-In orders
    if (!event.isDineIn) return;

    // Dine-In completed orders MUST NEVER trigger a kitchen print
    // (kitchen tickets are sent round-by-round during Kitchen In).
    if (event.isCompleted) return;

    if (!await PrinterService.instance.hasKitchenPrinter() &&
        !await PrinterService.instance.hasActiveUsbLabelPrinter()) {
      return;
    }

    final orderId = event.orderId;
    if (orderId <= 0 || !_inFlight.add(orderId)) return;

    try {
      final res = await OrderService.instance.getOrderById(orderId);
      if (res['success'] != true) return;

      final order = res['order'] is Map
          ? Map<String, dynamic>.from(res['order'] as Map)
          : null;
      if (order == null) return;

      await ReceiptService.printKitchenDelta(order: order);
    } catch (err) {
      debugPrint('Dine-In kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
