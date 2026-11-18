import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/settings_service.dart';
import '../utils/currency.dart';

/// Opens a modal dialog requiring the operator to select a POS payment type
/// before completing an order.
///
/// Payment options are read from local [SharedPreferences] populated by the
/// Sync Settings API (no repeated `/api/payment-methods` API calls during order
/// completion), fetching from the Admin Panel (`GET /api/payment-methods?enabled_only=true&channel=pos`)
/// only when no synced payment types are present locally yet or when explicitly
/// refreshed. Returns the canonical payment method name, or `null` if cancelled.
Future<String?> showPaymentMethodSelectionDialog(
  BuildContext context, {
  String? orderNumber,
  String? subtitle,
  double? grandTotal,
  int? customerId,
  String? customerName,
  double? customerCredits,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PaymentMethodSelectionDialog(
      orderNumber: orderNumber,
      subtitle: subtitle,
      grandTotal: grandTotal,
      customerId: customerId,
      customerName: customerName,
      customerCredits: customerCredits,
    ),
  );
}

IconData iconForPaymentMethod({String? code, String? name}) {
  final haystack = '${code ?? ''} ${name ?? ''}'.trim().toLowerCase();
  if (haystack.contains('credit balance') || haystack == 'credits' || haystack == 'credit') {
    return Icons.account_balance_wallet_rounded;
  }
  if (haystack.contains('cash')) return Icons.payments_rounded;
  if (haystack.contains('card') ||
      haystack.contains('credit card') ||
      haystack.contains('debit')) {
    return Icons.credit_card_rounded;
  }
  if (haystack.contains('upi') ||
      haystack.contains('qr') ||
      haystack.contains('gpay') ||
      haystack.contains('phonepe') ||
      haystack.contains('paytm')) {
    return Icons.qr_code_2_rounded;
  }
  if (haystack.contains('wallet')) return Icons.account_balance_wallet_rounded;
  if (haystack.contains('bank') ||
      haystack.contains('net') ||
      haystack.contains('transfer')) {
    return Icons.account_balance_rounded;
  }
  if (haystack.contains('counter')) return Icons.point_of_sale_rounded;
  return Icons.payment_rounded;
}

class PaymentMethodSelectionDialog extends StatefulWidget {
  final String? orderNumber;
  final String? subtitle;
  final double? grandTotal;
  final int? customerId;
  final String? customerName;
  final double? customerCredits;

  const PaymentMethodSelectionDialog({
    super.key,
    this.orderNumber,
    this.subtitle,
    this.grandTotal,
    this.customerId,
    this.customerName,
    this.customerCredits,
  });

  @override
  State<PaymentMethodSelectionDialog> createState() =>
      _PaymentMethodSelectionDialogState();
}

class _PaymentMethodSelectionDialogState
    extends State<PaymentMethodSelectionDialog> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _methods = const [];
  String? _selectedName;

  @override
  void initState() {
    super.initState();
    _loadPosPaymentMethods();
  }

  static bool _isCreditsMethod(Map<String, dynamic> method) {
    final code = method['code']?.toString().toLowerCase().trim() ?? '';
    final name = method['name']?.toString().toLowerCase().trim() ?? '';
    return code == 'credits' || name == 'credits' || name == 'credit balance';
  }

  void _applyMethods(List<Map<String, dynamic>> list) {
    final processed = List<Map<String, dynamic>>.from(list);
    if (widget.customerId != null) {
      final exists = processed.any(_isCreditsMethod);
      if (!exists) {
        processed.insert(0, {
          'id': -999,
          'name': 'Credits',
          'code': 'credits',
          'channel': 'POS',
        });
      }
    } else {
      processed.removeWhere(_isCreditsMethod);
    }

    String? defaultSelection = _selectedName;
    if (widget.customerId != null) {
      final creditsItem = processed.firstWhere(
        _isCreditsMethod,
        orElse: () => const {},
      );
      if (creditsItem.isNotEmpty) {
        defaultSelection = creditsItem['name']?.toString() ?? 'Credits';
      }
    }
    if (defaultSelection == null ||
        !processed.any((m) => m['name']?.toString() == defaultSelection)) {
      defaultSelection =
          processed.isNotEmpty ? processed.first['name']?.toString() : null;
    }

    setState(() {
      _methods = processed;
      _selectedName = defaultSelection;
      _isLoading = false;
    });
  }

  Future<void> _loadPosPaymentMethods({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (!forceRefresh &&
        await SettingsService.instance.hasSyncedPaymentMethods(posOnly: true)) {
      final list = await SettingsService.instance.getLocalPaymentMethods(
        enabledOnly: true,
        channel: 'pos',
      );
      if (!mounted) return;
      _applyMethods(list);
      return;
    }

    final res = await SettingsService.instance.fetchPaymentMethodsWithStatus(
      enabledOnly: true,
      channel: 'pos',
    );
    if (!mounted) return;

    if (res['success'] == true) {
      final list = List<Map<String, dynamic>>.from(
        res['payment_methods'] as List<dynamic>? ?? const [],
      );
      await SettingsService.instance.saveSyncedPosPaymentMethods(list);
      if (!mounted) return;
      _applyMethods(list);
    } else {
      setState(() {
        _methods = const [];
        _selectedName = null;
        _isLoading = false;
        _errorMessage = res['message']?.toString() ??
            'Failed to load payment types from Admin Panel.';
      });
    }
  }

  bool get _isCreditsSelected {
    if (_selectedName == null) return false;
    final match = _methods.firstWhere(
      (m) => m['name']?.toString() == _selectedName,
      orElse: () => const {},
    );
    return match.isNotEmpty && _isCreditsMethod(match);
  }

  bool get _hasInsufficientCredits {
    if (!_isCreditsSelected) return false;
    final avail = widget.customerCredits ?? 0.0;
    final needed = widget.grandTotal ?? 0.0;
    return avail < needed;
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = !_isLoading &&
        _errorMessage == null &&
        _methods.isNotEmpty &&
        _selectedName != null &&
        !_hasInsufficientCredits;

    final metaParts = <String>[
      if (widget.orderNumber != null && widget.orderNumber!.trim().isNotEmpty)
        '#${widget.orderNumber!.trim()}',
      if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty)
        widget.subtitle!.trim(),
      if (widget.customerName != null && widget.customerName!.trim().isNotEmpty)
        widget.customerName!.trim(),
    ];

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 580),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                border: Border(bottom: BorderSide(color: AppConstants.posBorder)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.payments_rounded,
                      color: AppConstants.posGreen,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Select Payment Type',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                        if (metaParts.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            metaParts.join('  •  '),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppConstants.posTextMedium,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.grandTotal != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppConstants.posGreenLight,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppConstants.posGreenBorder),
                      ),
                      child: Text(
                        formatCurrency(widget.grandTotal!),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posGreenDark,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: _buildBody(),
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppConstants.posBorder)),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, null),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(
                        color: AppConstants.posTextMedium,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: canConfirm
                        ? () => Navigator.pop(context, _selectedName)
                        : null,
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      'Confirm & Complete',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.posGreen,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFE2E8F0),
                      disabledForegroundColor: const Color(0xFF94A3B8),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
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

  Widget _buildBody() {
    if (_isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppConstants.posGreen),
            const SizedBox(height: 14),
            Text(
              'Loading configured POS payment types…',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.posTextMedium,
              ),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Column(
          children: [
            const Icon(Icons.wifi_off_rounded,
                color: Color(0xFFDC2626), size: 28),
            const SizedBox(height: 10),
            Text(
              'Could Not Load Payment Types',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF991B1B),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFFB91C1C),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _loadPosPaymentMethods(forceRefresh: true),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_methods.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Column(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: Color(0xFFD97706), size: 30),
            const SizedBox(height: 10),
            Text(
              'No POS Payment Types Configured',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF92400E),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'No enabled payment types are assigned to POS in Admin Panel → Payment Configuration. Please enable a POS or Both payment type first.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF78350F),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _loadPosPaymentMethods(forceRefresh: true),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Refresh'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Choose how the customer paid for this order:',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppConstants.posTextMedium,
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _methods.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _buildMethodTile(_methods[i]),
        ],
        if (_hasInsufficientCredits) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFDC2626),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Insufficient Credits',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF991B1B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Customer has ${formatCurrency(widget.customerCredits ?? 0.0)}, but order payable total is ${formatCurrency(widget.grandTotal ?? 0.0)}. Payment with credits cannot proceed until credits are topped up.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFFB91C1C),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMethodTile(Map<String, dynamic> method) {
    final name = method['name']?.toString().trim() ?? '';
    final code = method['code']?.toString().trim() ?? '';
    final isSelected = _selectedName == name;
    final isCredits = _isCreditsMethod(method);
    final availableCredits = widget.customerCredits ?? 0.0;
    final total = widget.grandTotal ?? 0.0;
    final isCreditsInsufficient = isCredits && availableCredits < total;

    return InkWell(
      onTap: () => setState(() => _selectedName = name),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? (isCreditsInsufficient
                  ? const Color(0xFFFEF2F2)
                  : AppConstants.posGreenLight)
              : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? (isCreditsInsufficient
                    ? const Color(0xFFEF4444)
                    : AppConstants.posGreen)
                : const Color(0xFFE2E8F0),
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isSelected
                    ? (isCreditsInsufficient
                        ? const Color(0xFFFEE2E2)
                        : AppConstants.posGreen.withValues(alpha: 0.16))
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                iconForPaymentMethod(code: code, name: name),
                size: 20,
                color: isSelected
                    ? (isCreditsInsufficient
                        ? const Color(0xFFDC2626)
                        : AppConstants.posGreenDark)
                    : const Color(0xFF475569),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        name,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? (isCreditsInsufficient
                                  ? const Color(0xFF991B1B)
                                  : AppConstants.posGreenDark)
                              : AppConstants.posTextDark,
                        ),
                      ),
                      if (isCredits && isCreditsInsufficient) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Text(
                            'Insufficient',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (isCredits) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Available: ${formatCurrency(availableCredits)}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isCreditsInsufficient
                            ? const Color(0xFFDC2626)
                            : AppConstants.posTextMedium,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? (isCreditsInsufficient
                      ? const Color(0xFFDC2626)
                      : AppConstants.posGreen)
                  : const Color(0xFFCBD5E1),
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}
