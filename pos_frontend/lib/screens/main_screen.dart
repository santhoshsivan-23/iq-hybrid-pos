import 'package:flutter/material.dart';
import '../constants/app_constants.dart';
import '../constants/pos_sections.dart';
import '../widgets/app_header.dart';
import '../widgets/sidebar_widget.dart';
import '../screens/quick_sale_screen.dart';
import '../screens/inventory_screen.dart';
import '../screens/category_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/dine_in_screen.dart';
import '../screens/kitchen_in_screen.dart';
import '../screens/sales_history_screen.dart';
import '../screens/printers_screen.dart';
import '../screens/analytics_dashboard_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/account_screen.dart';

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

  void _toggleSidebar() {
    setState(() => _isListView = !_isListView);
  }

  void _selectSection(PosSection section) {
    if (_selectedSection == section) return;
    setState(() => _selectedSection = section);
  }

  Widget _buildContent() {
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
        return KitchenInScreen(onMenuToggle: _toggleSidebar);
      case PosSection.salesHistory:
        return SalesHistoryScreen(onMenuToggle: _toggleSidebar);
      case PosSection.inventory:
        return const InventoryScreen();
      case PosSection.categories:
        return const CategoryScreen();
      case PosSection.analysis:
        return const AnalyticsDashboardScreen();
      case PosSection.printers:
        return PrintersScreen(onMenuToggle: _toggleSidebar);
      case PosSection.account:
        return const AccountScreen();
      case PosSection.settings:
        return const SettingsScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: Column(
        children: [
          // Fixed across every section — the body below is what swaps.
          AppHeader(
            activeSection: _selectedSection,
            onSectionSelected: _selectSection,
          ),
          Expanded(
            child: Row(
              children: [
                SidebarWidget(
                  selectedSection: _selectedSection,
                  isListView: _isListView,
                  primarySections: kSidebarPrimarySections,
                  bottomSections: kSidebarBottomSections,
                  onSectionSelected: _selectSection,
                  onToggleToList: () => setState(() => _isListView = true),
                  onToggleToGrid: () => setState(() => _isListView = false),
                ),
                Expanded(child: _buildContent()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
