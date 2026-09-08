import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/floor_table_service.dart';
import '../services/order_service.dart';
import '../services/receipt_service.dart';
import '../services/socket_service.dart';

// ══════════════════════════════════════════════════════
//  KITCHEN IN ORDERS SCREEN
//
//  Shows all Dine-In orders with status = 'KitchenIn'.
//  Staff can mark each order as Completed, which:
//    1. Updates order_status → Completed
//    2. Frees the table (status → Available)
//    3. Removes the card from this page automatically
// ══════════════════════════════════════════════════════

class KitchenInScreen extends StatefulWidget {
  final VoidCallback? onMenuToggle;

  const KitchenInScreen({super.key, this.onMenuToggle});

  @override
  State<KitchenInScreen> createState() => _KitchenInScreenState();
}

class _KitchenInScreenState extends State<KitchenInScreen> {
  bool _isLoading          = true;
  List<dynamic> _orders    = [];

  /// Tracks order IDs that have their item details expanded.
  final Set<int> _expandedOrderIds = {};

  /// Orders with a completion in flight. Prevents double-tap and defers
  /// any live-order refresh until the write commits.
  final Set<int> _completingIds = {};

  StreamSubscription<OrderEvent>? _orderSub;

  /// Live order arrived while a completion was in flight — flush after.
  bool _refreshQueued = false;

  @override
  void initState() {
    super.initState();
    _fetchKitchenOrders();

    // This board used to fetch once and never again, so a Dine-In order sent
    // from a handheld sat on the server until someone reopened the screen —
    // the kitchen was the last part of the restaurant to learn about the food
    // it was supposed to be cooking. The Quick Sale board next door has watched
    // the live feed all along; this is the same treatment.
    _orderSub = SocketService.instance.onOrderChanged.listen(_onLiveOrder);
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    super.dispose();
  }

  void _onLiveOrder(OrderEvent event) {
    if (!mounted) return;
    // Quick Sales belong to the Kitchen In (T) board, not this one.
    if (!event.isDineIn) return;

    // A refetch mid-completion would resurrect the card the optimistic removal
    // has just taken off the board, before the server has committed the status.
    if (_completingIds.isNotEmpty) {
      _refreshQueued = true;
      return;
    }

    _fetchKitchenOrders(showSpinner: false);
  }

  /// [showSpinner] is false for a socket-driven refresh: blanking the board to
  /// a spinner every time another terminal rings an order would make it
  /// unreadable during a rush.
  Future<void> _fetchKitchenOrders({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);
    final res = await OrderService.instance.getKitchenInOrders();
    if (!mounted) return;
    setState(() {
      _orders    = res['success'] == true ? (res['orders'] as List<dynamic>? ?? []) : <dynamic>[];
      _isLoading = false;
    });
  }

  /// Runs a refresh that arrived while a completion held the board.
  void _flushQueuedRefresh() {
    if (_completingIds.isNotEmpty || !_refreshQueued) return;
    _refreshQueued = false;
    _fetchKitchenOrders(showSpinner: false);
  }

  /// Completes the POS order — the ONLY action on this (POS-facing) sidebar.
  ///
  /// 1. Sets order_status → Completed  (POS side only)
  /// 2. Frees the table → Available
  /// 3. Prints kitchen delta + customer receipt
  /// 4. Removes the card from the sidebar
  ///
  /// Does NOT touch kitchen_ticket_status. The kitchen ticket continues to
  /// show in Kitchen Mode as Preparing until kitchen staff close it.
  Future<void> _completeOrder(Map<String, dynamic> order) async {
    final orderId = AppConstants.parseInt(order['id']);
    final tableId = order['table_id'] != null
        ? AppConstants.parseInt(order['table_id'])
        : null;

    if (_completingIds.contains(orderId)) return;
    setState(() => _completingIds.add(orderId));

    final res = await OrderService.instance.updateOrderStatus(
      orderId,
      OrderService.statusCompleted,
    );
    if (!mounted) return;

    if (res['success'] == true) {
      // Free the table so it appears green immediately.
      if (tableId != null) {
        await FloorTableService.instance.updateTableStatus(tableId, 'Available');
      }
      if (!mounted) return;

      // Print kitchen delta first (whatever the kitchen hasn't seen yet),
      // then the customer receipt.
      await ReceiptService.printKitchenDelta(order: order);
      if (!mounted) return;

      await ReceiptService.printOrderReceipt(context: context, order: order);
      if (!mounted) return;

      setState(() {
        _orders.removeWhere(
          (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
        );
        _completingIds.remove(orderId);
        _expandedOrderIds.remove(orderId);
      });

      _showSnackBar('Order completed! Table is now available.');
      _flushQueuedRefresh();
    } else {
      setState(() => _completingIds.remove(orderId));
      _showSnackBar(
        res['message'] as String? ?? 'Failed to complete order',
        isError: true,
      );
      _flushQueuedRefresh();
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content:         Text(message, style: GoogleFonts.inter(color: Colors.white)),
        backgroundColor: isError ? AppConstants.posRed : AppConstants.posGreen,
        behavior:        SnackBarBehavior.floating,
        shape:           RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin:          const EdgeInsets.all(16),
        duration:        const Duration(seconds: 2),
      ),
    );
  }

  String _formatTime(String? rawTime) {
    if (rawTime == null || rawTime.isEmpty) return '—';
    try {
      final dt    = DateTime.parse(rawTime).toLocal();
      final hour  = dt.hour.toString().padLeft(2, '0');
      final min   = dt.minute.toString().padLeft(2, '0');
      final day   = dt.day.toString().padLeft(2, '0');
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
              ? const Center(child: CircularProgressIndicator(color: AppConstants.posGreen))
              : _orders.isEmpty
                  ? _buildEmptyState()
                  : RefreshIndicator(
                      onRefresh:    _fetchKitchenOrders,
                      color:        AppConstants.posGreen,
                      child: _buildOrderList(),
                    ),
        ),
      ],
    );
  }

  // ── TOP BAR ──────────────────────────────────────────────────

  Widget _buildTopBar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final count = _orders.length;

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
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.kitchen_rounded,
                  size: 20,
                  color: Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Kitchen In Orders',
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
                          color: _orders.isEmpty ? AppConstants.posGreenLight : const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$count active',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _orders.isEmpty ? AppConstants.posGreen : const Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _fetchKitchenOrders,
                icon: const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
                tooltip: 'Refresh',
              ),
            ],
          ),
        );
      },
    );
  }

  // ── EMPTY STATE ───────────────────────────────────────────────

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              color:        const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(Icons.kitchen_rounded, size: 40, color: Color(0xFFF59E0B)),
          ),
          const SizedBox(height: 16),
          Text(
            'No Kitchen In Orders',
            style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
          ),
          const SizedBox(height: 8),
          Text(
            'All caught up! Orders sent to kitchen\nwill appear here.',
            textAlign: TextAlign.center,
            style:     GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight, height: 1.5),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _fetchKitchenOrders,
            icon:  const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
            label: Text('Refresh', style: GoogleFonts.inter(color: AppConstants.posGreen, fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape:   RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              side:    const BorderSide(color: AppConstants.posGreen),
            ),
          ),
        ],
      ),
    );
  }

  // ── ORDER LIST ────────────────────────────────────────────────

  Widget _buildOrderList() {
    return ListView.builder(
      padding:     const EdgeInsets.all(20),
      itemCount:   _orders.length,
      itemBuilder: (_, i) => _buildOrderCard(_orders[i] as Map<String, dynamic>),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order) {
    final orderId    = AppConstants.parseInt(order['id']);
    final orderNum   = order['order_number'] as String? ?? 'ORD-0000';
    final floorName  = order['floor_name']   as String? ?? '—';
    final tableName  = order['table_name']   as String? ?? '—';
    final grandTotal = AppConstants.parseDouble(order['grand_total']);
    final createdAt  = order['created_at']   as String?;
    final items      = order['items']        as List<dynamic>? ?? [];
    final isCompleting = _completingIds.contains(orderId);
    final isExpanded   = _expandedOrderIds.contains(orderId);

    // Elapsed time badge
    String elapsed = '';
    if (createdAt != null) {
      try {
        final created = DateTime.parse(createdAt).toLocal();
        final diff    = DateTime.now().difference(created);
        if (diff.inMinutes < 60) {
          elapsed = '${diff.inMinutes} min ago';
        } else {
          elapsed = '${diff.inHours}h ${diff.inMinutes % 60}m ago';
        }
      } catch (_) {}
    }

    return Container(
      margin:     const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color:        Colors.white,
        borderRadius: BorderRadius.circular(16),
        border:       Border.all(color: const Color(0xFFFFE0A3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color:      const Color(0xFFF59E0B).withValues(alpha: 0.08),
            blurRadius: 12,
            offset:     const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card header — amber strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFFFFF7ED),
              borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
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
                              color: const Color(0xFFF59E0B),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.kitchen_rounded, size: 13, color: Colors.white),
                                const SizedBox(width: 4),
                                Text('Kitchen In', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (tableName != '—') ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppConstants.posGreenLight,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                tableName,
                                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppConstants.posGreen),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          const Spacer(),
                          if (elapsed.isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFE0A3),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(elapsed, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF92400E))),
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
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                              overflow: TextOverflow.ellipsis,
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
                                  color: const Color(0xFFFFE0A3),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: AnimatedRotation(
                                  turns: isExpanded ? 0.5 : 0.0,
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeInOut,
                                  child: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: Color(0xFF92400E),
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
                        color: const Color(0xFFF59E0B),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.kitchen_rounded, size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text('Kitchen In', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (tableName != '—') ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppConstants.posGreenLight,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          tableName,
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: AppConstants.posGreen),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        orderNum,
                        style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (elapsed.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFE0A3),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(elapsed, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF92400E))),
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
                            color: const Color(0xFFFFE0A3),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: AnimatedRotation(
                            turns: isExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                            child: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: Color(0xFF92400E),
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
                // Floor & Table row
                Row(
                  children: [
                    _infoChip(Icons.domain_rounded, floorName, const Color(0xFFEEF2FF), const Color(0xFF6366F1)),
                    const SizedBox(width: 8),
                    _infoChip(Icons.table_bar_rounded, tableName, AppConstants.posGreenLight, AppConstants.posGreen),
                    const Spacer(),
                    // Order time
                    Text(
                      _formatTime(createdAt),
                      style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextLight),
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
                            // Items list
                            Text('Items (${items.length})', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppConstants.posTextDark)),
                            const SizedBox(height: 8),
                            ...items.map((item) {
                              final it = item as Map<String, dynamic>;
                              final rawName = it['product_name'] as String? ?? 'Product';
                              final qty   = AppConstants.parseInt(it['quantity'], 1);
                              final price = AppConstants.parseDouble(it['price']);
                              final total = price * qty;

                              final nameLines = rawName.split('\n');
                              final mainName  = nameLines.first;
                              final subLines  = nameLines.skip(1).toList();

                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 6, height: 6,
                                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFF59E0B)),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            mainName,
                                            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                                          ),
                                        ),
                                        Text(
                                          '× $qty',
                                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextMedium),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          '₹${total.toStringAsFixed(2)}',
                                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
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
                                            final color = isCombo ? const Color(0xFFD97706) : const Color(0xFF8B5CF6);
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

                // Total row + Complete button
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total Amount', style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium)),
                        Text(
                          '₹${grandTotal.toStringAsFixed(2)}',
                          style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, color: AppConstants.posGreen),
                        ),
                      ],
                    ),
                    const Spacer(),
                    // Complete Order — the sole POS action on this sidebar.
                    // Only changes order_status + frees table. Kitchen ticket
                    // remains until kitchen staff close it in Kitchen Mode.
                    isCompleting
                        ? const SizedBox(
                            width: 160, height: 44,
                            child: Center(child: CircularProgressIndicator(color: AppConstants.posGreen, strokeWidth: 2.5)),
                          )
                        : ElevatedButton.icon(
                            onPressed: () => _completeOrder(order),
                            icon:  const Icon(Icons.check_circle_rounded, size: 18, color: Colors.white),
                            label: Text('Complete Order', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.posGreen,
                              padding:         const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              shape:           RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              elevation:       0,
                            ),
                          ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
          Text(label, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
        ],
      ),
    );
  }
}
