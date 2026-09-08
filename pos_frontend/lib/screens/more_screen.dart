import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../constants/pos_sections.dart';
import '../models/user_model.dart';

/// Dedicated mobile screen listing secondary sections reachable under the
/// bottom navigation bar's "More" tab.
class MoreScreen extends StatelessWidget {
  final ValueChanged<PosSection> onSectionSelected;
  final UserModel? currentUser;

  const MoreScreen({
    super.key,
    required this.onSectionSelected,
    this.currentUser,
  });

  static const List<_MoreItemData> _items = [
    _MoreItemData(
      section: PosSection.dineIn,
      subtitle: 'Manage tables & floor layout',
    ),
    _MoreItemData(
      section: PosSection.kitchenIn,
      subtitle: 'Live kitchen display queue',
    ),
    _MoreItemData(
      section: PosSection.kitchenInT,
      subtitle: 'Interactive kitchen ticket board',
    ),
    _MoreItemData(
      section: PosSection.barcodeScanner,
      subtitle: 'Hardware scanner setup & testing',
    ),
    _MoreItemData(
      section: PosSection.printers,
      subtitle: 'Configure receipt & kitchen printers',
    ),
    _MoreItemData(
      section: PosSection.terminals,
      subtitle: 'Manage POS terminal devices',
    ),
    _MoreItemData(
      section: PosSection.categories,
      subtitle: 'Product categories & menu structure',
    ),
    _MoreItemData(
      section: PosSection.analysis,
      subtitle: 'Sales reports & analytics dashboard',
    ),
    _MoreItemData(
      section: PosSection.settings,
      subtitle: 'App preferences & system configuration',
    ),
    _MoreItemData(
      section: PosSection.account,
      subtitle: 'User profile & access control',
      requiresAdmin: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isAdmin = currentUser?.isAdmin ?? false;
    final availableItems = _items.where((item) => !item.requiresAdmin || isAdmin).toList();

    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Title
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: Color(0xFFE5E7EB), width: 1),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.grid_view_rounded,
                      color: Color(0xFF2563EB),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'More Options',
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Access secondary screens & system options',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Options List
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                itemCount: availableItems.length,
                separatorBuilder: (context, index) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = availableItems[index];
                  final section = item.section;

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => onSectionSelected(section),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                section.icon,
                                color: const Color(0xFF2563EB),
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    section.title,
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1F2937),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.subtitle,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF6B7280),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Color(0xFF9CA3AF),
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreItemData {
  final PosSection section;
  final String subtitle;
  final bool requiresAdmin;

  const _MoreItemData({
    required this.section,
    required this.subtitle,
    this.requiresAdmin = false,
  });
}
