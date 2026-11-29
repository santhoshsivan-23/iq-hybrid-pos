import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../services/pos_service.dart';
import '../state/product_catalog.dart';

enum SubTerminalSyncGateResult {
  upToDate,
  synced,
  cancelled,
}

typedef ProductSyncGateResult = SubTerminalSyncGateResult;

/// Alias matching POS Front-End naming for checkout / order-placement sync checks.
Future<SubTerminalSyncGateResult> checkProductSyncBeforeProceeding(
  BuildContext context, {
  String actionTitle = 'Update Required',
  int? pendingCount,
  String? message,
  List<int>? pendingProductIds,
  List<int>? pendingModifierIds,
  List<int>? pendingModifierSetIds,
  bool hasModifierChanges = false,
  bool forcePrompt = false,
}) =>
    checkSubTerminalProductSync(
      context,
      actionTitle: actionTitle,
      pendingCount: pendingCount,
      message: message,
      pendingProductIds: pendingProductIds,
      pendingModifierIds: pendingModifierIds,
      pendingModifierSetIds: pendingModifierSetIds,
      hasModifierChanges: hasModifierChanges,
      forcePrompt: forcePrompt,
    );

/// Checks if the Admin Panel pushed Product, Modifier, or Modifier Set updates
/// for this terminal/business. When [forcePrompt] is false, queries
/// `/api/products/sync-status` first (including Cash Register open status and
/// connectivity checks). If updates are pending, presents the Update Product
/// confirmation dialog and performs targeted/delta sync before proceeding.
Future<SubTerminalSyncGateResult> checkSubTerminalProductSync(
  BuildContext context, {
  String? actionTitle,
  int? pendingCount,
  String? message,
  List<int>? pendingProductIds,
  List<int>? pendingModifierIds,
  List<int>? pendingModifierSetIds,
  bool hasModifierChanges = false,
  bool forcePrompt = false,
}) async {
  var resolvedCount = pendingCount ?? 0;
  var resolvedMessage = message;
  var resolvedProductIds = pendingProductIds ?? const <int>[];
  var resolvedModifierIds = pendingModifierIds ?? const <int>[];
  var resolvedModifierSetIds = pendingModifierSetIds ?? const <int>[];
  var resolvedHasModifierChanges = hasModifierChanges ||
      resolvedModifierIds.isNotEmpty ||
      resolvedModifierSetIds.isNotEmpty;

  if (!forcePrompt) {
    final status = await PosService.instance.checkSyncStatus();
    if (!context.mounted) return SubTerminalSyncGateResult.cancelled;

    if (!status.reachable) {
      final isOffline = status.failureReason == 'offline';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isOffline
                ? 'Cannot verify menu updates right now because you appear offline.'
                : 'Unable to check menu sync status with server. Please retry.',
          ),
          backgroundColor: AppConstants.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return SubTerminalSyncGateResult.cancelled;
    }

    if (!status.isRegisterOpen) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cash register is closed for this terminal. Re-open the shift before placing orders.',
          ),
          backgroundColor: AppConstants.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return SubTerminalSyncGateResult.cancelled;
    }

    if (!status.syncRequired) {
      return SubTerminalSyncGateResult.upToDate;
    }

    resolvedCount = status.pendingCount;
    resolvedMessage ??= status.message;
    if (status.pendingProductIds.isNotEmpty) {
      resolvedProductIds = status.pendingProductIds;
    }
    if (status.pendingModifierIds.isNotEmpty) {
      resolvedModifierIds = status.pendingModifierIds;
    }
    if (status.pendingModifierSetIds.isNotEmpty) {
      resolvedModifierSetIds = status.pendingModifierSetIds;
    }
    resolvedHasModifierChanges = resolvedHasModifierChanges ||
        resolvedModifierIds.isNotEmpty ||
        resolvedModifierSetIds.isNotEmpty;
  }

  if (!context.mounted) return SubTerminalSyncGateResult.cancelled;

  final didSync = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => ProductSyncRequiredDialog(
      title: actionTitle ?? 'Product Updates Available',
      message: resolvedMessage ??
          'Products or modifiers were updated in the Admin Panel. Update your menu before continuing.',
      pendingCount: resolvedCount,
      pendingProductIds: resolvedProductIds,
      pendingModifierIds: resolvedModifierIds,
      pendingModifierSetIds: resolvedModifierSetIds,
      hasModifierChanges: resolvedHasModifierChanges,
    ),
  );

  if (didSync == true) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const ProductUpdateSuccessDialog(),
      );
    }
    return SubTerminalSyncGateResult.synced;
  }
  return SubTerminalSyncGateResult.cancelled;
}

class ProductSyncRequiredDialog extends StatefulWidget {
  final String title;
  final String message;
  final int pendingCount;
  final List<int> pendingProductIds;
  final List<int> pendingModifierIds;
  final List<int> pendingModifierSetIds;
  final bool hasModifierChanges;

  const ProductSyncRequiredDialog({
    super.key,
    required this.title,
    required this.message,
    this.pendingCount = 0,
    this.pendingProductIds = const [],
    this.pendingModifierIds = const [],
    this.pendingModifierSetIds = const [],
    this.hasModifierChanges = false,
  });

  @override
  State<ProductSyncRequiredDialog> createState() =>
      _ProductSyncRequiredDialogState();
}

class _ProductSyncRequiredDialogState
    extends State<ProductSyncRequiredDialog> {
  bool _syncing = false;
  String? _error;

  Future<void> _handleUpdateProducts() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _error = null;
    });

    final catalog = ProductCatalog.instance;
    final hasModOrSetChanges = widget.hasModifierChanges ||
        widget.pendingModifierIds.isNotEmpty ||
        widget.pendingModifierSetIds.isNotEmpty;

    bool ok;
    if (!hasModOrSetChanges && widget.pendingProductIds.isNotEmpty) {
      ok = await catalog.syncUpdatedProducts(widget.pendingProductIds);
    } else if (widget.pendingProductIds.isNotEmpty ||
        widget.pendingModifierIds.isNotEmpty ||
        widget.pendingModifierSetIds.isNotEmpty) {
      ok = await catalog.syncUpdatedProducts(
        widget.pendingProductIds,
        modifierIds: widget.pendingModifierIds,
        modifierSetIds: widget.pendingModifierSetIds,
        syncModifiersToo: hasModOrSetChanges,
      );
    } else {
      ok = await catalog.syncPendingUpdates();
    }

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _syncing = false;
        _error = catalog.lastError ??
            'Could not synchronize updates. Check network and retry.';
      });
    }
  }

  List<String> _buildSummaryChips() {
    final chips = <String>[];
    if (widget.pendingProductIds.isNotEmpty) {
      chips.add(
        '${widget.pendingProductIds.length} product(s)',
      );
    }
    if (widget.pendingModifierIds.isNotEmpty) {
      chips.add(
        '${widget.pendingModifierIds.length} modifier(s)',
      );
    }
    if (widget.pendingModifierSetIds.isNotEmpty) {
      chips.add(
        '${widget.pendingModifierSetIds.length} modifier set(s)',
      );
    }
    if (chips.isEmpty && widget.pendingCount > 0) {
      chips.add('${widget.pendingCount} pending update(s)');
    }
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    final chips = _buildSummaryChips();

    return AlertDialog(
      backgroundColor: AppConstants.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.sync_problem_rounded,
              color: AppConstants.orange,
              size: 20,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              widget.title,
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppConstants.textDark,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.message,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: AppConstants.textMedium,
              height: 1.45,
            ),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final label in chips)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      label,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFD97706),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppConstants.red,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _syncing ? null : () => Navigator.of(context).pop(false),
          child: Text(
            'Cancel',
            style: GoogleFonts.inter(color: AppConstants.textMedium),
          ),
        ),
        ElevatedButton.icon(
          key: const Key('subterminal_sync_update_btn'),
          onPressed: _syncing ? null : _handleUpdateProducts,
          icon: _syncing
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.refresh_rounded, size: 17, color: Colors.white),
          label: Text(_syncing ? 'Updating…' : 'Update Product'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.green,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

class ProductUpdateSuccessDialog extends StatelessWidget {
  const ProductUpdateSuccessDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppConstants.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppConstants.greenLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              color: AppConstants.greenDark,
              size: 22,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              'Menu Updated',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppConstants.textDark,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'Updated products and modifiers have been synced and applied to your cart.',
        style: GoogleFonts.inter(
          fontSize: 13.5,
          color: AppConstants.textMedium,
          height: 1.45,
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.green,
            foregroundColor: Colors.white,
          ),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}
