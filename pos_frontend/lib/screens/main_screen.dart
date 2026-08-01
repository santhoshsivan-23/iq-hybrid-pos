import 'package:flutter/material.dart';
import '../widgets/sidebar_widget.dart';
import '../screens/quick_sale_screen.dart';
import '../screens/inventory_screen.dart';
import '../screens/category_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/dine_in_screen.dart';
import '../screens/kitchen_in_screen.dart';
import '../screens/sales_history_screen.dart';
import '../screens/placeholder_screen.dart';
import '../screens/printers_screen.dart';
import '../screens/analytics_dashboard_screen.dart';

/// Nav item definitions for the POS sidebar.
const List<SidebarNavItem> _navItems = [
  SidebarNavItem('Dashboard',     Icons.dashboard_rounded),
  SidebarNavItem('Dine In',       Icons.table_restaurant_rounded),
  SidebarNavItem('Quick Sale',    Icons.point_of_sale_rounded),
  SidebarNavItem('Kitchen In',    Icons.kitchen_rounded),
  SidebarNavItem('Sales History', Icons.history_rounded),
  SidebarNavItem('Inventory',     Icons.inventory_2_rounded),
  SidebarNavItem('Categories',    Icons.category_rounded),
  SidebarNavItem('Analysis',      Icons.analytics_rounded),
  SidebarNavItem('Printers',      Icons.print_rounded),
  SidebarNavItem('Account',       Icons.manage_accounts_rounded),
];

/// Root POS screen: persistent sidebar on the left + content area on the right.
///
/// Defaults to the Quick Sale screen (index 2) after login.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  /// Selected nav index; defaults to Quick Sale (2).
  /// 99 = Settings screen (accessed via Settings button above Logout).
  int _selectedIndex = 2;

  /// True  → list view  (icon + label, 220 px wide)
  /// False → grid view  (icon only,    72 px wide)
  bool _isListView = true;

  void _toggleSidebar() {
    setState(() => _isListView = !_isListView);
  }

  Widget _buildContent() {
    switch (_selectedIndex) {
      case 0:
        return const AnalyticsDashboardScreen();
      case 1:
        return DineInScreen(onMenuToggle: _toggleSidebar);
      case 2:
        return QuickSaleScreen(onMenuToggle: _toggleSidebar);
      case 3:
        return KitchenInScreen(onMenuToggle: _toggleSidebar);
      case 4:
        return SalesHistoryScreen(onMenuToggle: _toggleSidebar);
      case 5:
        return const InventoryScreen();
      case 6:
        return const CategoryScreen();
      case 7:
        return const AnalyticsDashboardScreen();
      case 8:
        return PrintersScreen(onMenuToggle: _toggleSidebar);
      case 9:
        return const PlaceholderScreen(title: 'Account',   icon: Icons.manage_accounts_rounded);
      case 99:
        return const SettingsScreen();
      default:
        return const PlaceholderScreen(title: 'Dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      body: Row(
        children: [
          SidebarWidget(
            selectedIndex:   _selectedIndex,
            isListView:      _isListView,
            navItems:        _navItems,
            onItemSelected:  (i) => setState(() => _selectedIndex = i),
            onToggleToList:  () => setState(() => _isListView = true),
            onToggleToGrid:  () => setState(() => _isListView = false),
            onSettingsSelected: () => setState(() => _selectedIndex = 99),
          ),
          Expanded(child: _buildContent()),
        ],
      ),
    );
  }
}
