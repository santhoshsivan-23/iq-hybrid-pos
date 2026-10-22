import 'dart:async';

import 'package:flutter/foundation.dart';

import 'order_service.dart';
import 'print_gate.dart';
import 'printer_service.dart';
import 'receipt_auto_print.dart';
import 'receipt_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Dedicated auto-print service for Quick Sale kitchen tickets.
///
/// Only the **Primary Terminal** auto-prints kitchen tickets when an incoming
/// Quick Sale order arrives from another station (Sub-terminal or Smart Ordering).
/// Sub-terminals stay silent.
///
/// Non-completed Quick Sale orders (e.g. status 'KitchenIn' from Kitchen In (T) screen)
/// are printed here. Completed Quick Sale orders are coordinated sequentially
/// by [ReceiptAutoPrint] to print the kitchen ticket followed by the customer receipt.
class QuickSaleKitchenAutoPrint {
  QuickSaleKitchenAutoPrint._();
  static final QuickSaleKitchenAutoPrint instance = QuickSaleKitchenAutoPrint._();

  StreamSubscription<OrderEvent>? _sub;
  final Set<int> _inFlight = {};
  final Set<int> _printedOrderIds = {};

  /// If true (default), orders placed on this very device will not trigger an
  /// auto-print.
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

  void markAsPrinted(int orderId) {
    if (orderId > 0) _printedOrderIds.add(orderId);
  }

  bool isAlreadyPrinted(int orderId) => _printedOrderIds.contains(orderId);

  void clearPrintedHistory() {
    _inFlight.clear();
    _printedOrderIds.clear();
  }

  Future<void> _handle(OrderEvent event) async {
    final currentTerminal = TerminalService.instance.current;
    if (currentTerminal == null || !currentTerminal.isPrimary) return;
    if (!PrintGate.allowed) return;

    // Dedicated filter: Only act on Quick Sale orders
    if (event.isDineIn) return;

    // Quick Sale Pending orders MUST NEVER auto-print a kitchen ticket.
    // Kitchen ticket prints ONLY when status is 'KitchenIn' or when Completed directly.
    if (event.orderStatus == OrderService.statusPending) return;

    // Completed orders are coordinated by ReceiptAutoPrint (which prints kitchen ticket
    // followed by customer order receipt).
    if (event.isCompleted) return;

    final orderId = event.orderId;
    if (orderId <= 0) return;

    // Do not auto-print orders placed locally on this very device
    if (skipOwnTerminal && event.terminalId != null && event.terminalId == currentTerminal.id) {
      return;
    }

    // If this order was already printed, skip.
    if (isAlreadyPrinted(orderId) || ReceiptAutoPrint.instance.isAlreadyPrinted(orderId)) return;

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
      await ReceiptService.printKitchenTicket(order: order);
    } catch (err) {
      debugPrint('Quick Sale kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
