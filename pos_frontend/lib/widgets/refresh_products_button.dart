import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';

// ══════════════════════════════════════════════════════
//  REFRESH / SYNC BUTTON
//
//  The one way to make the POS go and ask the server for the menu.
//
//      [ ↻ Refresh ] ──▶ Product API ──▶ Local Product DB
//                                              │
//                                     ┌────────┴────────┐
//                                Quick Sale         Dine-In
//
//  It lives in the shared header rather than inside an ordering screen for two
//  reasons. The catalogue is shared, so a Refresh from Quick Sale and one from
//  Dine-In would have to be the same button anyway; and a manager who has just
//  changed a price is as likely to be looking at Inventory as at the till.
//
//  Everything on screen stays put while it runs. The old products are still the
//  best answer available until better ones arrive — and if they never do, they
//  are still the best answer, so a failure leaves them exactly where they are
//  and says so in a snackbar.
// ══════════════════════════════════════════════════════

class RefreshProductsButton extends StatefulWidget {
  /// False on narrow windows, where the header drops its labels and this
  /// becomes an icon.
  final bool showLabel;

  const RefreshProductsButton({super.key, this.showLabel = true});

  @override
  State<RefreshProductsButton> createState() => _RefreshProductsButtonState();
}

class _RefreshProductsButtonState extends State<RefreshProductsButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _manualRefreshing = false;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_manualRefreshing) return;

    final catalog = ProductCatalog.instance;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _manualRefreshing = true;
    });
    _spin.repeat();

    try {
      // Trigger floor/table sync alongside catalog refresh
      unawaited(FloorPlanState.instance.refresh());
      // Manual header refresh performs a full synchronization: downloads all
      // product details and images into Android local storage & SQLite cache.
      final ok = await catalog.refresh(forceFull: true);

      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Products updated.'
                : catalog.lastError ??
                    'Unable to refresh products. Please try again.',
            style: GoogleFonts.inter(color: Colors.white),
          ),
          backgroundColor: ok ? AppConstants.posGreenDark : AppConstants.posRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(16),
          duration: Duration(seconds: ok ? 2 : 4),
        ),
      );
    } finally {
      _spin.stop();
      _spin.reset();
      if (mounted) {
        setState(() {
          _manualRefreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only spin and show loading state when manually clicked by the user.
    // Background delta syncs (e.g. from order completion or sockets) must
    // NEVER cause this button to load or animate automatically.
    final busy = _manualRefreshing;

    return Tooltip(
      message: busy
          ? 'Refreshing products…'
          : 'Refresh products from the server',
      child: InkWell(
        // Disabled while syncing to prevent repeated taps
        onTap: busy ? null : _refresh,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 44,
          padding: EdgeInsets.symmetric(
            horizontal: widget.showLabel ? 14 : 12,
          ),
          decoration: BoxDecoration(
            color: busy
                ? const Color(0xFFF3F4F6)
                : AppConstants.posGreenLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: busy
                  ? AppConstants.posBorderMedium
                  : AppConstants.posGreenBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RotationTransition(
                turns: _spin,
                child: Icon(
                  Icons.refresh_rounded,
                  size: 19,
                  color: busy
                      ? AppConstants.posTextLight
                      : AppConstants.posGreenDark,
                ),
              ),
              if (widget.showLabel) ...[
                const SizedBox(width: 9),
                Text(
                  busy ? 'Refreshing…' : 'Refresh',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: busy
                        ? AppConstants.posTextLight
                        : AppConstants.posTextDark,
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
