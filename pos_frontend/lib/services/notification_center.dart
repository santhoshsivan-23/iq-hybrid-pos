import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notification_sound.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

// ══════════════════════════════════════════════════════
//  NOTIFICATION CENTRE
//
//  Orders arriving from the floor, collected in the header instead of thrown
//  across the screen.
//
//  The previous behaviour stacked a card per order over whatever the cashier
//  was doing. During a rush that is four cards covering the cart they are
//  ringing, each one gone twelve seconds later whether or not anybody read it —
//  so the interruption was guaranteed and the information was not.
//
//  This keeps the interruption to a badge and the information for as long as
//  anyone wants it: the last ten orders, newest first, waiting behind a bell.
//  The sound stays, because a pass that is not looking at the screen still has
//  to know a ticket landed.
// ══════════════════════════════════════════════════════

/// One order that arrived from another terminal.
///
/// Only the two things the counter acts on: which order it is, and which
/// station rang it. Everything else about the order lives on the boards, and
/// duplicating it here would be a second copy to go stale.
class OrderNotification {
  final int orderId;
  final String orderNumber;
  final String terminalName;
  final DateTime receivedAt;

  const OrderNotification({
    required this.orderId,
    required this.orderNumber,
    required this.terminalName,
    required this.receivedAt,
  });

  Map<String, dynamic> toJson() => {
        'order_id': orderId,
        'order_number': orderNumber,
        'terminal_name': terminalName,
        'received_at': receivedAt.toIso8601String(),
      };

  factory OrderNotification.fromJson(Map<String, dynamic> json) {
    return OrderNotification(
      orderId: json['order_id'] is int
          ? json['order_id'] as int
          : int.tryParse('${json['order_id']}') ?? 0,
      orderNumber: json['order_number']?.toString() ?? '',
      terminalName: json['terminal_name']?.toString() ?? 'Unknown terminal',
      receivedAt:
          DateTime.tryParse(json['received_at']?.toString() ?? '') ??
              DateTime.now(),
    );
  }
}

class NotificationCenter extends ChangeNotifier {
  NotificationCenter._();
  static final NotificationCenter instance = NotificationCenter._();

  /// How many orders the bell remembers.
  ///
  /// Ten is about a service's worth of recent arrivals and fits a dropdown
  /// without scrolling. An eleventh pushes the oldest off — this is a "what
  /// just happened" list, and Sales History is where the full record lives.
  static const int maxItems = 10;

  static const String _prefsKey = 'header_order_notifications';

  final List<OrderNotification> _items = [];

  StreamSubscription<OrderEvent>? _sub;

  /// Newest first. Always displays only the latest 10 orders.
  List<OrderNotification> get items => List.unmodifiable(_items);

  /// The notification count reflects the actual number of notifications
  /// for the latest 10 orders only (0 to 10).
  /// Resets to 0 only when the user clicks the Clear button.
  int get unreadCount => _items.length;
  int get count => _items.length;
  bool get hasUnread => _items.isNotEmpty;

  /// Begins collecting. Safe to call more than once.
  ///
  /// Restores the stored list first so a restart mid-service does not open on
  /// an empty bell — the orders it is about are still on the boards.
  Future<void> start() async {
    await _restore();

    var current = TerminalService.instance.current;
    current ??= await TerminalService.instance.loadStoredTerminal();

    // Only explicitly stop if this terminal is definitely configured as a Sub terminal.
    // If Primary or unconfigured, keep collecting notifications.
    if (current != null && current.isSub) {
      await stop();
      return;
    }

    if (_sub != null) return;
    _sub = SocketService.instance.onOrderCreated.listen(_handle);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void _handle(OrderEvent event) {
    if (event.orderId <= 0) return;

    // Orders rung at the counter are not news to the counter. `onOrderCreated`
    // already drops this terminal's own; this additionally checks via the
    // broader isExternalOrder helper so any external station (Sub, Smart
    // Ordering, a second Primary) triggers the bell.
    final currentId = TerminalService.instance.current?.id;
    if (!event.isExternalOrder(currentId)) return;

    // Play notification sound on arrival of external order/update event
    NotificationSound.instance.playNewOrder();

    // Remove older entry for the same order if present so the update moves to the top
    _items.removeWhere((n) => n.orderId == event.orderId);

    _items.insert(
      0,
      OrderNotification(
        orderId: event.orderId,
        orderNumber: event.orderNumber.isNotEmpty ? event.orderNumber : 'ORD-${event.orderId}',
        terminalName: event.terminalName.isNotEmpty ? event.terminalName : 'Handheld',
        receivedAt: event.receivedAt,
      ),
    );
    while (_items.length > maxItems) {
      _items.removeLast();
    }

    notifyListeners();
    unawaited(_persist());
  }

  @visibleForTesting
  void handleOrderForTesting(OrderEvent event) => _handle(event);

  /// Retained for backwards compatibility.
  /// The count resets to 0 only when the user clicks the Clear button.
  void markAllRead() {
    // No-op: If notifications are not cleared, the count remains unchanged.
  }

  /// Empties the list and resets the notification count to 0 when the user clicks the "Clear" button.
  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'items': _items.map((n) => n.toJson()).toList(),
        }),
      );
    } catch (_) {
      // A list that fails to save is worth nothing to interrupt anybody over —
      // it is still correct in memory for this session.
    }
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final storedItems = decoded['items'];
      if (storedItems is List) {
        _items
          ..clear()
          ..addAll(storedItems.whereType<Map>().map(
              (e) => OrderNotification.fromJson(Map<String, dynamic>.from(e))));
        while (_items.length > maxItems) {
          _items.removeLast();
        }
      }

      notifyListeners();
    } catch (_) {
      // Corrupt storage is not worth failing a launch over. Starting empty is
      // the same state a fresh install would be in.
    }
  }
}
