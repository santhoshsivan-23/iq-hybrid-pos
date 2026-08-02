import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/notification_sound.dart';
import '../services/socket_service.dart';
import '../services/terminal_service.dart';

/// Wraps the POS shell and surfaces orders arriving from other terminals.
///
/// Only the Primary terminal subscribes. A Sub terminal has no kitchen and no
/// receipt printer, so telling its user that a different waiter sent an order
/// would be noise they cannot act on.
///
/// Alerts stack in the top-right and expire on their own. During a rush several
/// can land at once, so they are a queue rather than a single banner that each
/// new order would overwrite before anyone read it.
class IncomingOrderAlerts extends StatefulWidget {
  final Widget child;

  /// Fired for every incoming order so the host can refresh whatever list it
  /// is showing — this widget owns the alert, not the data.
  final void Function(OrderEvent event)? onOrderReceived;

  const IncomingOrderAlerts({
    super.key,
    required this.child,
    this.onOrderReceived,
  });

  @override
  State<IncomingOrderAlerts> createState() => _IncomingOrderAlertsState();
}

class _IncomingOrderAlertsState extends State<IncomingOrderAlerts> {
  StreamSubscription<OrderEvent>? _sub;
  final List<OrderEvent> _alerts = [];
  final Map<int, Timer> _timers = {};

  static const int _maxVisible = 4;
  static const Duration _dismissAfter = Duration(seconds: 12);

  @override
  void initState() {
    super.initState();

    if (TerminalService.instance.current?.isPrimary ?? false) {
      _sub = SocketService.instance.onOrderCreated.listen(_handleOrder);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    super.dispose();
  }

  void _handleOrder(OrderEvent event) {
    if (!mounted) return;

    NotificationSound.instance.playNewOrder();
    widget.onOrderReceived?.call(event);

    setState(() {
      _alerts.insert(0, event);
      // Cap the stack so a burst cannot cover the screen the cashier is using.
      while (_alerts.length > _maxVisible) {
        final dropped = _alerts.removeLast();
        _timers.remove(dropped.orderId)?.cancel();
      }
    });

    _timers[event.orderId]?.cancel();
    _timers[event.orderId] = Timer(_dismissAfter, () => _dismiss(event.orderId));
  }

  void _dismiss(int orderId) {
    _timers.remove(orderId)?.cancel();
    if (!mounted) return;
    setState(() => _alerts.removeWhere((e) => e.orderId == orderId));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_alerts.isNotEmpty)
          Positioned(
            top: 16,
            right: 16,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: _alerts
                    .map((event) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _AlertCard(
                            event: event,
                            onDismiss: () => _dismiss(event.orderId),
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
      ],
    );
  }
}

class _AlertCard extends StatelessWidget {
  final OrderEvent event;
  final VoidCallback onDismiss;

  const _AlertCard({required this.event, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final accent =
        event.isDineIn ? AppConstants.posGreen : const Color(0xFF6366F1);

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 340,
        decoration: BoxDecoration(
          color: AppConstants.posSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5E7EB)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Colour bar rather than a full tint, so the card stays readable
            // against the light POS background.
            Container(
              width: 5,
              height: 96,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(13),
                  bottomLeft: Radius.circular(13),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          event.isDineIn
                              ? Icons.room_service_rounded
                              : Icons.shopping_bag_rounded,
                          size: 17,
                          color: accent,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            event.isDineIn
                                ? 'New dine-in order'
                                : 'New quick sale',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppConstants.posTextDark,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: onDismiss,
                          borderRadius: BorderRadius.circular(6),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(Icons.close_rounded,
                                size: 15, color: AppConstants.posTextLight),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      event.subjectLabel,
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posTextDark,
                        letterSpacing: -0.3,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${event.orderNumber} · ${event.itemCount} '
                      '${event.itemCount == 1 ? "item" : "items"} · '
                      '₹${event.grandTotal.toStringAsFixed(2)}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: AppConstants.posTextMedium,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        const Icon(Icons.tablet_mac_rounded,
                            size: 12, color: AppConstants.posTextLight),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            event.username == null || event.username!.isEmpty
                                ? event.terminalName
                                : '${event.terminalName} · ${event.username}',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: AppConstants.posTextLight,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
