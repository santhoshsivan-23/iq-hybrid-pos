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
///
/// Unlike Quick Sale auto-print, Dine-In is inherently multi-round:
///   Round 1 → waiter adds "2 Naan"       → Primary prints delta
///   Round 2 → waiter adds "1 Biryani"    → Primary prints delta again
///
/// So instead of tracking *order IDs* (which would block Round 2 after Round 1
/// prints), we track the *batch IDs* returned by `claimKitchenBatch`.
class DineInKitchenAutoPrint {
  DineInKitchenAutoPrint._();
  static final DineInKitchenAutoPrint instance = DineInKitchenAutoPrint._();

  StreamSubscription<OrderEvent>? _sub;

  /// Orders currently being processed — prevents concurrent duplicate calls
  /// for the same order from overlapping Firestore snapshots.
  final Set<int> _inFlight = {};

  /// Kitchen batch IDs that this device already printed — fine-grained enough
  /// to allow the same order to print multiple rounds.
  final Set<int> _printedBatchIds = {};

  /// Coarse-grained guard for completed-order printing.  Callers like
  /// [ReceiptAutoPrint] call [markAsPrinted] with the *order* ID when they
  /// print the final kitchen ticket at completion.  That prevents this service
  /// from double-printing on the completion event.
  final Set<int> _completedOrderIds = {};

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
    _printedBatchIds.clear();
    _completedOrderIds.clear();
  }

  /// Call when the completion path (e.g. [ReceiptAutoPrint]) already printed
  /// the kitchen ticket for a completed order, so this service will not
  /// double-print on the completion event.
  void markAsPrinted(int orderId) {
    if (orderId > 0) _completedOrderIds.add(orderId);
  }

  /// Whether the order's *completion* kitchen ticket was already printed.
  ///
  /// For multi-round gating, callers should check [isBatchPrinted] instead.
  bool isAlreadyPrinted(int orderId) => _completedOrderIds.contains(orderId);

  /// Whether a specific kitchen batch has already been printed.
  bool isBatchPrinted(int batchId) => _printedBatchIds.contains(batchId);

  /// Clears all caches.
  void clearPrintedHistory() {
    _inFlight.clear();
    _printedBatchIds.clear();
    _completedOrderIds.clear();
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
    if (skipOwnTerminal && !event.isExternalOrder(currentTerminal.id)) return;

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

      // printKitchenDelta internally calls claimKitchenBatch which will
      // return null if there are no new items since the last claim.
      // This naturally handles multi-round dedup without blocking.
      final result = await ReceiptService.printKitchenDelta(order: order);

      if (result.printed) {
        debugPrint('[DineInKitchenAutoPrint] printed delta for order $orderId '
            '(new: ${result.newCount}, void: ${result.voidCount})');
      }
    } catch (err) {
      debugPrint('Dine-In kitchen auto-print failed for order $orderId: $err');
    } finally {
      _inFlight.remove(orderId);
    }
  }
}
