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
  final Set<int> _printedOrderIds = {};

  /// If true (default), orders placed on this very device will not trigger an
  /// auto-print (local screen handles its own printing).
  bool skipOwnTerminal = true;

  bool get isRunning => _sub != null;

  void start() {
    if (_sub != null) return;
    _sub = SocketService.instance.onOrderChanged.listen(_handle);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _inFlight.clear();
    _printedOrderIds.clear();
  }

  /// Call right before (or immediately after) a local screen prints an
  /// order's kitchen ticket itself, so this listener does not print a
  /// second copy when the resulting `order.updated` or snapshot event arrives.
  void markAsPrinted(int orderId) {
    if (orderId > 0) _printedOrderIds.add(orderId);
  }

  /// Whether [orderId] has already had its kitchen ticket printed on this device this session.
  bool isAlreadyPrinted(int orderId) => _printedOrderIds.contains(orderId);

  /// Clears in-flight tasks and the printed-order cache.
  void clearPrintedHistory() {
    _inFlight.clear();
    _printedOrderIds.clear();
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

    final orderId = event.orderId;
    if (orderId <= 0) return;

    // Do not auto-print orders placed locally on this very device
    if (skipOwnTerminal && event.terminalId != null && event.terminalId == currentTerminal.id) {
      return;
    }

    // Fast-path duplicate check: if this device already printed it locally, skip.
    if (isAlreadyPrinted(orderId)) return;

    if (!await PrinterService.instance.hasKitchenPrinter()) return;

    if (!_inFlight.add(orderId)) return;

    try {
      final res = await OrderService.instance.getOrderById(orderId);
      if (res['success'] != true) return;

      Map<String, dynamic>? order;
      if (res['order'] is Map) {
        order = Map<String, dynamic>.from(res['order'] as Map);
      } else if (res['data'] is Map) {
        order = Map<String, dynamic>.from(res['data'] as Map);
      }
      if (order == null) return;
      order['id'] ??= orderId;

      markAsPrinted(orderId);
      await ReceiptService.printKitchenDelta(order: order);
    } catch (err) {
      debugPrint('Dine-In kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
