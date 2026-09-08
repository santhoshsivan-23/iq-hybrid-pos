import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/order_service.dart';
import '../services/receipt_service.dart';
import '../services/socket_service.dart';
import '../utils/currency.dart';

// ══════════════════════════════════════════════════════
//  KITCHEN IN (T) — QUICK SALE TICKETS
//
//  Every Quick Sale waiting on the kitchen, whichever station rang it: a waiter
//  on a handheld, or the cashier parking one as Pending at the counter.
//  Deliberately a separate board from Kitchen In: that one is Dine-In, where a
//  table is waiting and completing frees the table. These have no table, and
//  the counter prints the receipt.
//
//  A ticket moves violet -> orange -> gone:
//    Pending   (violet) — just arrived, nobody has started it
//    KitchenIn (orange) — the kitchen has picked it up; ticket has printed
//    Completed          — paid, receipt printed, drops off this board
//
//  Printing follows the same path: the kitchen ticket prints once, when the
//  order enters the kitchen, and the customer receipt prints once, at
//  completion. Completing a still-violet ticket prints both, because the
//  kitchen still needs its copy of an order nobody moved through the board.
// ══════════════════════════════════════════════════════

/// Violet: a new ticket nobody has acknowledged yet.
const Color _kPendingAccent = Color(0xFF8B5CF6);
const Color _kPendingBg     = Color(0xFFF3E8FF);
const Color _kPendingBorder = Color(0xFFE9D5FF);
const Color _kPendingDeep   = Color(0xFF5B21B6);

/// Orange: in the kitchen. Matches the existing Kitchen In board exactly, so
/// the same state reads the same on both screens.
const Color _kKitchenAccent = Color(0xFFF59E0B);
const Color _kKitchenBg     = Color(0xFFFFF7ED);
const Color _kKitchenBorder = Color(0xFFFFE0A3);
const Color _kKitchenDeep   = Color(0xFF92400E);

class KitchenInTScreen extends StatefulWidget {
  final VoidCallback? onMenuToggle;

  const KitchenInTScreen({super.key, this.onMenuToggle});

  @override
  State<KitchenInTScreen> createState() => _KitchenInTScreenState();
}

class _KitchenInTScreenState extends State<KitchenInTScreen> {
  bool _isLoading = true;
  List<dynamic> _orders = [];

  /// Tracks order IDs that have their item details expanded.
  final Set<int> _expandedOrderIds = {};

  /// Orders with a status change in flight, so a card cannot be double-tapped
  /// into two conflicting writes.
  final Set<int> _busyIds = {};

  StreamSubscription<OrderEvent>? _orderSub;

  /// Set when a live order lands while a status write is in flight. Refetching
  /// mid-write would overwrite the optimistic update with a row the server has
  /// not committed yet, so the refresh waits for the write to finish.
  bool _refreshQueued = false;

  @override
  void initState() {
    super.initState();
    _fetchOrders();

    // Subscribed here rather than relying on the shell to rebuild this screen:
    // that path only fires on a Primary terminal with the alert overlay
    // mounted, and a board that silently stops updating is worse than one that
    // never did. Refetching is cheap and idempotent.
    _orderSub = SocketService.instance.onOrderChanged.listen(_onLiveOrder);
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    super.dispose();
  }

  void _onLiveOrder(OrderEvent event) {
    if (!mounted) return;
    // Dine-In belongs to the Kitchen In board, not this one.
    if (event.isDineIn) return;

    if (_busyIds.isNotEmpty) {
      _refreshQueued = true;
      return;
    }
    _fetchOrders(showSpinner: false);
  }

  /// Pulls both live columns of the board.
  ///
  /// Two calls rather than one unfiltered fetch: without a status filter this
  /// would drag down every completed Quick Sale ever rung.
  ///
  /// [showSpinner] is false for a socket-driven refresh — blanking the board to
  /// a spinner every time another terminal rings an order would make it
  /// unusable during a rush.
  Future<void> _fetchOrders({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);

    final pending = await OrderService.instance.getQuickSaleOrders(
      status: OrderService.statusPending,
    );
    final kitchen = await OrderService.instance.getQuickSaleOrders(
      status: OrderService.statusKitchenIn,
    );

    if (!mounted) return;

    final merged = <dynamic>[
      if (pending['success'] == true) ...(pending['orders'] as List<dynamic>? ?? []),
      if (kitchen['success'] == true) ...(kitchen['orders'] as List<dynamic>? ?? []),
    ];

    // Newest first, so a ticket that just landed is at the top of the board.
    merged.sort((a, b) {
      final aAt = (a as Map<String, dynamic>)['created_at'] as String? ?? '';
      final bAt = (b as Map<String, dynamic>)['created_at'] as String? ?? '';
      return bAt.compareTo(aAt);
    });

    setState(() {
      _orders = merged;
      _isLoading = false;
    });
  }

  String _statusOf(Map<String, dynamic> order) =>
      order['order_status'] as String? ?? OrderService.statusPending;

  bool _isPending(Map<String, dynamic> order) =>
      _statusOf(order) == OrderService.statusPending;

  // ── ACTIONS ───────────────────────────────────────────────────

  /// Releases a finished write and runs any refresh that arrived during it.
  void _finishWrite(int orderId) {
    _busyIds.remove(orderId);
    if (_busyIds.isEmpty && _refreshQueued) {
      _refreshQueued = false;
      _fetchOrders(showSpinner: false);
    }
  }

  /// Violet -> orange, and the kitchen ticket prints.
  ///
  /// The ticket stays on this board; only its colour and its buttons change, so
  /// the kitchen can see what it has already started. Printing happens after
  /// the status write succeeds — a ticket on paper for an order the server
  /// still thinks is untouched is the one failure worth avoiding here.
  Future<void> _moveToKitchen(Map<String, dynamic> order) async {
    final orderId = AppConstants.parseInt(order['id']);
    if (_busyIds.contains(orderId)) return;
    setState(() => _busyIds.add(orderId));

    final res = await OrderService.instance.updateOrderStatus(
      orderId,
      OrderService.statusKitchenIn,
    );

    if (!mounted) return;

    if (res['success'] != true) {
      setState(() => _finishWrite(orderId));
      _showSnackBar(
        res['message'] as String? ?? 'Could not update the order.',
        isError: true,
      );
      return;
    }

    setState(() {
      // Update in place from the status we know the server accepted, rather
      // than refetching the whole board and losing the operator's scroll.
      final idx = _orders.indexWhere(
        (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
      );
      if (idx >= 0) {
        (_orders[idx] as Map<String, dynamic>)['order_status'] =
            OrderService.statusKitchenIn;
      }
      _finishWrite(orderId);
    });

    final printed = await ReceiptService.printKitchenTicket(order: order);
    if (!mounted) return;

    _showSnackBar(printed == null
        ? 'Order sent to the kitchen.'
        : printed.success
            ? 'Order sent to the kitchen. Kitchen ticket printed.'
            : 'Order sent to the kitchen, but the ticket did not print.');
  }

  /// Closes the ticket and prints the customer receipt.
  ///
  /// No table to free — a Quick Sale never had one. Printing happens only after
  /// the status write succeeds, so a failed close never leaves printed paper for
  /// an order still sitting open on the board.
  ///
  /// A ticket completed while still violet never passed through Kitchen In, so
  /// the kitchen has no copy of an order the customer is being charged for. The
  /// ticket prints here, before the receipt.
  ///
  /// Asked for unconditionally rather than only when the card looks violet: the
  /// claim on the server is the real answer, and it already accounts for prints
  /// this screen never saw. A card can go stale between a refresh and a press.
  Future<void> _completeOrder(Map<String, dynamic> order) async {
    final orderId = AppConstants.parseInt(order['id']);
    if (_busyIds.contains(orderId)) return;

    setState(() => _busyIds.add(orderId));

    final res = await OrderService.instance.updateOrderStatus(
      orderId,
      OrderService.statusCompleted,
    );

    if (!mounted) return;

    if (res['success'] != true) {
      setState(() => _finishWrite(orderId));
      _showSnackBar(
        res['message'] as String? ?? 'Could not complete the order.',
        isError: true,
      );
      return;
    }

    final ticket = await ReceiptService.printKitchenTicket(order: order);
    if (!mounted) return;

    await ReceiptService.printOrderReceipt(context: context, order: order);
    if (!mounted) return;

    setState(() {
      _orders.removeWhere(
        (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
      );
      _finishWrite(orderId);
      _expandedOrderIds.remove(orderId);
    });
    _showSnackBar(ticket == null
        ? 'Order completed and receipt printed.'
        : 'Order completed. Kitchen ticket and receipt printed.');
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.inter(color: Colors.white)),
        backgroundColor: isError ? AppConstants.posRed : AppConstants.posGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatTime(String? rawTime) {
    if (rawTime == null || rawTime.isEmpty) return '—';
    try {
      final dt = DateTime.parse(rawTime).toLocal();
      final hour = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      final day = dt.day.toString().padLeft(2, '0');
      final month = dt.month.toString().padLeft(2, '0');
      return '$day/$month  $hour:$min';
    } catch (_) {
      return rawTime.substring(0, rawTime.length > 16 ? 16 : rawTime.length);
    }
  }

  // ══════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTopBar(),
        Expanded(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppConstants.posGreen),
                )
              : _orders.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  onRefresh: _fetchOrders,
                  color: AppConstants.posGreen,
                  child: _buildOrderList(),
                ),
        ),
      ],
    );
  }

  Widget _buildTopBar() {
    final newCount = _orders
        .where((o) => _isPending(o as Map<String, dynamic>))
        .length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : 16,
            vertical: isMobile ? 8 : 12,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0))),
          ),
          child: Row(
            children: [
              if (widget.onMenuToggle != null && !isMobile) ...[
                GestureDetector(
                  onTap: widget.onMenuToggle,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.menu_rounded,
                      size: 20,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _kPendingBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.tablet_mac_rounded,
                  size: 20,
                  color: _kPendingAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Kitchen In (T)',
                        style: GoogleFonts.inter(
                          fontSize: isMobile ? 15 : 18,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!_isLoading)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: newCount > 0 ? _kPendingBg : AppConstants.posGreenLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$newCount new',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: newCount > 0 ? _kPendingAccent : AppConstants.posGreen,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _fetchOrders,
                icon: const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
                tooltip: 'Refresh',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: _kPendingBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.tablet_mac_rounded,
              size: 40,
              color: _kPendingAccent,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No Quick Sale Tickets',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Quick Sales rung on a handheld, and orders\nparked as Pending here, appear on this board.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: AppConstants.posTextLight,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _fetchOrders,
            icon: const Icon(
              Icons.refresh_rounded,
              color: AppConstants.posGreen,
            ),
            label: Text(
              'Refresh',
              style: GoogleFonts.inter(
                color: AppConstants.posGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              side: const BorderSide(color: AppConstants.posGreen),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderList() {
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: _orders.length,
      itemBuilder: (_, i) => _buildOrderCard(_orders[i] as Map<String, dynamic>),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order) {
    final orderId = AppConstants.parseInt(order['id']);
    final orderNum = order['order_number'] as String? ?? 'ORD-0000';
    final customer = order['customer_name'] as String?;
    final terminal = order['terminal_name'] as String?;
    final grandTotal = AppConstants.parseDouble(order['grand_total']);
    final createdAt = order['created_at'] as String?;
    final items = order['items'] as List<dynamic>? ?? [];
    final isBusy       = _busyIds.contains(orderId);
    final isExpanded   = _expandedOrderIds.contains(orderId);

    final pending = _isPending(order);
    final accent = pending ? _kPendingAccent : _kKitchenAccent;
    final bg = pending ? _kPendingBg : _kKitchenBg;
    final border = pending ? _kPendingBorder : _kKitchenBorder;
    final deep = pending ? _kPendingDeep : _kKitchenDeep;

    String elapsed = '';
    if (createdAt != null) {
      try {
        final created = DateTime.parse(createdAt).toLocal();
        final diff = DateTime.now().difference(created);
        if (diff.inMinutes < 60) {
          elapsed = '${diff.inMinutes} min ago';
        } else {
          elapsed = '${diff.inHours}h ${diff.inMinutes % 60}m ago';
        }
      } catch (_) {}
    }

    final card = Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card header — the strip carries the status colour
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(14),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, headerConstraints) {
                final isMobileHeader = headerConstraints.maxWidth < 480;

                if (isMobileHeader) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  pending ? Icons.fiber_new_rounded : Icons.kitchen_rounded,
                                  size: 13,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  pending ? 'New' : 'Kitchen In',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (pending && !isBusy) ...[
                            Icon(Icons.touch_app_rounded, size: 13, color: deep),
                            const SizedBox(width: 3),
                            Text(
                              'Tap to start',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: deep,
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (elapsed.isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: border,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                elapsed,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: deep,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              orderNum,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppConstants.posTextDark,
                              ),
                            ),
                          ),
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  if (_expandedOrderIds.contains(orderId)) {
                                    _expandedOrderIds.remove(orderId);
                                  } else {
                                    _expandedOrderIds.add(orderId);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: border,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: AnimatedRotation(
                                  turns: isExpanded ? 0.5 : 0.0,
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeInOut,
                                  child: Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: deep,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            pending ? Icons.fiber_new_rounded : Icons.kitchen_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            pending ? 'New' : 'Kitchen In',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        orderNum,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (pending && !isBusy) ...[
                      Icon(Icons.touch_app_rounded, size: 14, color: deep),
                      const SizedBox(width: 4),
                      Text(
                        'Tap to start',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: deep,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (elapsed.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: border,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          elapsed,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: deep,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            if (_expandedOrderIds.contains(orderId)) {
                              _expandedOrderIds.remove(orderId);
                            } else {
                              _expandedOrderIds.add(orderId);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: border,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: AnimatedRotation(
                            turns: isExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: deep,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Card body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // No floor or table on a Quick Sale — the useful context is
                // who it is for and which handheld rang it.
                Row(
                  children: [
                    _infoChip(
                      Icons.shopping_bag_rounded,
                      'Quick Sale',
                      AppConstants.posGreenLight,
                      AppConstants.posGreen,
                    ),
                    if (customer != null && customer.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: _infoChip(
                          Icons.person_rounded,
                          customer,
                          const Color(0xFFEEF2FF),
                          const Color(0xFF6366F1),
                        ),
                      ),
                    ],
                    if (terminal != null && terminal.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: _infoChip(
                          Icons.tablet_mac_rounded,
                          terminal,
                          _kPendingBg,
                          _kPendingAccent,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      _formatTime(createdAt),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppConstants.posTextLight,
                      ),
                    ),
                  ],
                ),

                // Expandable items section
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  clipBehavior: Clip.hardEdge,
                  child: isExpanded
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 14),
                            Text(
                              'Items (${items.length})',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posTextDark,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...items.map((item) {
                              final it = item as Map<String, dynamic>;
                              final rawName = it['product_name'] as String? ?? 'Product';
                              final qty = AppConstants.parseInt(it['quantity'], 1);
                              final price = AppConstants.parseDouble(it['price']);
                              final total = price * qty;

                              final nameLines = rawName.split('\n');
                              final mainName = nameLines.first;
                              final subLines = nameLines.skip(1).toList();

                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            mainName,
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: AppConstants.posTextDark,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '× $qty',
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppConstants.posTextMedium,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          formatCurrency(total),
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppConstants.posTextDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (subLines.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 14, top: 2),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: subLines.map((line) {
                                            final isCombo = line.trimLeft().startsWith('>');
                                            final color = isCombo
                                                ? const Color(0xFFD97706)
                                                : const Color(0xFF8B5CF6);
                                            return Text(
                                              line,
                                              style: GoogleFonts.inter(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: color,
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 14),
                            const Divider(height: 1, color: Color(0xFFF3F4F6)),
                          ],
                        )
                      : const SizedBox(width: double.infinity, height: 0),
                ),

                const SizedBox(height: 12),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Total Amount',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.posTextMedium,
                          ),
                        ),
                        Text(
                          formatCurrency(grandTotal),
                          style: GoogleFonts.inter(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.posGreen,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),

                    if (isBusy)
                      const SizedBox(
                        width: 140,
                        height: 44,
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppConstants.posGreen,
                            strokeWidth: 2.5,
                          ),
                        ),
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Only offered while the ticket is still new —
                          // once it is orange there is nothing to move.
                          if (pending) ...[
                            SizedBox(
                              width: 170,
                              child: ElevatedButton.icon(
                                onPressed: () => _moveToKitchen(order),
                                icon: const Icon(
                                  Icons.kitchen_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                label: Text(
                                  'Kitchen In',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _kKitchenAccent,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  elevation: 0,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],

                          SizedBox(
                            width: 170,
                            child: ElevatedButton.icon(
                              onPressed: () => _completeOrder(order),
                              icon: const Icon(
                                Icons.check_circle_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                              label: Text(
                                'Complete Order',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppConstants.posGreen,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                elevation: 0,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // A violet ticket is acknowledged by tapping it anywhere — during service
    // the operator is aiming at a card, not hunting for a button. Once it is
    // orange the card is inert: the only move left is Complete, and that one
    // takes money and paper, so it stays behind a deliberate press.
    if (!pending || isBusy) return card;

    return Semantics(
      button: true,
      label: 'Send $orderNum to the kitchen',
      child: InkWell(
        onTap: () => _moveToKitchen(order),
        borderRadius: BorderRadius.circular(16),
        child: card,
      ),
    );
  }

  Widget _infoChip(IconData icon, String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
