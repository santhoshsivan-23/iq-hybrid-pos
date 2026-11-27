import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/coupon_model.dart';
import '../models/tax_model.dart';
import '../services/coupon_service.dart';
import '../utils/currency.dart';
import '../utils/order_pricing.dart';

/// Displays a clear modal popup whenever a coupon cannot be applied or is
/// invalidated by cart / discount edits.
Future<void> showCouponValidationPopup(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
      contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
      actionsPadding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppConstants.posRedLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: const Icon(
              Icons.error_outline_rounded,
              color: AppConstants.posRed,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppConstants.posTextDark,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFFECACA)),
          ),
          child: Text(
            message,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: AppConstants.posTextDark,
              height: 1.45,
            ),
          ),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.posRed,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            'OK',
            style: GoogleFonts.inter(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// Opens the Apply / Change Coupon popup allowing the cashier to pick an active
/// coupon from the list, manually enter a coupon code, or remove an applied one.
Future<CouponModel?> showApplyCouponDialog(
  BuildContext context, {
  required double subtotal,
  required int totalQuantity,
  required String normalDiscountType,
  required double normalDiscountValue,
  required double normalDiscountAmount,
  required double taxPercentage,
  TaxGroupModel? taxGroup,
  List<OrderPricingItem>? items,
  CouponModel? currentlyAppliedCoupon,
  VoidCallback? onRemoveCoupon,
}) {
  return showDialog<CouponModel>(
    context: context,
    builder: (_) => ApplyCouponDialog(
      subtotal: subtotal,
      totalQuantity: totalQuantity,
      normalDiscountType: normalDiscountType,
      normalDiscountValue: normalDiscountValue,
      normalDiscountAmount: normalDiscountAmount,
      taxPercentage: taxPercentage,
      taxGroup: taxGroup,
      items: items,
      currentlyAppliedCoupon: currentlyAppliedCoupon,
      onRemoveCoupon: onRemoveCoupon,
    ),
  );
}

class ApplyCouponDialog extends StatefulWidget {
  final double subtotal;
  final int totalQuantity;
  final String normalDiscountType;
  final double normalDiscountValue;
  final double normalDiscountAmount;
  final double taxPercentage;
  final TaxGroupModel? taxGroup;
  final List<OrderPricingItem>? items;
  final CouponModel? currentlyAppliedCoupon;
  final VoidCallback? onRemoveCoupon;

  const ApplyCouponDialog({
    super.key,
    required this.subtotal,
    required this.totalQuantity,
    required this.normalDiscountType,
    required this.normalDiscountValue,
    required this.normalDiscountAmount,
    required this.taxPercentage,
    this.taxGroup,
    this.items,
    this.currentlyAppliedCoupon,
    this.onRemoveCoupon,
  });

  @override
  State<ApplyCouponDialog> createState() => _ApplyCouponDialogState();
}

class _ApplyCouponDialogState extends State<ApplyCouponDialog> {
  final TextEditingController _codeCtrl = TextEditingController();

  bool _isLoadingList = true;
  bool _isApplying = false;
  String? _loadError;
  List<CouponModel> _availableCoupons = [];

  double get _remainingEligible =>
      OrderPricing.round2((widget.subtotal - widget.normalDiscountAmount)
          .clamp(0.0, double.infinity));

  @override
  void initState() {
    super.initState();
    _loadCoupons();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCoupons() async {
    setState(() {
      _isLoadingList = true;
      _loadError = null;
    });
    final res = await CouponService.instance.fetchAvailableCoupons();
    if (!mounted) return;
    setState(() {
      _isLoadingList = false;
      if (res.success) {
        _availableCoupons = res.coupons;
      } else {
        _loadError = res.message ?? 'Could not load available coupons.';
      }
    });
  }

  Future<void> _attemptApply({
    CouponModel? selectedCoupon,
    String? manualCode,
  }) async {
    if (_isApplying) return;

    final normalizedManual = manualCode != null
        ? CouponModel.normalizeCouponCode(manualCode)
        : '';

    if (selectedCoupon == null && normalizedManual.isEmpty) {
      await showCouponValidationPopup(
        context,
        title: 'Coupon Code Required',
        message: 'Please enter a coupon code or select an available coupon.',
      );
      return;
    }

    if (selectedCoupon != null && _isSameCoupon(selectedCoupon)) {
      return;
    }

    if (selectedCoupon == null &&
        widget.currentlyAppliedCoupon != null &&
        CouponModel.normalizeCouponCode(
              widget.currentlyAppliedCoupon!.couponCode,
            ) ==
            normalizedManual &&
        normalizedManual.isNotEmpty) {
      await showCouponValidationPopup(
        context,
        title: 'Coupon Already Applied',
        message:
            'Coupon "${widget.currentlyAppliedCoupon!.couponName}" (${widget.currentlyAppliedCoupon!.couponCode}) is already applied to this cart.',
      );
      return;
    }

    // Check if manual entry matches an available loaded coupon so we can give
    // immediate local feedback before hitting the server.
    CouponModel? localCandidate = selectedCoupon;
    if (localCandidate == null && normalizedManual.isNotEmpty) {
      for (final c in _availableCoupons) {
        if (CouponModel.normalizeCouponCode(c.couponCode) ==
            normalizedManual) {
          localCandidate = c;
          break;
        }
      }
    }

    if (localCandidate != null) {
      final localCheck = OrderPricing.validateCouponLocally(
        coupon: localCandidate,
        enteredCode: selectedCoupon == null ? normalizedManual : null,
        subtotal: widget.subtotal,
        totalQuantity: widget.totalQuantity,
        normalDiscountType: widget.normalDiscountType,
        normalDiscountValue: widget.normalDiscountValue,
        normalDiscountAmountOverride: widget.normalDiscountAmount,
        taxPercentage: widget.taxPercentage,
        taxGroup: widget.taxGroup,
        items: widget.items,
      );
      if (!localCheck.ok) {
        await showCouponValidationPopup(
          context,
          title: localCheck.title,
          message: localCheck.message,
        );
        return;
      }
    }

    setState(() => _isApplying = true);
    final serverRes = await CouponService.instance.validateCoupon(
      couponCode: selectedCoupon?.couponCode ?? normalizedManual,
      couponId: selectedCoupon?.id,
      subtotal: widget.subtotal,
      totalQuantity: widget.totalQuantity,
      normalDiscountType: widget.normalDiscountType,
      normalDiscountValue: widget.normalDiscountValue,
      normalDiscountAmount: widget.normalDiscountAmount,
      taxPercentage: widget.taxPercentage,
      taxGroup: widget.taxGroup,
      items: widget.items,
    );
    if (!mounted) return;
    setState(() => _isApplying = false);

    if (serverRes.ok && serverRes.coupon != null) {
      Navigator.of(context).pop(serverRes.coupon);
    } else {
      await showCouponValidationPopup(
        context,
        title: serverRes.title,
        message: serverRes.message,
      );
    }
  }

  bool _isSameCoupon(CouponModel coupon) {
    final applied = widget.currentlyAppliedCoupon;
    if (applied == null) return false;
    if (applied.id > 0 && coupon.id > 0 && applied.id == coupon.id) {
      return true;
    }
    final appliedCode = CouponModel.normalizeCouponCode(applied.couponCode);
    final candidateCode = CouponModel.normalizeCouponCode(coupon.couponCode);
    return appliedCode.isNotEmpty && appliedCode == candidateCode;
  }

  void _handleRemoveCurrentCoupon() {
    if (_isApplying) return;
    widget.onRemoveCoupon?.call();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final applied = widget.currentlyAppliedCoupon;
    final hasApplied = applied != null;

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 660,
          maxHeight: hasApplied ? 670 : 620,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompactHeight = constraints.maxHeight < 500;
            final listSection = isCompactHeight
                ? SizedBox(height: 200, child: _buildCouponsBody())
                : Expanded(child: _buildCouponsBody());

            final content = Column(
              mainAxisSize:
                  isCompactHeight ? MainAxisSize.min : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppConstants.posGreenLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.confirmation_number_outlined,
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
                            hasApplied ? 'Change Coupon' : 'Apply Coupon',
                            style: GoogleFonts.inter(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.posTextDark,
                            ),
                          ),
                          Text(
                            hasApplied
                                ? 'Select a different coupon, enter a new code, or remove the active coupon'
                                : 'Select an available coupon or enter a coupon code below',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: AppConstants.posTextMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _isApplying
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppConstants.posTextLight,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Cart Eligibility Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _metricPill(
                        'Cart Subtotal',
                        formatCurrency(widget.subtotal),
                        AppConstants.posTextDark,
                      ),
                      _metricPill(
                        'Items',
                        '${widget.totalQuantity}',
                        AppConstants.posTextDark,
                      ),
                      if (widget.normalDiscountAmount > 0)
                        _metricPill(
                          'Normal Discount',
                          '-${formatCurrency(widget.normalDiscountAmount)}',
                          AppConstants.posRed,
                        ),
                      _metricPill(
                        'Remaining Eligible',
                        formatCurrency(_remainingEligible),
                        AppConstants.posGreenDark,
                      ),
                    ],
                  ),
                ),

                if (hasApplied) ...[
                  const SizedBox(height: 10),
                  _buildCurrentlyAppliedBanner(applied),
                ],
                const SizedBox(height: 14),

                // Manual Code Entry
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        enabled: !_isApplying,
                        cursorColor: AppConstants.posGreen,
                        onSubmitted: (val) => _attemptApply(manualCode: val),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: AppConstants.posTextDark,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Enter coupon code (e.g., DIWALI20)',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: AppConstants.posTextLight,
                            letterSpacing: 0,
                          ),
                          prefixIcon: const Icon(
                            Icons.qr_code_2_rounded,
                            color: AppConstants.posTextMedium,
                            size: 20,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF9FAFB),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide:
                                const BorderSide(color: Color(0xFFE5E7EB)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide:
                                const BorderSide(color: Color(0xFFE5E7EB)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: AppConstants.posGreen,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        onPressed: _isApplying
                            ? null
                            : () => _attemptApply(manualCode: _codeCtrl.text),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.posGreen,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              AppConstants.posGreen.withValues(alpha: 0.6),
                          disabledForegroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: _isApplying
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'Apply Code',
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Available Coupons Header
                Row(
                  children: [
                    Text(
                      'Available Coupons (${_availableCoupons.length})',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _isLoadingList ? null : _loadCoupons,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        'Refresh',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppConstants.posGreenDark,
                        disabledForegroundColor: AppConstants.posTextLight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Available Coupons List
                listSection,

                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isApplying
                        ? null
                        : () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppConstants.posTextMedium,
                    ),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                  ),
                ),
              ],
            );

            return Padding(
              padding: const EdgeInsets.all(20),
              child: isCompactHeight
                  ? SingleChildScrollView(child: content)
                  : content,
            );
          },
        ),
      ),
    );
  }

  Widget _buildCurrentlyAppliedBanner(CouponModel applied) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppConstants.posGreenLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.posGreenBorder),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 18,
            color: AppConstants.posGreenDark,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Currently Applied: ${applied.couponName} (${applied.couponCode})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posGreenDark,
                  ),
                ),
                Text(
                  '${applied.formattedDiscountValue} OFF • ${applied.gstTimingShortLabel}',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.posTextMedium,
                  ),
                ),
              ],
            ),
          ),
          if (widget.onRemoveCoupon != null) ...[
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: _isApplying ? null : _handleRemoveCurrentCoupon,
              icon: const Icon(Icons.close_rounded, size: 15),
              label: Text(
                'Remove',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppConstants.posRed,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metricPill(String label, String value, Color valueColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: GoogleFonts.inter(
            fontSize: 12,
            color: AppConstants.posTextMedium,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: valueColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildCouponsBody() {
    if (_isLoadingList) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.posGreen),
      );
    }

    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: AppConstants.posRed,
              size: 36,
            ),
            const SizedBox(height: 8),
            Text(
              _loadError!,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.posTextMedium,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _loadCoupons,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppConstants.posGreenDark,
                side: const BorderSide(color: AppConstants.posGreen),
              ),
            ),
          ],
        ),
      );
    }

    if (_availableCoupons.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.confirmation_number_outlined,
              size: 40,
              color: AppConstants.posTextLight,
            ),
            const SizedBox(height: 8),
            Text(
              'No coupons available right now',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppConstants.posTextMedium,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'You can still enter a valid coupon code above.',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: AppConstants.posTextLight,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: _availableCoupons.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, index) => _buildCouponCard(_availableCoupons[index]),
    );
  }

  Widget _buildCouponCard(CouponModel coupon) {
    final isCurrentlyApplied = _isSameCoupon(coupon);

    final localCheck = OrderPricing.validateCouponLocally(
      coupon: coupon,
      subtotal: widget.subtotal,
      totalQuantity: widget.totalQuantity,
      normalDiscountType: widget.normalDiscountType,
      normalDiscountValue: widget.normalDiscountValue,
      normalDiscountAmountOverride: widget.normalDiscountAmount,
      taxPercentage: widget.taxPercentage,
      taxGroup: widget.taxGroup,
      items: widget.items,
    );

    final Color typeBg;
    final Color typeFg;
    switch (coupon.couponType) {
      case 'Voucher':
        typeBg = const Color(0xFFF3E8FF);
        typeFg = const Color(0xFF7C3AED);
        break;
      case 'Promo Code':
        typeBg = const Color(0xFFFFF7ED);
        typeFg = const Color(0xFFD97706);
        break;
      default:
        typeBg = const Color(0xFFEFF6FF);
        typeFg = const Color(0xFF2563EB);
        break;
    }

    return Material(
      color: isCurrentlyApplied ? AppConstants.posGreenLight : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: (_isApplying || isCurrentlyApplied)
            ? null
            : () => _attemptApply(selectedCoupon: coupon),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isCurrentlyApplied
                  ? AppConstants.posGreen
                  : const Color(0xFFE5E7EB),
              width: isCurrentlyApplied ? 1.5 : 1.0,
            ),
          ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name + Code + Type badge
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        coupon.couponName,
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFD1D5DB)),
                        ),
                        child: Text(
                          coupon.couponCode,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: typeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${coupon.couponType} • ${coupon.gstTimingShortLabel}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: typeFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Discount & conditions
                  Wrap(
                    spacing: 12,
                    runSpacing: 3,
                    children: [
                      Text(
                        'Value: ${coupon.formattedDiscountValue} OFF',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posGreenDark,
                        ),
                      ),
                      Text(
                        'Min Purchase: ${formatCurrency(coupon.minPurchaseAmount)}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      Text(
                        'Min Qty: ${coupon.minQuantity}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      Text(
                        'Left: ${coupon.remainingQuantity}/${coupon.totalQuantity}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),

                  // Validity
                  Text(
                    'Valid: ${coupon.validityPeriodSummary}',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: AppConstants.posTextLight,
                    ),
                  ),

                  if (!localCheck.ok) ...[
                    const SizedBox(height: 4),
                    Text(
                      localCheck.isExceedsRemainingDiscount
                          ? 'Exceeds remaining eligible amount (${formatCurrency(_remainingEligible)})'
                          : localCheck.title,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posRed,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (isCurrentlyApplied)
              ElevatedButton.icon(
                onPressed: null,
                icon: const Icon(Icons.check_circle_rounded, size: 15),
                label: Text(
                  'Applied',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  disabledBackgroundColor: AppConstants.posGreenDark,
                  disabledForegroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              )
            else
              ElevatedButton(
                onPressed: _isApplying
                    ? null
                    : () => _attemptApply(selectedCoupon: coupon),
                style: ElevatedButton.styleFrom(
                  backgroundColor: localCheck.ok
                      ? AppConstants.posGreen
                      : const Color(0xFFF3F4F6),
                  foregroundColor:
                      localCheck.ok ? Colors.white : AppConstants.posTextDark,
                  disabledBackgroundColor: const Color(0xFFE5E7EB),
                  disabledForegroundColor: AppConstants.posTextLight,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                child: Text(
                  'Apply',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}
