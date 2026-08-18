import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/floor_table_service.dart';
import '../services/order_service.dart';
import '../services/receipt_service.dart';
import '../services/socket_service.dart';
import '../utils/currency.dart';

// ══════════════════════════════════════════════════════
//  KITCHEN MODE (FULL-SCREEN KDS)
//
//  Dedicated full-screen Kitchen Display System view providing
//  three switchable tabs:
//    1. Dine In   — active Dine-In orders (Kitchen In status)
//    2. Quick Sale — active Quick Sale tickets (Pending & Kitchen In)
//    3. Both      — unified queue combining Dine In & Quick Sale
// ══════════════════════════════════════════════════════

enum KitchenModeTab {
  dineIn,
  quickSale,
  both,
}

/// Violet accent for pending quick sale orders
const Color _kPendingAccent = Color(0xFF8B5CF6);
const Color _kPendingBg     = Color(0xFFF3E8FF);
const Color _kPendingBorder = Color(0xFFE9D5FF);
const Color _kPendingDeep   = Color(0xFF5B21B6);

/// Amber accent for kitchen-in orders
const Color _kKitchenAccent = Color(0xFFF59E0B);
const Color _kKitchenBg     = Color(0xFFFFF7ED);
const Color _kKitchenBorder = Color(0xFFFFE0A3);
const Color _kKitchenDeep   = Color(0xFF92400E);

/// Indigo accent for Dine In type badges
const Color _kDineInAccent  = Color(0xFF6366F1);
const Color _kDineInBg      = Color(0xFFEEF2FF);

class KitchenModeScreen extends StatefulWidget {
  final KitchenModeTab initialTab;

  const KitchenModeScreen({
    super.key,
    this.initialTab = KitchenModeTab.both,
  });

  @override
  State<KitchenModeScreen> createState() => _KitchenModeScreenState();
}

class _KitchenModeScreenState extends State<KitchenModeScreen> {
  late KitchenModeTab _activeTab;
  bool _isLoading = true;

  List<dynamic> _dineInOrders    = [];
  List<dynamic> _quickSaleOrders = [];

  /// In-flight writes / busy trackers to prevent double-clicks
  final Set<int> _completingIds = {};
  final Set<int> _busyIds       = {};

  StreamSubscription<OrderEvent>? _orderSub;
  bool _refreshQueued = false;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _fetchAllOrders();

    _orderSub = SocketService.instance.onOrderChanged.listen(_onLiveOrder);
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    super.dispose();
  }

  void _onLiveOrder(OrderEvent event) {
    if (!mounted) return;

    if (_completingIds.isNotEmpty || _busyIds.isNotEmpty) {
      _refreshQueued = true;
      return;
    }

    _fetchAllOrders(showSpinner: false);
  }

  Future<void> _fetchAllOrders({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        OrderService.instance.getKitchenInOrders(),
        OrderService.instance.getQuickSaleOrders(status: OrderService.statusPending),
        OrderService.instance.getQuickSaleOrders(status: OrderService.statusKitchenIn),
      ]);

      if (!mounted) return;

      final dineInRes    = results[0];
      final qsPendingRes = results[1];
      final qsKitchenRes = results[2];

      final dineInList = dineInRes['success'] == true
          ? (dineInRes['orders'] as List<dynamic>? ?? [])
          : <dynamic>[];

      final qsMerged = <dynamic>[
        if (qsPendingRes['success'] == true)
          ...(qsPendingRes['orders'] as List<dynamic>? ?? []),
        if (qsKitchenRes['success'] == true)
          ...(qsKitchenRes['orders'] as List<dynamic>? ?? []),
      ];

      // Sort Quick Sale newest first
      qsMerged.sort((a, b) {
        final aAt = (a as Map<String, dynamic>)['created_at'] as String? ?? '';
        final bAt = (b as Map<String, dynamic>)['created_at'] as String? ?? '';
        return bAt.compareTo(aAt);
      });

      setState(() {
        _dineInOrders    = dineInList;
        _quickSaleOrders = qsMerged;
        _isLoading       = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Combine Dine In and Quick Sale orders without duplicates, newest first
  List<dynamic> get _bothOrders {
    final seenIds = <int>{};
    final combined = <dynamic>[];

    for (final order in [..._dineInOrders, ..._quickSaleOrders]) {
      final id = AppConstants.parseInt((order as Map<String, dynamic>)['id']);
      if (id != 0 && seenIds.add(id)) {
        combined.add(order);
      }
    }

    combined.sort((a, b) {
      final aAt = (a as Map<String, dynamic>)['created_at'] as String? ?? '';
      final bAt = (b as Map<String, dynamic>)['created_at'] as String? ?? '';
      return bAt.compareTo(aAt);
    });

    return combined;
  }

  List<dynamic> get _currentOrders {
    switch (_activeTab) {
      case KitchenModeTab.dineIn:
        return _dineInOrders;
      case KitchenModeTab.quickSale:
        return _quickSaleOrders;
      case KitchenModeTab.both:
        return _bothOrders;
    }
  }

  void _finishBusy(int orderId) {
    _completingIds.remove(orderId);
    _busyIds.remove(orderId);
    if (_completingIds.isEmpty && _busyIds.isEmpty && _refreshQueued) {
      _refreshQueued = false;
      _fetchAllOrders(showSpinner: false);
    }
  }

  // ── ACTIONS: DINE-IN ─────────────────────────────────────────

  Future<void> _completeDineInOrder(Map<String, dynamic> order) async {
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
      if (tableId != null) {
        await FloorTableService.instance.updateTableStatus(tableId, 'Available');
      }

      if (!mounted) return;

      await ReceiptService.printKitchenDelta(order: order);
      if (!mounted) return;

      await ReceiptService.printOrderReceipt(context: context, order: order);
      if (!mounted) return;

      setState(() {
        _dineInOrders.removeWhere(
          (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
        );
        _finishBusy(orderId);
      });

      _showSnackBar('Order completed! Table is now available.');
    } else {
      setState(() => _finishBusy(orderId));
      _showSnackBar(res['message'] as String? ?? 'Failed to complete order', isError: true);
    }
  }

  // ── ACTIONS: QUICK SALE ──────────────────────────────────────

  Future<void> _moveQuickSaleToKitchen(Map<String, dynamic> order) async {
    final orderId = AppConstants.parseInt(order['id']);
    if (_busyIds.contains(orderId)) return;
    setState(() => _busyIds.add(orderId));

    final res = await OrderService.instance.updateOrderStatus(
      orderId,
      OrderService.statusKitchenIn,
    );

    if (!mounted) return;

    if (res['success'] != true) {
      setState(() => _finishBusy(orderId));
      _showSnackBar(
        res['message'] as String? ?? 'Could not update the order.',
        isError: true,
      );
      return;
    }

    setState(() {
      final idx = _quickSaleOrders.indexWhere(
        (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
      );
      if (idx >= 0) {
        (_quickSaleOrders[idx] as Map<String, dynamic>)['order_status'] =
            OrderService.statusKitchenIn;
      }
      _finishBusy(orderId);
    });

    final printed = await ReceiptService.printKitchenTicket(order: order);
    if (!mounted) return;

    _showSnackBar(printed == null
        ? 'Order sent to the kitchen.'
        : printed.success
            ? 'Order sent to the kitchen. Kitchen ticket printed.'
            : 'Order sent to the kitchen, but the ticket did not print.');
  }

  Future<void> _completeQuickSaleOrder(Map<String, dynamic> order) async {
    final orderId = AppConstants.parseInt(order['id']);
    if (_busyIds.contains(orderId)) return;

    setState(() => _busyIds.add(orderId));

    final res = await OrderService.instance.updateOrderStatus(
      orderId,
      OrderService.statusCompleted,
    );

    if (!mounted) return;

    if (res['success'] != true) {
      setState(() => _finishBusy(orderId));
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
      _quickSaleOrders.removeWhere(
        (o) => AppConstants.parseInt((o as Map<String, dynamic>)['id']) == orderId,
      );
      _finishBusy(orderId);
    });

    _showSnackBar(ticket == null
        ? 'Order completed and receipt printed.'
        : 'Order completed. Kitchen ticket and receipt printed.');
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
    final activeOrders = _currentOrders;

    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppConstants.posGreen),
                    )
                  : activeOrders.isEmpty
                      ? _buildEmptyState()
                      : RefreshIndicator(
                          onRefresh: _fetchAllOrders,
                          color: AppConstants.posGreen,
                          child: _buildOrderList(activeOrders),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  // ── TOP BAR ──────────────────────────────────────────────────

  Widget _buildTopBar() {
    final dineInCount   = _dineInOrders.length;
    final quickSaleCount = _quickSaleOrders.length;
    final bothCount     = _bothOrders.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
        boxShadow: [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Exit button
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.fullscreen_exit_rounded, size: 20, color: AppConstants.posTextDark),
            label: Text(
              'Exit Kitchen Mode',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppConstants.posTextDark,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
              backgroundColor: const Color(0xFFF9FAFB),
            ),
          ),
          const SizedBox(width: 14),

          // Brand badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.soup_kitchen_rounded, size: 20, color: Color(0xFFF59E0B)),
                const SizedBox(width: 6),
                Text(
                  'Kitchen Mode',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ],
            ),
          ),

          const Spacer(),

          // Center Tabs: Dine In | Quick Sale | Both
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTabButton(
                  tab: KitchenModeTab.dineIn,
                  label: 'Dine In',
                  count: dineInCount,
                  icon: Icons.table_restaurant_rounded,
                  activeColor: _kDineInAccent,
                ),
                const SizedBox(width: 4),
                _buildTabButton(
                  tab: KitchenModeTab.quickSale,
                  label: 'Quick Sale',
                  count: quickSaleCount,
                  icon: Icons.shopping_bag_rounded,
                  activeColor: _kPendingAccent,
                ),
                const SizedBox(width: 4),
                _buildTabButton(
                  tab: KitchenModeTab.both,
                  label: 'Both',
                  count: bothCount,
                  icon: Icons.auto_awesome_mosaic_rounded,
                  activeColor: AppConstants.posGreen,
                ),
              ],
            ),
          ),

          const Spacer(),

          // Live socket indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppConstants.posGreenLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppConstants.posGreen,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Live KDS',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posGreen,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Refresh button
          IconButton(
            onPressed: () => _fetchAllOrders(),
            tooltip: 'Refresh orders',
            icon: const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFE5E7EB)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabButton({
    required KitchenModeTab tab,
    required String label,
    required int count,
    required IconData icon,
    required Color activeColor,
  }) {
    final isSelected = _activeTab == tab;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _activeTab = tab),
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? activeColor : AppConstants.posTextMedium,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? AppConstants.posTextDark : AppConstants.posTextMedium,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: isSelected
                      ? activeColor.withValues(alpha: 0.14)
                      : const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? activeColor : AppConstants.posTextMedium,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── EMPTY STATE ───────────────────────────────────────────────

  Widget _buildEmptyState() {
    String tabTitle = 'No Kitchen Orders';
    String tabSubtitle = 'All caught up! New orders sent to the kitchen will appear here in real-time.';
    Color badgeColor = const Color(0xFFFFF7ED);
    IconData badgeIcon = Icons.kitchen_rounded;
    Color iconColor = const Color(0xFFF59E0B);

    if (_activeTab == KitchenModeTab.dineIn) {
      tabTitle = 'No Dine-In Orders';
      tabSubtitle = 'No active Dine-In orders in the kitchen.';
      badgeColor = _kDineInBg;
      badgeIcon = Icons.table_restaurant_rounded;
      iconColor = _kDineInAccent;
    } else if (_activeTab == KitchenModeTab.quickSale) {
      tabTitle = 'No Quick Sale Tickets';
      tabSubtitle = 'No pending or active Quick Sale tickets in the kitchen.';
      badgeColor = _kPendingBg;
      badgeIcon = Icons.shopping_bag_rounded;
      iconColor = _kPendingAccent;
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(badgeIcon, size: 42, color: iconColor),
          ),
          const SizedBox(height: 18),
          Text(
            tabTitle,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tabSubtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: AppConstants.posTextLight,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => _fetchAllOrders(),
            icon: const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
            label: Text(
              'Refresh',
              style: GoogleFonts.inter(
                color: AppConstants.posGreen,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              side: const BorderSide(color: AppConstants.posGreen),
            ),
          ),
        ],
      ),
    );
  }

  // ── ORDER LIST ────────────────────────────────────────────────

  Widget _buildOrderList(List<dynamic> orders) {
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: orders.length,
      itemBuilder: (_, i) => _buildUnifiedCard(orders[i] as Map<String, dynamic>),
    );
  }

  // ── UNIFIED ORDER CARD ────────────────────────────────────────

  Widget _buildUnifiedCard(Map<String, dynamic> order) {
    final orderType = order['order_type'] as String? ?? 'DineIn';
    final isDineIn = orderType.toLowerCase() == 'dinein';

    if (isDineIn) {
      return _buildDineInCard(order);
    } else {
      return _buildQuickSaleCard(order);
    }
  }

  // ── DINE IN CARD ──────────────────────────────────────────────

  Widget _buildDineInCard(Map<String, dynamic> order) {
    final orderId    = AppConstants.parseInt(order['id']);
    final orderNum   = order['order_number'] as String? ?? 'ORD-0000';
    final floorName  = order['floor_name']   as String? ?? '—';
    final tableName  = order['table_name']   as String? ?? '—';
    final grandTotal = AppConstants.parseDouble(order['grand_total']);
    final createdAt  = order['created_at']   as String?;
    final items      = order['items']        as List<dynamic>? ?? [];
    final isCompleting = _completingIds.contains(orderId);

    // Elapsed time calculation
    String elapsed = '';
    int elapsedMinutes = 0;
    if (createdAt != null) {
      try {
        final created = DateTime.parse(createdAt).toLocal();
        final diff    = DateTime.now().difference(created);
        elapsedMinutes = diff.inMinutes;
        if (diff.inMinutes < 60) {
          elapsed = '${diff.inMinutes} min ago';
        } else {
          elapsed = '${diff.inHours}h ${diff.inMinutes % 60}m ago';
        }
      } catch (_) {}
    }

    final isOverdue = elapsedMinutes >= 15;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isOverdue ? const Color(0xFFFCA5A5) : _kKitchenBorder,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: (isOverdue ? AppConstants.posRed : _kKitchenAccent).withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isOverdue ? const Color(0xFFFFF1F2) : _kKitchenBg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              children: [
                // Dine In Channel & Status Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isOverdue ? AppConstants.posRed : _kKitchenAccent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.kitchen_rounded, size: 14, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        'Kitchen In',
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

                // Order Number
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

                // Elapsed time badge
                if (elapsed.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isOverdue ? const Color(0xFFFFE4E6) : const Color(0xFFFFE0A3),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      elapsed,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isOverdue ? const Color(0xFFBE123C) : _kKitchenDeep,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Card Body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Channel + Floor & Table row
                Row(
                  children: [
                    _infoChip(Icons.table_restaurant_rounded, 'Dine In', _kDineInBg, _kDineInAccent),
                    const SizedBox(width: 6),
                    Flexible(
                      child: _infoChip(Icons.domain_rounded, floorName, const Color(0xFFF3F4F6), AppConstants.posTextDark),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: _infoChip(Icons.table_bar_rounded, tableName, AppConstants.posGreenLight, AppConstants.posGreen),
                    ),
                    const Spacer(),
                    Text(
                      _formatTime(createdAt),
                      style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextLight),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Items List Header
                Text(
                  'Items (${items.length})',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 8),

                // Items list
                ...items.map((item) => _buildItemRow(item as Map<String, dynamic>, _kKitchenAccent)),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 12),

                // Total row + Complete button
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total Amount', style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium)),
                        Text(
                          formatCurrency(grandTotal),
                          style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, color: AppConstants.posGreen),
                        ),
                      ],
                    ),
                    const Spacer(),
                    isCompleting
                        ? const SizedBox(
                            width: 140,
                            height: 44,
                            child: Center(
                              child: CircularProgressIndicator(color: AppConstants.posGreen, strokeWidth: 2.5),
                            ),
                          )
                        : ElevatedButton.icon(
                            onPressed: () => _completeDineInOrder(order),
                            icon: const Icon(Icons.check_circle_rounded, size: 18, color: Colors.white),
                            label: Text(
                              'Complete Order',
                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.posGreen,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              elevation: 0,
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

  // ── QUICK SALE CARD ───────────────────────────────────────────

  Widget _buildQuickSaleCard(Map<String, dynamic> order) {
    final orderId    = AppConstants.parseInt(order['id']);
    final orderNum   = order['order_number'] as String? ?? 'ORD-0000';
    final customer   = order['customer_name'] as String?;
    final terminal   = order['terminal_name'] as String?;
    final grandTotal = AppConstants.parseDouble(order['grand_total']);
    final createdAt  = order['created_at']   as String?;
    final items      = order['items']        as List<dynamic>? ?? [];
    final isBusy     = _busyIds.contains(orderId);

    final status     = order['order_status'] as String? ?? OrderService.statusPending;
    final isPending  = status == OrderService.statusPending;

    final accent     = isPending ? _kPendingAccent : _kKitchenAccent;
    final bg         = isPending ? _kPendingBg     : _kKitchenBg;
    final border     = isPending ? _kPendingBorder : _kKitchenBorder;
    final deep       = isPending ? _kPendingDeep   : _kKitchenDeep;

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
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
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
                        isPending ? Icons.fiber_new_rounded : Icons.kitchen_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isPending ? 'New' : 'Kitchen In',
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

                if (isPending && !isBusy) ...[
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
                  const SizedBox(width: 8),
                ],

                if (elapsed.isNotEmpty)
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
              ],
            ),
          ),

          // Body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _infoChip(
                      Icons.shopping_bag_rounded,
                      'Quick Sale',
                      AppConstants.posGreenLight,
                      AppConstants.posGreen,
                    ),
                    if (customer != null && customer.isNotEmpty) ...[
                      const SizedBox(width: 6),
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
                      const SizedBox(width: 6),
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

                ...items.map((item) => _buildItemRow(item as Map<String, dynamic>, accent)),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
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
                        width: 170,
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
                          if (isPending) ...[
                            SizedBox(
                              width: 170,
                              child: ElevatedButton.icon(
                                onPressed: () => _moveQuickSaleToKitchen(order),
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
                              onPressed: () => _completeQuickSaleOrder(order),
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

    if (!isPending || isBusy) return card;

    return Semantics(
      button: true,
      label: 'Send $orderNum to the kitchen',
      child: InkWell(
        onTap: () => _moveQuickSaleToKitchen(order),
        borderRadius: BorderRadius.circular(16),
        child: card,
      ),
    );
  }

  // ── ITEM ROW ──────────────────────────────────────────────────

  Widget _buildItemRow(Map<String, dynamic> item, Color accent) {
    final rawName = item['product_name'] as String? ?? 'Product';
    final qty     = AppConstants.parseInt(item['quantity'], 1);
    final price   = AppConstants.parseDouble(item['price']);
    final total   = price * qty;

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
                width: 6,
                height: 6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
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
