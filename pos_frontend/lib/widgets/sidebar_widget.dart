import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../constants/pos_sections.dart';

/// Persistent left-side navigation sidebar for the POS app.
///
/// Carries only the primary sections plus a pinned secondary group at the
/// bottom — Sales History, Inventory, Category, Analysis, Settings and Logout
/// live in the fixed header instead.
class SidebarWidget extends StatelessWidget {
  final PosSection selectedSection;
  final bool isListView;

  /// Main scrolling column of sections.
  final List<PosSection> primarySections;

  /// Pinned group at the bottom, rendered on its own tinted surface.
  final List<PosSection> bottomSections;

  final ValueChanged<PosSection> onSectionSelected;
  final VoidCallback onToggleToList;
  final VoidCallback onToggleToGrid;

  const SidebarWidget({
    super.key,
    required this.selectedSection,
    required this.isListView,
    required this.primarySections,
    required this.bottomSections,
    required this.onSectionSelected,
    required this.onToggleToList,
    required this.onToggleToGrid,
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
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final section in primarySections) _buildNavItem(section),
              ],
            ),
          ),
          if (bottomSections.isNotEmpty) _buildBottomGroup(),
          const SizedBox(height: 16),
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
              child: const Icon(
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

  Widget _buildNavItem(PosSection section) {
    final isSelected = selectedSection == section;

    return Tooltip(
      message: isListView ? '' : section.title,
      waitDuration: const Duration(milliseconds: 400),
      child: GestureDetector(
        onTap: () => onSectionSelected(section),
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
                section.icon,
                size: 22,
                color: isSelected ? Colors.white : const Color(0xFF9E9E9E),
              ),
              if (isListView) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    section.title,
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

  // ── Pinned bottom group ────────────────────────────

  /// Printers and Account, set apart from the primary sections by their own
  /// tinted surface and border.
  Widget _buildBottomGroup() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: EdgeInsets.symmetric(horizontal: isListView ? 6 : 4, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.posBorderMedium),
      ),
      child: Column(
        children: [
          for (final section in bottomSections) _buildBottomItem(section),
        ],
      ),
    );
  }

  Widget _buildBottomItem(PosSection section) {
    final isSelected = selectedSection == section;

    return Tooltip(
      message: isListView ? '' : section.title,
      waitDuration: const Duration(milliseconds: 400),
      child: GestureDetector(
        onTap: () => onSectionSelected(section),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: EdgeInsets.symmetric(
            horizontal: isListView ? 10 : 0,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: isSelected ? AppConstants.posGreen : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment:
                isListView ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Icon(
                section.icon,
                size: 20,
                color: isSelected ? Colors.white : AppConstants.posTextMedium,
              ),
              if (isListView) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    section.title,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: isSelected
                          ? Colors.white
                          : AppConstants.posTextDark,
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
}
