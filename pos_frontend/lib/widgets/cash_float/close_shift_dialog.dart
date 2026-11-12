import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_constants.dart';
import '../../models/cash_shift_model.dart';
import '../../services/cash_float_service.dart';
import '../../services/receipt_service.dart';
import '../../services/terminal_service.dart';
import '../../utils/currency.dart';
import 'register_closed_dialog.dart';

/// Modal dialog for End-of-Shift Reconciliation & Denomination Counting.
///
/// Provides:
/// - Interactive currency denomination tally (₹500, ₹200, ₹100, ₹50, etc.)
/// - Live Expected vs Actual Cash calculation
/// - Discrepancy indicator (Balanced / Over / Short)
/// - Cash drawer kick button for physical counting
/// - Final shift closure and thermal Z-Report print
class CloseShiftDialog extends StatefulWidget {
  const CloseShiftDialog({super.key});

  static const String defaultClosingRemark = 'Normal Close Sale';

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => const CloseShiftDialog(),
    );
  }

  @override
  State<CloseShiftDialog> createState() => _CloseShiftDialogState();
}

class _CloseShiftDialogState extends State<CloseShiftDialog> {
  final Map<int, TextEditingController> _denomControllers = {};
  final _manualTotalController = TextEditingController();
  final _closingNotesController = TextEditingController();

  bool _useDenominations = true;
  bool _isSubmitting = false;
  String? _error;
  CashShiftModel? _lastActiveShift;

  static const List<int> _denominations = [500, 200, 100, 50, 20, 10, 5, 2, 1];

  @override
  void initState() {
    super.initState();
    for (final d in _denominations) {
      _denomControllers[d] = TextEditingController(text: '');
    }
    // Refresh current shift figures right when opening dialog
    CashFloatService.instance.fetchCurrentShift();
  }

  @override
  void dispose() {
    for (final c in _denomControllers.values) {
      c.dispose();
    }
    _manualTotalController.dispose();
    _closingNotesController.dispose();
    super.dispose();
  }

  double get _countedFromDenominations {
    double total = 0.0;
    for (final d in _denominations) {
      final cnt = int.tryParse(_denomControllers[d]?.text.trim() ?? '') ?? 0;
      total += d * cnt;
    }
    return total;
  }

  double get _actualCash {
    if (_useDenominations) {
      return _countedFromDenominations;
    }
    return double.tryParse(_manualTotalController.text.trim()) ?? 0.0;
  }

  Map<String, int> get _denominationsMap {
    final map = <String, int>{};
    for (final d in _denominations) {
      final cnt = int.tryParse(_denomControllers[d]?.text.trim() ?? '') ?? 0;
      if (cnt > 0) map[d.toString()] = cnt;
    }
    return map;
  }

  Future<void> _kickDrawer() async {
    await ReceiptService.openCashDrawer();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cash drawer opened for counting.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _submitClose() async {
    final terminal = TerminalService.instance.current;
    if (terminal == null || !terminal.isPrimary) {
      setState(() => _error = 'Only the Primary Terminal can close a Cash Register.');
      return;
    }

    final activeShift = CashFloatService.instance.currentShift.value;
    if (activeShift == null) {
      setState(() => _error = 'No active cash shift is currently open.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    // Check uncompleted Kitchen In & Pending orders separately for Dine-In and Takeaway (Quick Sale)
    final precheck = await CashFloatService.instance.fetchUncompletedOrders();
    if (!mounted) return;

    if (precheck != null && precheck.hasUncompletedOrders) {
      setState(() => _isSubmitting = false);
      await _showUncompletedOrdersBlockingDialog(precheck);
      return;
    }

    final actual = _actualCash;
    final expected = activeShift.expectedCash;
    final discrepancy = actual - expected;
    final enteredNotes = _closingNotesController.text.trim();

    if (discrepancy.abs() > 0.01 && enteredNotes.isEmpty) {
      setState(() {
        _isSubmitting = false;
        _error = 'Please provide an explanation in closing notes for the cash variance.';
      });
      return;
    }

    final usedDefaultRemark = enteredNotes.isEmpty;
    final closingNotes = usedDefaultRemark
        ? CloseShiftDialog.defaultClosingRemark
        : enteredNotes;
    if (usedDefaultRemark) {
      _closingNotesController.text = closingNotes;
    }

    final res = await CashFloatService.instance.closeShift(
      actualCash: actual,
      denominations: _useDenominations ? _denominationsMap : null,
      closingNotes: closingNotes,
      printZReport: true,
    );

    if (!mounted) return;

    if (res['success'] == true) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      await RegisterClosedDialog.navigateToTerminalSelection(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Shift closed and reconciled successfully. Z-Report printed.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppConstants.posGreen,
        ),
      );
    } else {
      if (usedDefaultRemark) {
        _closingNotesController.clear();
      }
      setState(() => _isSubmitting = false);
      final blockedSummary = res['uncompleted_orders'];
      if (res['has_uncompleted_orders'] == true && blockedSummary is UncompletedOrdersSummary) {
        await _showUncompletedOrdersBlockingDialog(blockedSummary);
      } else {
        setState(() {
          _error = res['message']?.toString() ?? 'Failed to close shift.';
        });
      }
    }
  }

  Future<void> _showUncompletedOrdersBlockingDialog(UncompletedOrdersSummary summary) {
    String headline(String label, int count) =>
        '$label: $count ${count == 1 ? 'order' : 'orders'} not yet completed.';

    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          title: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFDC2626),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cannot Close Cash Register',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Uncompleted orders must be settled or cancelled first.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _uncompletedOrderTypeCard(
                    title: 'Dine-In',
                    headline: headline('Dine-In', summary.dineInTotal),
                    totalCount: summary.dineInTotal,
                    kitchenInCount: summary.dineInKitchenIn,
                    pendingCount: summary.dineInPending,
                    icon: Icons.restaurant_rounded,
                  ),
                  const SizedBox(height: 10),
                  _uncompletedOrderTypeCard(
                    title: 'Takeaway (Quick Sale)',
                    headline: headline('Takeaway', summary.takeawayTotal),
                    totalCount: summary.takeawayTotal,
                    kitchenInCount: summary.takeawayKitchenIn,
                    pendingCount: summary.takeawayPending,
                    icon: Icons.shopping_bag_rounded,
                  ),
                  if (summary.otherTotal > 0) ...[
                    const SizedBox(height: 10),
                    _uncompletedOrderTypeCard(
                      title: 'Other Orders',
                      headline: headline('Other', summary.otherTotal),
                      totalCount: summary.otherTotal,
                      kitchenInCount: summary.otherKitchenIn,
                      pendingCount: summary.otherPending,
                      icon: Icons.receipt_long_rounded,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Shift closing is blocked while ${summary.total} uncompleted ${summary.total == 1 ? 'order remains' : 'orders remain'}. Complete or cancel all Kitchen In and Pending orders in Dine-In or Quick Sale, then close the shift.',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            ElevatedButton.icon(
              onPressed: () => Navigator.of(ctx).pop(),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(
                'OK, Understood',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _uncompletedOrderTypeCard({
    required String title,
    required String headline,
    required int totalCount,
    required int kitchenInCount,
    required int pendingCount,
    required IconData icon,
  }) {
    final hasOrders = totalCount > 0;
    final bg = hasOrders ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5);
    final border = hasOrders ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0);
    final accent = hasOrders ? const Color(0xFFDC2626) : const Color(0xFF059669);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: border),
                      ),
                      child: Text(
                        '$totalCount',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  headline,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                if (hasOrders) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      _statusChip('Kitchen In: $kitchenInCount', accent, border),
                      _statusChip('Pending: $pendingCount', accent, border),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String label, Color textColor, Color borderColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }

  static const Color _inputFill = Color(0xFFF9FAFB);
  static const Color _inputBorder = Color(0xFFD1D5DB);

  InputDecoration _buildInputDecoration({
    String? hintText,
    TextStyle? hintStyle,
    String? prefixText,
    TextStyle? prefixStyle,
    double borderRadius = 10,
    EdgeInsetsGeometry? contentPadding,
  }) {
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: const BorderSide(color: _inputBorder, width: 1),
    );
    return InputDecoration(
      hintText: hintText,
      hintStyle: hintStyle,
      prefixText: prefixText,
      prefixStyle: prefixStyle,
      isDense: true,
      filled: true,
      fillColor: _inputFill,
      contentPadding: contentPadding,
      border: baseBorder,
      enabledBorder: baseBorder,
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        borderSide: const BorderSide(color: Color(0xFFE5E7EB), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
      ),
    );
  }

  ThemeData _dialogTheme(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppConstants.posGreen,
        selectionColor: AppConstants.posGreen.withValues(alpha: 0.22),
        selectionHandleColor: AppConstants.posGreen,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: _inputFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _inputBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _inputBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _dialogTheme(context),
      child: ValueListenableBuilder<CashShiftModel?>(
        valueListenable: CashFloatService.instance.currentShift,
        builder: (context, liveShift, _) {
          if (liveShift != null) {
            _lastActiveShift = liveShift;
          }
          final activeShift = liveShift ?? (_isSubmitting ? _lastActiveShift : null);
          if (activeShift == null) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text(
                'No Open Register',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  color: AppConstants.posTextDark,
                ),
              ),
              content: Text(
                'No cash shift is currently active to close.',
                style: GoogleFonts.inter(fontSize: 13.5, color: AppConstants.posTextMedium),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(foregroundColor: AppConstants.posGreenDark),
                  child: const Text('Close'),
                ),
              ],
            );
          }

          final expected = activeShift.expectedCash;
          final actual = _actualCash;
          final discrepancy = actual - expected;

          return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 22),
          title: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Icon(Icons.lock_clock_rounded, color: Color(0xFFD97706), size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Close Sale & Reconcile Shift',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 18, color: AppConstants.posTextDark),
                    ),
                    Text(
                      'Shift #${activeShift.shiftNumber} • Opened by ${activeShift.openedByUsername}',
                      style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _kickDrawer,
                icon: const Icon(Icons.lock_open_rounded, size: 16),
                label: Text('Open Drawer', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppConstants.posTextDark,
                  side: const BorderSide(color: AppConstants.posBorderMedium),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Expected vs Actual KPI Header Cards
                  Row(
                    children: [
                      Expanded(
                        child: _kpiCard(
                          label: 'Expected in Drawer',
                          amount: formatCurrency(expected),
                          subtitle:
                              'Float ${formatCurrency(activeShift.openingFloat)} • Sales ${formatCurrency(activeShift.totalCashSales)} • Net In/Out ${(activeShift.totalCashIn - activeShift.totalCashOut) >= 0 ? "+" : "-"}${formatCurrency((activeShift.totalCashIn - activeShift.totalCashOut).abs())}',
                          color: const Color(0xFFEFF6FF),
                          borderColor: const Color(0xFFBFDBFE),
                          textColor: const Color(0xFF1D4ED8),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpiCard(
                          label: 'Actual Counted Cash',
                          amount: formatCurrency(actual),
                          subtitle: _useDenominations ? 'Calculated from notes & coins' : 'Manually entered total',
                          color: AppConstants.posGreenLight,
                          borderColor: AppConstants.posGreenBorder,
                          textColor: AppConstants.posGreenDark,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _discrepancyKpiCard(discrepancy),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Denomination Counter Grid
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Physical Cash Count by Denomination',
                              style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _useDenominations
                                  ? 'Use – / + or enter note/coin quantity; total is calculated automatically.'
                                  : 'Enter the total physical cash counted directly.',
                              style: GoogleFonts.inter(fontSize: 11.5, color: AppConstants.posTextMedium),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _useDenominations = !_useDenominations;
                            if (!_useDenominations) {
                              _manualTotalController.text = _countedFromDenominations.toStringAsFixed(2);
                            }
                          });
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppConstants.posGreenDark,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        icon: Icon(_useDenominations ? Icons.edit_note_rounded : Icons.calculate_rounded, size: 16),
                        label: Text(
                          _useDenominations ? 'Enter Flat Total' : 'Use Denominations',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (_useDenominations) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: Column(
                        children: [
                          // 3 Column grid of denominations
                          for (int i = 0; i < _denominations.length; i += 3)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  for (int j = 0; j < 3; j++)
                                    if (i + j < _denominations.length) ...[
                                      Expanded(child: _denomRow(_denominations[i + j])),
                                      if (j < 2) const SizedBox(width: 10),
                                    ] else
                                      const Spacer(),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: _manualTotalController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      cursorColor: AppConstants.posGreen,
                      onChanged: (_) => setState(() {}),
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posGreenDark,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: _buildInputDecoration(
                        prefixText: '₹ ',
                        prefixStyle: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posGreenDark,
                        ),
                        hintText: 'Enter total physical cash counted',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: AppConstants.posTextLight,
                        ),
                        borderRadius: 12,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),

                  // Closing Notes
                  Text(
                    'Closing Notes & Handover Remarks',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _closingNotesController,
                    maxLines: 2,
                    cursorColor: AppConstants.posGreen,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppConstants.posTextDark,
                    ),
                    decoration: _buildInputDecoration(
                      hintText: discrepancy.abs() > 0.01
                          ? 'Mandatory: Explain reason for ₹${discrepancy.abs().toStringAsFixed(2)} difference...'
                          : 'Default: Normal Close Sale (leave blank to auto-set, or enter custom remarks)',
                      hintStyle: GoogleFonts.inter(color: AppConstants.posTextLight, fontSize: 12),
                      borderRadius: 10,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFFDC2626), fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
              child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium, fontWeight: FontWeight.w600)),
            ),
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submitClose,
              icon: _isSubmitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.check_circle_rounded, size: 18),
              label: Text('Save, Close & Print Z-Report', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
          );
        },
      ),
    );
  }

  Widget _kpiCard({
    required String label,
    required String amount,
    required String subtitle,
    required Color color,
    required Color borderColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: textColor)),
          const SizedBox(height: 2),
          Text(amount, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w900, color: textColor)),
          const SizedBox(height: 2),
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontSize: 10, color: AppConstants.posTextMedium)),
        ],
      ),
    );
  }

  Widget _discrepancyKpiCard(double discrepancy) {
    Color bg;
    Color border;
    Color fg;
    String label;
    IconData icon;

    if (discrepancy.abs() <= 0.01) {
      bg = const Color(0xFFECFDF5);
      border = const Color(0xFFA7F3D0);
      fg = const Color(0xFF059669);
      label = 'BALANCED';
      icon = Icons.check_circle_outline_rounded;
    } else if (discrepancy > 0.01) {
      bg = const Color(0xFFFFFBEB);
      border = const Color(0xFFFDE68A);
      fg = const Color(0xFFD97706);
      label = 'OVER (+${formatCurrency(discrepancy)})';
      icon = Icons.arrow_upward_rounded;
    } else {
      bg = const Color(0xFFFEF2F2);
      border = const Color(0xFFFCA5A5);
      fg = const Color(0xFFDC2626);
      label = 'SHORT (-${formatCurrency(discrepancy.abs())})';
      icon = Icons.arrow_downward_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 4),
              Text('Variance', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
            ],
          ),
          const SizedBox(height: 2),
          Text(label, style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w900, color: fg)),
          const SizedBox(height: 2),
          Text('Actual - Expected', style: GoogleFonts.inter(fontSize: 10, color: AppConstants.posTextMedium)),
        ],
      ),
    );
  }

  void _stepDenomination(int denom, int delta) {
    final controller = _denomControllers[denom]!;
    final current = int.tryParse(controller.text.trim()) ?? 0;
    final next = (current + delta).clamp(0, 999999);
    setState(() {
      controller.text = next == 0 ? '' : next.toString();
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
    });
  }

  Widget _denomStepperBtn({
    required Key key,
    required String tooltip,
    required IconData icon,
    required bool enabled,
    required bool isIncrement,
    required VoidCallback? onTap,
  }) {
    final Color bg;
    final Color border;
    final Color fg;

    if (!enabled) {
      bg = const Color(0xFFF3F4F6);
      border = const Color(0xFFE5E7EB);
      fg = const Color(0xFFD1D5DB);
    } else if (isIncrement) {
      bg = AppConstants.posGreenLight;
      border = AppConstants.posGreenBorder;
      fg = AppConstants.posGreenDark;
    } else {
      bg = const Color(0xFFF3F4F6);
      border = const Color(0xFFD1D5DB);
      fg = AppConstants.posTextDark;
    }

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Ink(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border),
            ),
            child: Icon(icon, size: 17, color: fg),
          ),
        ),
      ),
    );
  }

  Widget _denomRow(int denom) {
    final controller = _denomControllers[denom]!;
    final cnt = int.tryParse(controller.text.trim()) ?? 0;
    final subtotal = denom * cnt;
    final canDecrement = !_isSubmitting && cnt > 0;
    final canIncrement = !_isSubmitting;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: cnt > 0 ? AppConstants.posGreenBorder : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '₹$denom',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posGreenDark,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '= ₹$subtotal',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: cnt > 0 ? AppConstants.posGreenDark : AppConstants.posTextMedium,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _denomStepperBtn(
                key: ValueKey('denom_dec_$denom'),
                tooltip: 'Decrease ₹$denom quantity',
                icon: Icons.remove_rounded,
                enabled: canDecrement,
                isIncrement: false,
                onTap: canDecrement ? () => _stepDenomination(denom, -1) : null,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    key: ValueKey('denom_input_$denom'),
                    controller: controller,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.center,
                    textAlignVertical: TextAlignVertical.center,
                    cursorColor: AppConstants.posGreen,
                    onChanged: (_) => setState(() {}),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posTextDark,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    decoration: _buildInputDecoration(
                      hintText: '0',
                      borderRadius: 7,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                      hintStyle: GoogleFonts.inter(
                        fontSize: 13,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextLight,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _denomStepperBtn(
                key: ValueKey('denom_inc_$denom'),
                tooltip: 'Increase ₹$denom quantity',
                icon: Icons.add_rounded,
                enabled: canIncrement,
                isIncrement: true,
                onTap: canIncrement ? () => _stepDenomination(denom, 1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

