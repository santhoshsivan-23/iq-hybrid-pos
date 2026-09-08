import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../constants/pos_sections.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/barcode_scanner_service.dart';
import '../services/socket_service.dart';
import '../services/sync/peer_mesh_sync_service.dart';
import '../widgets/app_header.dart';
import '../widgets/mobile_bottom_nav_bar.dart';
import '../widgets/sidebar_widget.dart';
import '../screens/barcode_scanner_screen.dart';
import '../screens/quick_sale_screen.dart';
import '../screens/inventory_screen.dart';
import '../screens/category_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/dine_in_screen.dart';
import '../screens/kitchen_in_screen.dart';
import '../screens/kitchen_in_t_screen.dart';
import '../screens/sales_history_screen.dart';
import '../screens/printers_screen.dart';
import '../screens/analytics_dashboard_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/account_screen.dart';
import '../screens/terminals_screen.dart';
import '../screens/more_screen.dart';

/// Root POS screen: a fixed header across the top, the sidebar on the left,
/// and the active section's content filling the rest.
///
/// Defaults to Quick Sale after login.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  PosSection _selectedSection = PosSection.quickSale;

  /// True  → list view  (icon + label, 220 px wide)
  /// False → grid view  (icon only,    72 px wide)
  bool _isListView = true;

  /// Controls whether the mobile "More" menu screen is currently active.
  bool _showingMoreScreen = false;

  /// Bumped whenever a live order arrives. Order-list screens take it as their
  /// [Key], so Flutter rebuilds them from scratch and they refetch — that keeps
  /// the refresh here instead of every screen needing its own socket listener.
  int _liveOrderRevision = 0;

  UserModel? _currentUser;

  /// Subscribed here directly.
  ///
  /// This used to arrive through the alert-card overlay that wrapped the shell,
  /// which meant the refresh was a side effect of showing a popup. The popup is
  /// gone — arrivals are collected in the header's bell now — but the boards
  /// still have to notice an order landed, so the subscription moved to the one
  /// widget that was always going to outlive it.
  StreamSubscription<OrderEvent>? _orderSub;

  @override
  void initState() {
    super.initState();
    _loadUser();
    _orderSub = SocketService.instance.onOrderChanged.listen(_onLiveOrder);

    // Started from the shell rather than from `main()`: this installs a
    // keyboard handler, and over the login screen every keystroke belongs to a
    // password field. Started here rather than from the Barcode Scanner screen
    // because a scan has to reach an open Dine-In or Quick Sale cart whether or
    // not anyone has visited the settings screen this session.
    BarcodeScannerService.instance.start();
  }

  Future<void> _loadUser() async {
    final user = await AuthService.instance.getStoredUser();
    if (mounted) setState(() => _currentUser = user);
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    super.dispose();
  }

  void _onLiveOrder(OrderEvent event) {
    if (!mounted) return;
    setState(() => _liveOrderRevision++);
  }

  void _toggleSidebar() {
    setState(() => _isListView = !_isListView);
  }

  void _selectSection(PosSection section) {
    setState(() {
      _selectedSection = section;
      _showingMoreScreen = false;
    });
  }

  void _toggleMoreScreen() {
    setState(() => _showingMoreScreen = true);
  }

  List<PosSection> get _bottomSections {
    final isAdmin = _currentUser?.isAdmin ?? false;
    if (isAdmin) {
      return kSidebarBottomSections;
    }
    return kSidebarBottomSections.where((s) => s != PosSection.account).toList();
  }

  Widget _buildContent() {
    if (_showingMoreScreen) {
      return MoreScreen(
        currentUser: _currentUser,
        onSectionSelected: _selectSection,
      );
    }

    switch (_selectedSection) {
      case PosSection.dashboard:
        // "New Order" on the dashboard jumps straight to Quick Sale.
        return DashboardScreen(onNewOrder: () => _selectSection(PosSection.quickSale));
      case PosSection.dineIn:
        // Both ordering screens are header-free — the sidebar is collapsed
        // from its own toggle rather than from inside the screen.
        return const DineInScreen();
      case PosSection.quickSale:
        return const QuickSaleScreen();
      case PosSection.kitchenIn:
        // Keyed on the live-order counter so an incoming order rebuilds the
        // kitchen queue — that is the screen a Primary terminal is watching.
        return KitchenInScreen(
          key: ValueKey('kitchen-$_liveOrderRevision'),
          onMenuToggle: _toggleSidebar,
        );
      case PosSection.kitchenInT:
        // Not keyed on the live-order counter: this board subscribes to the
        // order stream itself and merges arrivals in place. Remounting it here
        // as well would refetch twice and throw away the operator's scroll
        // position — and would only fire on a Primary terminal, which is
        // exactly the gap the screen's own subscription closes.
        return KitchenInTScreen(onMenuToggle: _toggleSidebar);
      case PosSection.salesHistory:
        return SalesHistoryScreen(
          key: ValueKey('history-$_liveOrderRevision'),
          onMenuToggle: _toggleSidebar,
        );
      case PosSection.inventory:
        return const InventoryScreen();
      case PosSection.categories:
        return const CategoryScreen();
      case PosSection.analysis:
        return const AnalyticsDashboardScreen();
      case PosSection.barcodeScanner:
        return BarcodeScannerScreen(onMenuToggle: _toggleSidebar);
      case PosSection.printers:
        return PrintersScreen(onMenuToggle: _toggleSidebar);
      case PosSection.account:
        final isAdmin = _currentUser?.isAdmin ?? false;
        if (!isAdmin) {
          return const QuickSaleScreen();
        }
        return const AccountScreen();
      case PosSection.settings:
        return const SettingsScreen();
      case PosSection.terminals:
        return const TerminalsScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 600;

          return Column(
            children: [
              // Fixed across every section — the body below is what swaps.
              AppHeader(
                activeSection: _selectedSection,
                onSectionSelected: _selectSection,
              ),
              ListenableBuilder(
                listenable: PeerMeshSyncService.instance,
                builder: (context, _) {
                  if (!PeerMeshSyncService.instance.isCatchupSyncing) return const SizedBox.shrink();
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            PeerMeshSyncService.instance.catchupSyncStatus.isNotEmpty
                                ? PeerMeshSyncService.instance.catchupSyncStatus
                                : 'Syncing Data... Synchronizing missing orders and catalog updates.',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              Expanded(
                child: Row(
                  children: [
                    if (!isMobile)
                      SidebarWidget(
                        selectedSection: _selectedSection,
                        isListView: _isListView,
                        primarySections: kSidebarPrimarySections,
                        bottomSections: _bottomSections,
                        onSectionSelected: _selectSection,
                        onToggleToList: () => setState(() => _isListView = true),
                        onToggleToGrid: () => setState(() => _isListView = false),
                      ),
                    Expanded(child: _buildContent()),
                  ],
                ),
              ),
              if (isMobile)
                MobileBottomNavBar(
                  activeSection: _selectedSection,
                  isMoreActive: _showingMoreScreen,
                  onSectionSelected: _selectSection,
                  onMoreTap: _toggleMoreScreen,
                ),
            ],
          );
        },
      ),
    );
  }
}
