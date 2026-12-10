import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../services/app_mode_controller.dart';
import '../services/offline_sync_service.dart';

/// Opens the confirmation modal when clicking the Header Online / Offline Mode
/// switch, handling explicit mode switching and Offline -> Online batch sync.
Future<void> showSwitchPosModeDialog(
  BuildContext context, {
  VoidCallback? onOpenOfflineHistory,
}) async {
  final isOffline = AppModeController.instance.isOfflineMode;
  final pendingCount = AppModeController.instance.pendingQueueCount.value;
  final failedCount = AppModeController.instance.failedQueueCount.value;
  final omittedCount = AppModeController.instance.omittedConflictCount.value;

  final chosenMode = await showDialog<PosConnectionMode>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (ctx) => _SwitchPosModeDialog(
      currentlyOffline: isOffline,
      pendingCount: pendingCount,
      failedCount: failedCount,
      omittedCount: omittedCount,
    ),
  );

  if (chosenMode == null || !context.mounted) return;

  if (chosenMode == PosConnectionMode.offline) {
    await AppModeController.instance.setOfflineMode();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Switched to Offline Mode. Orders are stored locally in SQLite until you return Online.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFB45309),
          duration: const Duration(seconds: 4),
        ),
      );
    return;
  }

  if (chosenMode == PosConnectionMode.online) {
    final report = await showDialog<OfflineSyncReport>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => const _OfflineSyncProgressDialog(),
    );

    if (!context.mounted || report == null) return;

    if (!report.switchedToOnline) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.cloud_off_rounded, color: AppConstants.posRed),
              const SizedBox(width: 10),
              Text(
                'Unable to Switch Online',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 17),
              ),
            ],
          ),
          content: Text(
            report.message,
            style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextMedium),
          ),
          actions: [
            if (onOpenOfflineHistory != null)
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenOfflineHistory();
                },
                child: const Text('Offline Sales History'),
              ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
              ),
              child: const Text('Stay in Offline Mode'),
            ),
          ],
        ),
      );
      return;
    }

    if (report.omittedCount > 0 || report.failedCount > 0) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Online Sync Complete with Notices',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  report.message,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    color: AppConstants.posTextDark,
                  ),
                ),
                if (report.omittedOrders.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Omitted Tables (Already Occupied Online):',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 190),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: report.omittedOrders.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final item = report.omittedOrders[idx];
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${item.orderNumber} (${item.tableName})',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Text(
                                item.occupiedByOrder.isNotEmpty
                                    ? 'Live: ${item.occupiedByOrder}'
                                    : 'Occupied',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (onOpenOfflineHistory != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenOfflineHistory();
                },
                icon: const Icon(Icons.history_rounded, size: 17),
                label: const Text('Review in Offline Sales History'),
              ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
              ),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              report.message,
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
            backgroundColor: AppConstants.posGreen,
            duration: const Duration(seconds: 4),
          ),
        );
    }
  }
}

class _SwitchPosModeDialog extends StatelessWidget {
  final bool currentlyOffline;
  final int pendingCount;
  final int failedCount;
  final int omittedCount;

  const _SwitchPosModeDialog({
    required this.currentlyOffline,
    required this.pendingCount,
    required this.failedCount,
    required this.omittedCount,
  });

  @override
  Widget build(BuildContext context) {
    final queuedTotal = pendingCount + failedCount;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      color: AppConstants.posGreenDark,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Switch POS Mode',
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'How would you like to operate the POS?',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: AppConstants.posTextMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _ModeChoiceCard(
                icon: Icons.cloud_done_rounded,
                title: 'Online Mode',
                subtitle: 'Existing mode',
                description:
                    'Continue using the existing backend APIs and complete current POS functionality.${currentlyOffline && queuedTotal > 0 ? '\nWill automatically synchronize $queuedTotal pending order(s) to the backend & KDS.' : ''}',
                selected: !currentlyOffline,
                accentColor: AppConstants.posGreen,
                onTap: () => Navigator.of(context).pop(
                  currentlyOffline ? PosConnectionMode.online : null,
                ),
              ),
              const SizedBox(height: 12),
              _ModeChoiceCard(
                icon: Icons.storage_rounded,
                title: 'Offline Mode',
                subtitle: 'Local SQLite',
                description:
                    'Save orders and related transactions locally. Synchronize them when switching back to Online Mode.',
                selected: currentlyOffline,
                accentColor: const Color(0xFFD97706),
                onTap: () => Navigator.of(context).pop(
                  !currentlyOffline ? PosConnectionMode.offline : null,
                ),
              ),
              if (omittedCount > 0) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Text(
                    '$omittedCount omitted table order(s) awaiting review in Offline Sales History.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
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

class _ModeChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String description;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _ModeChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: selected ? accentColor.withValues(alpha: 0.08) : const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accentColor : AppConstants.posBorder,
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: accentColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          subtitle,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: accentColor,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (selected)
                        Icon(Icons.check_circle_rounded, color: accentColor, size: 20),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfflineSyncProgressDialog extends StatefulWidget {
  const _OfflineSyncProgressDialog();

  @override
  State<_OfflineSyncProgressDialog> createState() =>
      _OfflineSyncProgressDialogState();
}

class _OfflineSyncProgressDialogState
    extends State<_OfflineSyncProgressDialog> {
  OfflineSyncProgress _progress = const OfflineSyncProgress(
    stage: 'health',
    totalOrders: 0,
    processedOrders: 0,
    syncedOrders: 0,
    omittedOrders: 0,
    failedOrders: 0,
    message: 'Starting synchronization...',
  );

  @override
  void initState() {
    super.initState();
    _startSync();
  }

  Future<void> _startSync() async {
    final report = await OfflineSyncService.instance.synchronizeAndSwitchOnline(
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (mounted) Navigator.of(context).pop(report);
  }

  @override
  Widget build(BuildContext context) {
    final hasProgress = _progress.totalOrders > 0;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.8),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Synchronizing Offline POS Data',
                      style: GoogleFonts.inter(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                _progress.message,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: AppConstants.posTextMedium,
                ),
              ),
              const SizedBox(height: 14),
              LinearProgressIndicator(
                value: hasProgress ? _progress.fraction : null,
                minHeight: 8,
                borderRadius: BorderRadius.circular(999),
              ),
              if (hasProgress) ...[
                const SizedBox(height: 10),
                Text(
                  'Processed ${_progress.processedOrders} / ${_progress.totalOrders} '
                  '(Synced: ${_progress.syncedOrders}'
                  '${_progress.omittedOrders > 0 ? ', Omitted: ${_progress.omittedOrders}' : ''}'
                  '${_progress.failedOrders > 0 ? ', Failed: ${_progress.failedOrders}' : ''})',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.posTextMedium,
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
