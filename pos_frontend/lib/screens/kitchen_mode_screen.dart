import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/receipt_model.dart';
import '../services/order_service.dart';
import '../services/settings_service.dart';
import '../services/socket_service.dart';
import '../utils/currency.dart';

// â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
//  KITCHEN MODE (FULL-SCREEN KDS)
//
//  Dedicated full-screen Kitchen Display System view providing
//  three switchable tabs:
//    1. Dine In   â€” active Dine-In orders (Kitchen In status)
//    2. Quick Sale â€” active Quick Sale tickets (Pending & Kitchen In)
//    3. Both      â€” unified queue combining Dine In & Quick Sale
// â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

enum KitchenModeTab {
  dineIn,
  quickSale,
  both,
}

/// Violet accent for pending quick sale orders
const Color _kPendingAccent = Color(0xFF8B5CF6);
const Color _kPendingBg     = Color(0xFFF3E8FF);

/// Amber accent for kitchen-in orders
const Color _kKitchenAccent = Color(0xFFF59E0B);
const Color _kKitchenBg     = Color(0xFFFFF7ED);
const Color _kKitchenBorder = Color(0xFFFFE0A3);
const Color _kKitchenDeep   = Color(0xFF92400E);

/// Green accent for ready tickets
const Color _kReadyAccent   = Color(0xFF10B981);
const Color _kReadyBg       = Color(0xFFECFDF5);
const Color _kReadyBorder   = Color(0xFFA7F3D0);
const Color _kReadyDeep     = Color(0xFF065F46);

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
  int _gridColumns = 1;
  String _orientation = 'Vertical';

  List<dynamic> _dineInOrders    = [];
  List<dynamic> _quickSaleOrders = [];

  /// In-flight writes — prevents double-tap on action buttons.
  /// Keyed by ticket_id (not order_id) because tickets are the unit of work.
  final Set<int> _busyIds = {};

  StreamSubscription<OrderEvent>? _orderSub;
  StreamSubscription<KitchenTicketEvent>? _createdSub;
  StreamSubscription<KitchenTicketEvent>? _readySub;
  StreamSubscription<KitchenTicketEvent>? _closedSub;
  bool _refreshQueued = false;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _loadKdsSettings();
    _fetchAllOrders();

    _orderSub   = SocketService.instance.onOrderChanged.listen((_) => _onLiveEvent());
    _createdSub = SocketService.instance.onTicketCreated.listen((_) => _onLiveEvent());
    _readySub   = SocketService.instance.onTicketReady.listen((_) => _onLiveEvent());
    _closedSub  = SocketService.instance.onTicketClosed.listen((_) => _onLiveEvent());
  }

  Future<void> _loadKdsSettings() async {
    final cols = await SettingsService.instance.getKdsCardGridColumns();
    final ori = await SettingsService.instance.getKdsOrientation();
    if (mounted) {
      setState(() {
        _gridColumns = cols;
        _orientation = ori;
      });
    }
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _createdSub?.cancel();
    _readySub?.cancel();
    _closedSub?.cancel();
    super.dispose();
  }

  void _onLiveEvent() {
    if (!mounted) return;

    if (_busyIds.isNotEmpty) {
      _refreshQueued = true;
      return;
    }

    _fetchAllOrders(showSpinner: false);
  }

  Future<void> _fetchAllOrders({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);

    try {
      final currentBiz = await SettingsService.resolveCurrentBusinessId();

      // Kitchen Mode fetches all non-closed tickets (KitchenIn + Ready)
      final results = await Future.wait([
        OrderService.instance.getKitchenTickets(orderType: 'DineIn', businessId: currentBiz),
        OrderService.instance.getKitchenTickets(orderType: 'QuickSale', businessId: currentBiz),
      ]);

      if (!mounted) return;

      final dineInRes = results[0];
      final qsRes     = results[1];

      final dineInList = dineInRes['success'] == true
          ? (dineInRes['tickets'] as List<dynamic>? ?? [])
          : <dynamic>[];

      final qsList = qsRes['success'] == true
          ? (qsRes['tickets'] as List<dynamic>? ?? [])
          : <dynamic>[];

      // Sort newest first
      for (final list in [dineInList, qsList]) {
        list.sort((a, b) {
          final aAt = (a as Map<String, dynamic>)['created_at'] as String? ?? '';
          final bAt = (b as Map<String, dynamic>)['created_at'] as String? ?? '';
          return bAt.compareTo(aAt);
        });
      }

      setState(() {
        _dineInOrders    = dineInList;
        _quickSaleOrders = qsList;
        _isLoading       = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Combine Dine In and Quick Sale orders without duplicates, newest first
  List<dynamic> get _bothOrders {
    final seenIds = <int>{};
    final seenOrderIds = <int>{};
    final combined = <dynamic>[];

    for (final order in [..._dineInOrders, ..._quickSaleOrders]) {
      final tMap = order as Map<String, dynamic>;
      final tId = AppConstants.parseInt(tMap['ticket_id']);
      final oId = AppConstants.parseInt(tMap['order_id']);
      if (tId != 0 && seenIds.add(tId)) {
        if (oId > 0 && !seenOrderIds.add(oId)) continue;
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

  void _finishBusy(int ticketId) {
    _busyIds.remove(ticketId);
    if (_busyIds.isEmpty && _refreshQueued) {
      _refreshQueued = false;
      _fetchAllOrders(showSpinner: false);
    }
  }

  // ── ACTIONS ──────────────────────────────────────────────────

  /// Marks a kitchen ticket as Ready.
  /// Transitions ticket: KitchenIn → Ready.
  Future<void> _markTicketReady(Map<String, dynamic> ticket) async {
    final ticketId = AppConstants.parseInt(ticket['ticket_id']);
    if (ticketId == 0) {
      _showSnackBar('Ticket ID missing. Try refreshing.', isError: true);
      return;
    }
    if (_busyIds.contains(ticketId)) return;
    setState(() => _busyIds.add(ticketId));

    // Optimistic status update in place
    setState(() {
      final dIdx = _dineInOrders.indexWhere(
        (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
      );
      if (dIdx >= 0) {
        (_dineInOrders[dIdx] as Map<String, dynamic>)['kitchen_ticket_status'] = 'Ready';
      }
      final qIdx = _quickSaleOrders.indexWhere(
        (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
      );
      if (qIdx >= 0) {
        (_quickSaleOrders[qIdx] as Map<String, dynamic>)['kitchen_ticket_status'] = 'Ready';
      }
    });

    final bizId = ticket['business_id']?.toString();
    final res = await OrderService.instance.markTicketReady(ticketId, businessId: bizId);
    if (!mounted) return;

    if (res['success'] != true) {
      // Roll back
      setState(() {
        final dIdx = _dineInOrders.indexWhere(
          (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
        );
        if (dIdx >= 0) {
          (_dineInOrders[dIdx] as Map<String, dynamic>)['kitchen_ticket_status'] = 'KitchenIn';
        }
        final qIdx = _quickSaleOrders.indexWhere(
          (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
        );
        if (qIdx >= 0) {
          (_quickSaleOrders[qIdx] as Map<String, dynamic>)['kitchen_ticket_status'] = 'KitchenIn';
        }
        _busyIds.remove(ticketId);
      });
      _showSnackBar(res['message'] as String? ?? 'Failed to mark as ready.', isError: true);
    } else {
      setState(() => _busyIds.remove(ticketId));
      _showSnackBar('Ticket marked as ready — now visible in ODS.');
      _finishBusy(ticketId);
    }
  }

  /// Closes a kitchen ticket (Ready → Closed).
  /// Removes the ticket from Kitchen Mode & ODS without modifying POS order status.
  Future<void> _closeTicket(Map<String, dynamic> ticket) async {
    final ticketId = AppConstants.parseInt(ticket['ticket_id']);
    if (ticketId == 0) return;
    if (_busyIds.contains(ticketId)) return;
    setState(() => _busyIds.add(ticketId));

    // Optimistic removal from the board.
    setState(() {
      _dineInOrders.removeWhere(
        (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
      );
      _quickSaleOrders.removeWhere(
        (t) => AppConstants.parseInt((t as Map<String, dynamic>)['ticket_id']) == ticketId,
      );
    });

    final bizId = ticket['business_id']?.toString();
    final res = await OrderService.instance.closeTicket(ticketId, businessId: bizId);
    if (!mounted) return;

    if (res['success'] != true) {
      // Roll back
      final orderType = ticket['order_type'] as String? ?? '';
      setState(() {
        if (orderType == 'DineIn') {
          _dineInOrders.insert(0, ticket);
        } else {
          _quickSaleOrders.insert(0, ticket);
        }
        _busyIds.remove(ticketId);
      });
      _showSnackBar(res['message'] as String? ?? 'Failed to close ticket.', isError: true);
    } else {
      setState(() => _busyIds.remove(ticketId));
      _showSnackBar('Kitchen ticket closed.');
      _finishBusy(ticketId);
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
    if (rawTime == null || rawTime.isEmpty) return 'â€”';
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

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  //  BUILD
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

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

  // â”€â”€ TOP BAR â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Widget _buildTopBar() {
    final dineInCount   = _dineInOrders.length;
    final quickSaleCount = _quickSaleOrders.length;
    final bothCount     = _bothOrders.length;

    return Container(
      width: double.infinity,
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final exitBtn = OutlinedButton.icon(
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
          );

          final brandBadge = Container(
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
          );

          final centerTabs = Container(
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
          );

          final liveIndicator = Container(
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
          );

          final refreshBtn = IconButton(
            onPressed: () => _fetchAllOrders(),
            tooltip: 'Refresh orders',
            icon: const Icon(Icons.refresh_rounded, color: AppConstants.posGreen),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFE5E7EB)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          );

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      exitBtn,
                      const SizedBox(width: 14),
                      brandBadge,
                    ],
                  ),
                  const SizedBox(width: 16),
                  centerTabs,
                  const SizedBox(width: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      liveIndicator,
                      const SizedBox(width: 10),
                      refreshBtn,
                    ],
                  ),
                ],
              ),
            ),
          );
        },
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

  // â”€â”€ EMPTY STATE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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

  // ── ORDER LIST ────────────────────────────────────────────────────────────

  Widget _buildOrderList(List<dynamic> orders) {
    if (_orientation == 'Horizontal') {
      return _buildHorizontalOrderList(orders);
    }
    return _buildVerticalOrderList(orders);
  }

  Widget _buildVerticalOrderList(List<dynamic> orders) {
    if (_gridColumns <= 1) {
      return ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: orders.length,
        itemBuilder: (_, i) => _buildUnifiedCard(orders[i] as Map<String, dynamic>),
      );
    }

    final rowCount = (orders.length / _gridColumns).ceil();
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: rowCount,
      itemBuilder: (context, rowIndex) {
        final startIndex = rowIndex * _gridColumns;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(_gridColumns, (colIndex) {
              final itemIndex = startIndex + colIndex;
              if (itemIndex < orders.length) {
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: colIndex == 0 ? 0 : 8,
                      right: colIndex == _gridColumns - 1 ? 0 : 8,
                    ),
                    child: _buildUnifiedCard(
                      orders[itemIndex] as Map<String, dynamic>,
                      isGridCard: true,
                    ),
                  ),
                );
              } else {
                return const Expanded(child: SizedBox());
              }
            }),
          ),
        );
      },
    );
  }

  Widget _buildHorizontalOrderList(List<dynamic> orders) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final colCount = _gridColumns.clamp(1, 3);
        const spacing = 16.0;
        const totalHorizontalPadding = 40.0;
        final availableWidth = totalWidth - totalHorizontalPadding - ((colCount - 1) * spacing);
        final dynamicWidth = (availableWidth / colCount).clamp(320.0, 800.0);

        return ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(20),
          itemCount: orders.length,
          itemBuilder: (context, index) {
            return Container(
              width: dynamicWidth,
              margin: EdgeInsets.only(
                right: index == orders.length - 1 ? 0 : spacing,
              ),
              child: SingleChildScrollView(
                child: _buildUnifiedCard(
                  orders[index] as Map<String, dynamic>,
                  isGridCard: true,
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ── UNIFIED ORDER CARD ────────────────────────────────────────────────────

  Widget _buildUnifiedCard(Map<String, dynamic> ticket, {bool isGridCard = false}) {
    // Both Dine-In and Quick Sale data comes from kitchen_tickets.
    // order_type field identifies which card style to use.
    final orderType = ticket['order_type'] as String? ?? 'DineIn';
    final isDineIn = orderType.toLowerCase() == 'dinein';

    if (isDineIn) {
      return _buildDineInCard(ticket, isGridCard: isGridCard);
    } else {
      return _buildQuickSaleCard(ticket, isGridCard: isGridCard);
    }
  }

  // ── DINE IN CARD ──────────────────────────────────────────────

  Widget _buildDineInCard(Map<String, dynamic> ticket, {bool isGridCard = false}) {
    final items      = ticket['items']        as List<dynamic>? ?? [];
    if (items.isEmpty) return const SizedBox.shrink();

    final ticketId   = AppConstants.parseInt(ticket['ticket_id']);
    final orderNum   = ticket['order_number'] as String? ?? 'ORD-0000';
    final tableName  = ticket['table_name']   as String? ?? '—';
    final grandTotal = AppConstants.parseDouble(ticket['grand_total']);
    final createdAt  = ticket['created_at']   as String?;
    final isCompleting = _busyIds.contains(ticketId);

    final ticketStatus = ticket['kitchen_ticket_status'] as String? ?? 'KitchenIn';
    final isReady      = ticketStatus == 'Ready';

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

    final isOverdue = !isReady && elapsedMinutes >= 15;
    final accent    = isReady ? _kReadyAccent : (isOverdue ? AppConstants.posRed : _kKitchenAccent);
    final bg        = isReady ? _kReadyBg     : (isOverdue ? const Color(0xFFFFF1F2) : _kKitchenBg);
    final border    = isReady ? _kReadyBorder : (isOverdue ? const Color(0xFFFCA5A5) : _kKitchenBorder);
    final deep      = isReady ? _kReadyDeep   : (isOverdue ? const Color(0xFFBE123C) : _kKitchenDeep);

    return Container(
      margin: EdgeInsets.only(bottom: isGridCard ? 0 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: border,
          width: 1.5,
        ),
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
          // Card Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              children: [
                // Status Badge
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
                        isReady ? Icons.check_circle_rounded : Icons.kitchen_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isReady ? 'Ready' : 'Kitchen In',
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
                      color: isReady ? _kReadyBorder : (isOverdue ? const Color(0xFFFFE4E6) : const Color(0xFFFFE0A3)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      elapsed,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: deep,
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
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _infoChip(Icons.table_restaurant_rounded, 'Dine In', _kDineInBg, _kDineInAccent),
                    _infoChip(Icons.table_bar_rounded, tableName, AppConstants.posGreenLight, AppConstants.posGreen),
                    Text(
                      _formatTime(createdAt),
                      style: GoogleFonts.inter(fontSize: 11.5, color: AppConstants.posTextLight),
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
                ...items.map((item) => _buildItemRow(item as Map<String, dynamic>, accent)),

                // Voided items (strikethrough + "Voided" label)
                ..._buildVoidedItemRows(ticket),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 12),

                // Total row + Action button (Ready / Close Ticket)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Total Amount', style: GoogleFonts.inter(fontSize: 11.5, color: AppConstants.posTextMedium)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatCurrency(grandTotal),
                              style: GoogleFonts.inter(fontSize: 19, fontWeight: FontWeight.w800, color: AppConstants.posGreen),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    isCompleting
                        ? SizedBox(
                            width: 120,
                            height: 42,
                            child: Center(
                              child: CircularProgressIndicator(color: accent, strokeWidth: 2.5),
                            ),
                          )
                        : (isReady
                            ? ElevatedButton.icon(
                                onPressed: () => _closeTicket(ticket),
                                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                                label: Text(
                                  'Close Ticket',
                                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFEF4444),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 0,
                                ),
                              )
                            : ElevatedButton.icon(
                                onPressed: () => _markTicketReady(ticket),
                                icon: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                                label: Text(
                                  'Ready',
                                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _kKitchenAccent,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 0,
                                ),
                              )),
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

  Widget _buildQuickSaleCard(Map<String, dynamic> ticket, {bool isGridCard = false}) {
    final items      = ticket['items']        as List<dynamic>? ?? [];
    if (items.isEmpty) return const SizedBox.shrink();

    final ticketId   = AppConstants.parseInt(ticket['ticket_id']);
    final orderNum   = ticket['order_number'] as String? ?? 'ORD-0000';
    final customer   = ticket['customer_name'] as String?;
    final terminal   = ticket['terminal_name'] as String?;
    final grandTotal = AppConstants.parseDouble(ticket['grand_total']);
    final createdAt  = ticket['created_at']   as String?;
    final isBusy     = _busyIds.contains(ticketId);

    final ticketStatus = ticket['kitchen_ticket_status'] as String? ?? 'KitchenIn';
    final isReady      = ticketStatus == 'Ready';
    final accent       = isReady ? _kReadyAccent : _kKitchenAccent;
    final bg           = isReady ? _kReadyBg     : _kKitchenBg;
    final border       = isReady ? _kReadyBorder : _kKitchenBorder;
    final deep         = isReady ? _kReadyDeep   : _kKitchenDeep;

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
      margin: EdgeInsets.only(bottom: isGridCard ? 0 : 16),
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
                        isReady ? Icons.check_circle_rounded : Icons.kitchen_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isReady ? 'Ready' : 'Kitchen In',
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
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
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                  ),
                ),
                if (elapsed.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: border, borderRadius: BorderRadius.circular(6)),
                    child: Text(elapsed, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: deep)),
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
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _infoChip(Icons.shopping_bag_rounded, 'Quick Sale', AppConstants.posGreenLight, AppConstants.posGreen),
                    if (customer != null && customer.isNotEmpty)
                      _infoChip(Icons.person_rounded, customer, const Color(0xFFEEF2FF), const Color(0xFF6366F1)),
                    if (terminal != null && terminal.isNotEmpty)
                      _infoChip(Icons.tablet_mac_rounded, terminal, _kPendingBg, _kPendingAccent),
                    Text(_formatTime(createdAt), style: GoogleFonts.inter(fontSize: 11.5, color: AppConstants.posTextLight)),
                  ],
                ),
                const SizedBox(height: 14),

                Text('Items (${items.length})', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppConstants.posTextDark)),
                const SizedBox(height: 8),
                ...items.map((item) => _buildItemRow(item as Map<String, dynamic>, accent)),

                // Voided items (strikethrough + "Voided" label)
                ..._buildVoidedItemRows(ticket),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Total Amount', style: GoogleFonts.inter(fontSize: 11.5, color: AppConstants.posTextMedium)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatCurrency(grandTotal),
                              style: GoogleFonts.inter(fontSize: 19, fontWeight: FontWeight.w800, color: AppConstants.posGreen),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    isBusy
                        ? SizedBox(
                            width: 120, height: 42,
                            child: Center(child: CircularProgressIndicator(color: accent, strokeWidth: 2.5)),
                          )
                        : (isReady
                            ? ElevatedButton.icon(
                                onPressed: () => _closeTicket(ticket),
                                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                                label: Text('Close Ticket', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFEF4444),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 0,
                                ),
                              )
                            : ElevatedButton.icon(
                                onPressed: () => _markTicketReady(ticket),
                                icon: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                                label: Text('Ready', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _kKitchenAccent,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 0,
                                ),
                              )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Build rows for voided items with strikethrough + red "Voided" label.
  List<Widget> _buildVoidedItemRows(Map<String, dynamic> ticket) {
    final voidItems = ticket['void_items'] as List<dynamic>? ?? [];
    if (voidItems.isEmpty) return const [];

    return [
      const SizedBox(height: 6),
      ...voidItems.map((vi) {
        final item = vi as Map<String, dynamic>;
        final name = item['product_name'] as String? ?? 'Product';
        final qty  = AppConstants.parseInt(item['quantity'], 1);
        final price = AppConstants.parseDouble(item['price']);
        final total = price * qty;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 5),
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFEF4444),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  softWrap: true,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextLight,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: const Color(0xFFEF4444),
                    decorationThickness: 2,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '× $qty',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextLight,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: const Color(0xFFEF4444),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                formatCurrency(total),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextLight,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: const Color(0xFFEF4444),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Voided',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    ];
  }

  Widget _buildItemRow(Map<String, dynamic> item, Color accent) {
    final rawName = item['product_name'] as String? ?? 'Product';
    final qty     = AppConstants.parseInt(item['quantity'], 1);
    final price   = AppConstants.parseDouble(item['price']);
    final total   = price * qty;

    final nameLines = rawName.split('\n');
    final mainName  = nameLines.first;
    final subLines  = ReceiptItem.buildOrderItemSubLines(item);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 5),
                width: 6,
                height: 6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mainName,
                  softWrap: true,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '× $qty',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextMedium,
                ),
              ),
              const SizedBox(width: 8),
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
                    softWrap: true,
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
