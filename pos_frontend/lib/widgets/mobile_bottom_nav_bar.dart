import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../constants/pos_sections.dart';

/// Fixed bottom navigation bar visible only on mobile screens (< 600px width).
/// Displays 5 options: Dashboard, Quick Sale, Sales History, Inventory, and More.
class MobileBottomNavBar extends StatelessWidget {
  final PosSection activeSection;
  final bool isMoreActive;
  final ValueChanged<PosSection> onSectionSelected;
  final VoidCallback onMoreTap;

  const MobileBottomNavBar({
    super.key,
    required this.activeSection,
    required this.isMoreActive,
    required this.onSectionSelected,
    required this.onMoreTap,
  });

  static const List<PosSection> _mainSections = [
    PosSection.dashboard,
    PosSection.quickSale,
    PosSection.salesHistory,
    PosSection.inventory,
  ];

  @override
  Widget build(BuildContext context) {
    // If we are currently showing MoreScreen, OR activeSection is not one of the 4 main tabs,
    // then the "More" tab is active.
    final bool isSecondarySection = !_mainSections.contains(activeSection);
    final bool moreTabSelected = isMoreActive || isSecondarySection;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(
          top: BorderSide(color: Color(0xFFE5E7EB), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(
                context,
                section: PosSection.dashboard,
                label: 'Dashboard',
                icon: Icons.dashboard_rounded,
                isSelected: !moreTabSelected && activeSection == PosSection.dashboard,
                onTap: () => onSectionSelected(PosSection.dashboard),
              ),
              _buildNavItem(
                context,
                section: PosSection.quickSale,
                label: 'Quick Sale',
                icon: Icons.point_of_sale_rounded,
                isSelected: !moreTabSelected && activeSection == PosSection.quickSale,
                onTap: () => onSectionSelected(PosSection.quickSale),
              ),
              _buildNavItem(
                context,
                section: PosSection.salesHistory,
                label: 'History',
                icon: Icons.history_rounded,
                isSelected: !moreTabSelected && activeSection == PosSection.salesHistory,
                onTap: () => onSectionSelected(PosSection.salesHistory),
              ),
              _buildNavItem(
                context,
                section: PosSection.inventory,
                label: 'Inventory',
                icon: Icons.inventory_2_rounded,
                isSelected: !moreTabSelected && activeSection == PosSection.inventory,
                onTap: () => onSectionSelected(PosSection.inventory),
              ),
              _buildNavItem(
                context,
                section: null,
                label: 'More',
                icon: Icons.grid_view_rounded,
                isSelected: moreTabSelected,
                onTap: onMoreTap,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required PosSection? section,
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final activeColor = const Color(0xFF2563EB);
    final inactiveColor = const Color(0xFF6B7280);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        splashColor: activeColor.withValues(alpha: 0.1),
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: isSelected ? activeColor.withValues(alpha: 0.12) : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                icon,
                size: 22,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeColor : inactiveColor,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
