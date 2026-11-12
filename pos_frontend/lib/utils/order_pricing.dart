import 'dart:math' as math;

import '../constants/app_constants.dart';
import '../models/coupon_model.dart';
import '../utils/currency.dart';

/// Complete order financial summary supporting:
/// - Normal manual discount (always Before GST)
/// - `Discount` coupon (`before_gst` -> deducted before GST)
/// - `Voucher` / `Promo Code` coupon (`after_gst` -> deducted after GST)
class OrderPricingBreakdown {
  final double subtotal;
  final double normalDiscountAmount;
  final double remainingEligibleAmount;
  final double couponDiscountAmount;
  final String? deductionMode; // 'before_gst' | 'after_gst' | null
  final double taxableSubtotal;
  final double taxPercentage;
  final double taxAmount;
  final double totalIncludingGst;
  final double grandTotal;

  const OrderPricingBreakdown({
    required this.subtotal,
    required this.normalDiscountAmount,
    required this.remainingEligibleAmount,
    required this.couponDiscountAmount,
    required this.deductionMode,
    required this.taxableSubtotal,
    required this.taxPercentage,
    required this.taxAmount,
    required this.totalIncludingGst,
    required this.grandTotal,
  });

  bool get isBeforeGst => deductionMode == 'before_gst';
  bool get isAfterGst => deductionMode == 'after_gst';
  bool get hasCoupon => deductionMode != null && couponDiscountAmount > 0;

  factory OrderPricingBreakdown.fromJson(Map<String, dynamic> json) {
    return OrderPricingBreakdown(
      subtotal: AppConstants.parseDouble(json['subtotal']),
      normalDiscountAmount:
          AppConstants.parseDouble(json['normal_discount_amount']),
      remainingEligibleAmount:
          AppConstants.parseDouble(json['remaining_eligible_amount']),
      couponDiscountAmount:
          AppConstants.parseDouble(json['coupon_discount_amount']),
      deductionMode: json['deduction_mode']?.toString(),
      taxableSubtotal: AppConstants.parseDouble(json['taxable_subtotal']),
      taxPercentage: AppConstants.parseDouble(json['tax_percentage']),
      taxAmount: AppConstants.parseDouble(json['tax_amount']),
      totalIncludingGst: AppConstants.parseDouble(json['total_including_gst']),
      grandTotal: AppConstants.parseDouble(json['grand_total']),
    );
  }
}

/// Structured result of validating a coupon locally or against the server.
class CouponValidationResult {
  final bool ok;
  final String? errorCode;
  final String title;
  final String message;
  final CouponModel? coupon;
  final OrderPricingBreakdown? pricing;
  final double? remainingEligibleAmount;
  final double? existingDiscountAmount;
  final double? couponDiscountAmount;

  const CouponValidationResult({
    required this.ok,
    this.errorCode,
    required this.title,
    required this.message,
    this.coupon,
    this.pricing,
    this.remainingEligibleAmount,
    this.existingDiscountAmount,
    this.couponDiscountAmount,
  });

  bool get isExceedsRemainingDiscount =>
      errorCode == 'EXCEEDS_REMAINING_AFTER_DISCOUNT';
}

/// Pure pricing & eligibility utilities matching `pos_backend/utils/couponValidator.js`.
class OrderPricing {
  OrderPricing._();

  static const String exceededDiscountTitle = 'Unable to Apply Coupon';
  static const String exceededDiscountMessage =
      'The coupon discount exceeds the remaining eligible amount after the existing discount.\n\nPlease reduce the normal discount or select another coupon.';

  static double round2(double value) {
    if (!value.isFinite) return 0.0;
    final adjusted = value + (value >= 0 ? 1e-9 : -1e-9);
    final r = (adjusted * 100.0).roundToDouble() / 100.0;
    return r == 0.0 ? 0.0 : r;
  }

  static double computeNormalDiscount({
    required double subtotal,
    required String discountType,
    required double discountValue,
  }) {
    final s = round2(math.max(0.0, subtotal));
    final val = math.max(0.0, discountValue);
    if (discountType == 'fixed') {
      return round2(math.min(s, val));
    }
    if (discountType == 'percentage') {
      return round2(math.min(s, s * (val / 100.0)));
    }
    return 0.0;
  }

  /// Raw coupon discount derived from the cart subtotal.
  ///
  /// Intentionally NOT clamped to [remainingEligibleAmount], so exceeding
  /// combined discounts are rejected explicitly rather than silently capped.
  static double computeCouponDiscountAmount({
    required double subtotal,
    required CouponModel? coupon,
  }) {
    if (coupon == null) return 0.0;
    final s = round2(math.max(0.0, subtotal));
    final val = math.max(0.0, coupon.discountValue);
    if (coupon.isFixed) {
      return round2(val);
    }
    if (coupon.isPercentage) {
      return round2(s * (val / 100.0));
    }
    return 0.0;
  }

  static OrderPricingBreakdown computeTotals({
    required double subtotal,
    String normalDiscountType = 'none',
    double normalDiscountValue = 0.0,
    double? normalDiscountAmountOverride,
    double taxPercentage = 5.0,
    CouponModel? coupon,
  }) {
    final s = round2(math.max(0.0, subtotal));
    final dNorm = normalDiscountAmountOverride != null
        ? round2(math.min(s, math.max(0.0, normalDiscountAmountOverride)))
        : computeNormalDiscount(
            subtotal: s,
            discountType: normalDiscountType,
            discountValue: normalDiscountValue,
          );
    final remainingEligible = round2(math.max(0.0, s - dNorm));
    final tPct = round2(math.max(0.0, taxPercentage));

    if (coupon == null) {
      final taxableSubtotal = remainingEligible;
      final taxAmount = round2(taxableSubtotal * (tPct / 100.0));
      final totalIncludingGst = round2(taxableSubtotal + taxAmount);
      return OrderPricingBreakdown(
        subtotal: s,
        normalDiscountAmount: dNorm,
        remainingEligibleAmount: remainingEligible,
        couponDiscountAmount: 0.0,
        deductionMode: null,
        taxableSubtotal: taxableSubtotal,
        taxPercentage: tPct,
        taxAmount: taxAmount,
        totalIncludingGst: totalIncludingGst,
        grandTotal: totalIncludingGst,
      );
    }

    final mode = coupon.deductionMode;
    final dCoupon = computeCouponDiscountAmount(subtotal: s, coupon: coupon);

    if (mode == 'before_gst') {
      final taxableSubtotal = round2(math.max(0.0, s - dNorm - dCoupon));
      final taxAmount = round2(taxableSubtotal * (tPct / 100.0));
      final totalIncludingGst = round2(taxableSubtotal + taxAmount);
      return OrderPricingBreakdown(
        subtotal: s,
        normalDiscountAmount: dNorm,
        remainingEligibleAmount: remainingEligible,
        couponDiscountAmount: dCoupon,
        deductionMode: mode,
        taxableSubtotal: taxableSubtotal,
        taxPercentage: tPct,
        taxAmount: taxAmount,
        totalIncludingGst: totalIncludingGst,
        grandTotal: totalIncludingGst,
      );
    }

    // 'after_gst': Voucher / Promo Code -> calculate GST after normal discount,
    // then deduct the coupon amount from Total Including GST.
    final taxableSubtotal = remainingEligible;
    final taxAmount = round2(taxableSubtotal * (tPct / 100.0));
    final totalIncludingGst = round2(taxableSubtotal + taxAmount);
    final grandTotal = round2(math.max(0.0, totalIncludingGst - dCoupon));
    return OrderPricingBreakdown(
      subtotal: s,
      normalDiscountAmount: dNorm,
      remainingEligibleAmount: remainingEligible,
      couponDiscountAmount: dCoupon,
      deductionMode: mode,
      taxableSubtotal: taxableSubtotal,
      taxPercentage: tPct,
      taxAmount: taxAmount,
      totalIncludingGst: totalIncludingGst,
      grandTotal: grandTotal,
    );
  }

  static _ParsedTime? _parseTimeToSeconds(String raw) {
    final str = raw.trim();
    if (str.isEmpty) return null;
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(str);
    if (match == null) return null;
    final hh = int.parse(match.group(1)!);
    final mm = int.parse(match.group(2)!);
    final ss = match.group(3) != null ? int.parse(match.group(3)!) : 0;
    if (hh < 0 || hh > 23 || mm < 0 || mm > 59 || ss < 0 || ss > 59) {
      return null;
    }
    return _ParsedTime(
      seconds: hh * 3600 + mm * 60 + ss,
      hm: '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}',
    );
  }

  static String _formatYmd(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  /// Validates all 8 coupon conditions and combined normal-discount cap locally
  /// for instant feedback, mirroring backend `evaluateCouponEligibility`.
  static CouponValidationResult validateCouponLocally({
    required CouponModel coupon,
    String? enteredCode,
    required double subtotal,
    required int totalQuantity,
    String normalDiscountType = 'none',
    double normalDiscountValue = 0.0,
    double? normalDiscountAmountOverride,
    double taxPercentage = 5.0,
    DateTime? now,
  }) {
    // Check 7: Code match (when manually typed)
    if (enteredCode != null) {
      final cleanEntered = CouponModel.normalizeCouponCode(enteredCode);
      final cleanConfig = CouponModel.normalizeCouponCode(coupon.couponCode);
      if (cleanEntered.isEmpty || cleanEntered != cleanConfig) {
        return const CouponValidationResult(
          ok: false,
          errorCode: 'COUPON_CODE_MISMATCH',
          title: 'Invalid Coupon Code',
          message: 'Entered coupon code does not match the configured coupon code.',
        );
      }
    }

    // Check 1 & 8: Status Active
    if (!coupon.isActive) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'COUPON_INACTIVE',
        title: 'Coupon Unavailable',
        message: 'Coupon "${coupon.couponName}" is currently inactive or disabled.',
      );
    }

    final current = now ?? DateTime.now();
    final todayYmd = _formatYmd(current);

    // Check 2 & 8: Date window
    if (coupon.startDate.isNotEmpty &&
        todayYmd.compareTo(coupon.startDate) < 0) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'COUPON_NOT_STARTED',
        title: 'Coupon Not Active Yet',
        message:
            'Coupon "${coupon.couponName}" becomes active on ${coupon.startDate}.',
      );
    }
    if (coupon.endDate.isNotEmpty && todayYmd.compareTo(coupon.endDate) > 0) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'COUPON_EXPIRED',
        title: 'Coupon Expired',
        message: 'Coupon "${coupon.couponName}" expired on ${coupon.endDate}.',
      );
    }

    // Check 3: Daily time window
    final startParsed = _parseTimeToSeconds(coupon.startTime);
    final endParsed = _parseTimeToSeconds(coupon.endTime);
    if (startParsed != null && endParsed != null) {
      final nowSecs =
          current.hour * 3600 + current.minute * 60 + current.second;
      final inWindow = startParsed.seconds <= endParsed.seconds
          ? (nowSecs >= startParsed.seconds && nowSecs <= endParsed.seconds)
          : (nowSecs >= startParsed.seconds || nowSecs <= endParsed.seconds);
      if (!inWindow) {
        return CouponValidationResult(
          ok: false,
          errorCode: 'COUPON_TIME_INVALID',
          title: 'Coupon Outside Valid Hours',
          message:
              'Coupon "${coupon.couponName}" is valid only between ${startParsed.hm} and ${endParsed.hm}.',
        );
      }
    }

    // Check 6: Remaining quantity available
    if (coupon.remainingQuantity <= 0) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'COUPON_OUT_OF_STOCK',
        title: 'Coupon Limit Reached',
        message:
            'Coupon "${coupon.couponName}" has no remaining redemptions available.',
      );
    }

    // Check 4: Minimum purchase amount
    final s = round2(math.max(0.0, subtotal));
    final minPurchase = round2(math.max(0.0, coupon.minPurchaseAmount));
    if (s < minPurchase) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'MIN_PURCHASE_NOT_MET',
        title: 'Minimum Purchase Required',
        message:
            'Minimum cart subtotal of ${formatCurrency(minPurchase)} is required for coupon "${coupon.couponName}" (current subtotal: ${formatCurrency(s)}).',
      );
    }

    // Check 5: Minimum quantity
    if (totalQuantity < coupon.minQuantity) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'MIN_QUANTITY_NOT_MET',
        title: 'Minimum Quantity Required',
        message:
            'At least ${coupon.minQuantity} product(s) are required in the cart for coupon "${coupon.couponName}" (current quantity: $totalQuantity).',
      );
    }

    // Combined discount check against existing normal discount
    final dNorm = normalDiscountAmountOverride != null
        ? round2(math.min(s, math.max(0.0, normalDiscountAmountOverride)))
        : computeNormalDiscount(
            subtotal: s,
            discountType: normalDiscountType,
            discountValue: normalDiscountValue,
          );
    final remainingEligible = round2(math.max(0.0, s - dNorm));
    final couponDiscountAmount =
        computeCouponDiscountAmount(subtotal: s, coupon: coupon);

    if (couponDiscountAmount <= 0) {
      return const CouponValidationResult(
        ok: false,
        errorCode: 'INVALID_DISCOUNT_AMOUNT',
        title: exceededDiscountTitle,
        message: 'This coupon yields a ₹0.00 discount for the current cart.',
      );
    }

    if (couponDiscountAmount > remainingEligible) {
      return CouponValidationResult(
        ok: false,
        errorCode: 'EXCEEDS_REMAINING_AFTER_DISCOUNT',
        title: exceededDiscountTitle,
        message: exceededDiscountMessage,
        remainingEligibleAmount: remainingEligible,
        existingDiscountAmount: dNorm,
        couponDiscountAmount: couponDiscountAmount,
      );
    }

    final breakdown = computeTotals(
      subtotal: s,
      normalDiscountType: normalDiscountType,
      normalDiscountValue: normalDiscountValue,
      normalDiscountAmountOverride: dNorm,
      taxPercentage: taxPercentage,
      coupon: coupon,
    );

    return CouponValidationResult(
      ok: true,
      title: 'Coupon Applied',
      message: 'Coupon "${coupon.couponName}" applied successfully.',
      coupon: coupon,
      pricing: breakdown,
      remainingEligibleAmount: remainingEligible,
      existingDiscountAmount: dNorm,
      couponDiscountAmount: couponDiscountAmount,
    );
  }
}

class _ParsedTime {
  final int seconds;
  final String hm;
  const _ParsedTime({required this.seconds, required this.hm});
}

