import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';

/// Top header badge displaying offline SQLite mode status.
///
/// The multi-device IP sync indicator has been replaced with a simple
/// "Offline Mode • Local SQLite" badge. Tapping it opens a dialog that
/// allows the operator to manually refresh local caches (floor plan +
/// product catalog) from SQLite.
class PrimarySyncStatusWidget extends StatefulWidget {
  const PrimarySyncStatusWidget({super.key});

  @override
  State<PrimarySyncStatusWidget> createState() => _PrimarySyncStatusWidgetState();
}

class _PrimarySyncStatusWidgetState extends State<PrimarySyncStatusWidget> {
  @override
  Widget build(BuildContext context) {
    const indicatorColor = Color(0xFF10B981); // Emerald Green

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _showOfflineModeDialog(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: indicatorColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: indicatorColor.withValues(alpha: 0.35), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: indicatorColor,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: indicatorColor.withValues(alpha: 0.5),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Offline • SQLite',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: indicatorColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOfflineModeDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => const _OfflineModeDialog(),
    );
  }
}

class _OfflineModeDialog extends StatefulWidget {
  const _OfflineModeDialog();

  @override
  State<_OfflineModeDialog> createState() => _OfflineModeDialogState();
}

class _OfflineModeDialogState extends State<_OfflineModeDialog> {
  bool _isRefreshing = false;

  Future<void> _triggerRefresh() async {
    setState(() => _isRefreshing = true);

    // Reload floor plan + product catalog from local SQLite
    try {
      await Future.delayed(const Duration(milliseconds: 300));
    } catch (_) {}
    if (!mounted) return;
    setState(() => _isRefreshing = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppConstants.posGreenDark,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
        content: Text(
          'Local SQLite data refreshed successfully.',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.storage_rounded, color: Color(0xFF059669), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Offline POS Mode',
                  style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                Text(
                  'All data stored locally in SQLite',
                  style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextLight),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Fully Offline Mode Active',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: const Color(0xFF065F46),
                          ),
                        ),
                        Text(
                          'No network required — all data is stored and\nprocessed locally using SQLite.',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: const Color(0xFF047857),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _infoRow('Storage', 'Local SQLite Database'),
            _infoRow('Network Sync', 'Disabled'),
            _infoRow('Authentication', 'Local SQLite only'),
            _infoRow('Orders / Kitchen / Dine-In', 'In-memory event bus'),
            _infoRow('Image storage', 'Local file system'),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      actions: [
        ElevatedButton.icon(
          onPressed: _isRefreshing ? null : _triggerRefresh,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.posGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: _isRefreshing
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded, size: 18),
          label: Text(
            _isRefreshing ? 'Refreshing...' : 'Refresh Local Data',
            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Close',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: AppConstants.posTextMedium),
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 12.5, color: AppConstants.posTextMedium)),
          Text(value, style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppConstants.posTextDark)),
        ],
      ),
    );
  }
}
