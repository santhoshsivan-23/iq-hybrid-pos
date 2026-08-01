import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/auth_service.dart';

/// A nav item descriptor used by [SidebarWidget].
class SidebarNavItem {
  final String title;
  final IconData icon;
  const SidebarNavItem(this.title, this.icon);
}

/// Persistent left-side navigation sidebar for the POS app.
class SidebarWidget extends StatelessWidget {
  final int selectedIndex;
  final bool isListView;
  final List<SidebarNavItem> navItems;
  final ValueChanged<int> onItemSelected;
  final VoidCallback onToggleToList;
  final VoidCallback onToggleToGrid;
  final VoidCallback? onSettingsSelected;

  const SidebarWidget({
    super.key,
    required this.selectedIndex,
    required this.isListView,
    required this.navItems,
    required this.onItemSelected,
    required this.onToggleToList,
    required this.onToggleToGrid,
    this.onSettingsSelected,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
      width: isListView ? 220 : 72,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(3, 0),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildHeader(),
          const SizedBox(height: 10),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: navItems.length,
              itemBuilder: (ctx, i) => _buildNavItem(i),
            ),
          ),
          _buildSettingsButton(context),
          const SizedBox(height: 8),
          _buildLogout(context),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ── Header ─────────────────────────────────────────

  Widget _buildHeader() {
    return Container(
      height: 72,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF5F5F5))),
      ),
      child: isListView ? _buildListHeader() : _buildIconHeader(),
    );
  }

  Widget _buildListHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          _logo(),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'CHILI POS',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppConstants.posTextDark,
                letterSpacing: 0.8,
              ),
            ),
          ),
          // Grid/icon view toggle
          _toggleBtn(
            icon: Icons.grid_view_rounded,
            isActive: !isListView,
            tooltip: 'Icon view',
            onTap: onToggleToGrid,
          ),
          const SizedBox(width: 4),
          // List view toggle
          _toggleBtn(
            icon: Icons.view_list_rounded,
            isActive: isListView,
            tooltip: 'List view',
            onTap: onToggleToList,
          ),
        ],
      ),
    );
  }

  Widget _buildIconHeader() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _logo(),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: onToggleToList,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppConstants.posGreenLight,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Icon(
                Icons.view_list_rounded,
                size: 14,
                color: AppConstants.posGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _logo() {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppConstants.posGreen,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Center(
        child: Text('🌶️', style: TextStyle(fontSize: 20)),
      ),
    );
  }

  Widget _toggleBtn({
    required IconData icon,
    required bool isActive,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: isActive ? AppConstants.posGreenLight : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            icon,
            size: 16,
            color: isActive ? AppConstants.posGreen : const Color(0xFFBDBDBD),
          ),
        ),
      ),
    );
  }

  // ── Nav items ──────────────────────────────────────

  Widget _buildNavItem(int index) {
    final item = navItems[index];
    final isSelected = selectedIndex == index;

    return Tooltip(
      message: isListView ? '' : item.title,
      waitDuration: const Duration(milliseconds: 400),
      child: GestureDetector(
        onTap: () => onItemSelected(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: EdgeInsets.symmetric(
            horizontal: isListView ? 14 : 0,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color: isSelected ? AppConstants.posGreen : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment:
                isListView ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Icon(
                item.icon,
                size: 22,
                color: isSelected ? Colors.white : const Color(0xFF9E9E9E),
              ),
              if (isListView) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.title,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF6B7280),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ── Settings Button Above Logout ─────────────────

  Widget _buildSettingsButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Tooltip(
        message: isListView ? '' : 'Settings',
        child: GestureDetector(
          onTap: onSettingsSelected,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isListView ? 14 : 0,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: isListView
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.settings_outlined,
                  size: 20,
                  color: AppConstants.posTextDark,
                ),
                if (isListView) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Settings',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Logout ─────────────────────────────────────────

  Widget _buildLogout(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Tooltip(
        message: isListView ? '' : 'Logout',
        child: GestureDetector(
          onTap: () async {
            await AuthService.instance.logout();
            if (context.mounted) {
              Navigator.of(context).pushReplacementNamed('/login');
            }
          },
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isListView ? 14 : 0,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: AppConstants.posRedLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: isListView
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.logout_rounded,
                  size: 20,
                  color: AppConstants.posRed,
                ),
                if (isListView) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Logout',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.posRed,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
