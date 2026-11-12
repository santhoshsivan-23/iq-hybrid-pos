import '../constants/app_constants.dart';
import '../utils/currency.dart';

/// Represents a coupon / promo code / voucher configured in Admin Panel.
class CouponModel {
  final int id;
  final String businessId;
  final String couponName;
  final String couponCode;
  final String couponType; // 'Discount' | 'Promo Code' | 'Voucher'
  final String discountType; // 'fixed' | 'percentage'
  final double discountValue;
  final double minPurchaseAmount;
  final int minQuantity;
  final int totalQuantity;
  final int redeemedQuantity;
  final int? _remainingQuantityOverride;
  final String deductionMode; // 'before_gst' | 'after_gst'
  final String startDate; // YYYY-MM-DD
  final String endDate; // YYYY-MM-DD
  final String startTime; // HH:MM:SS or HH:MM
  final String endTime; // HH:MM:SS or HH:MM
  final String status; // 'Active' | 'Inactive'

  const CouponModel({
    required this.id,
    this.businessId = '100',
    required this.couponName,
    required this.couponCode,
    required this.couponType,
    required this.discountType,
    required this.discountValue,
    this.minPurchaseAmount = 0.0,
    this.minQuantity = 1,
    this.totalQuantity = 1,
    this.redeemedQuantity = 0,
    int? remainingQuantity,
    String? deductionMode,
    this.startDate = '',
    this.endDate = '',
    this.startTime = '',
    this.endTime = '',
    this.status = 'Active',
  })  : _remainingQuantityOverride = remainingQuantity,
        deductionMode = deductionMode ??
            (couponType == 'Discount' ? 'before_gst' : 'after_gst');

  int get remainingQuantity =>
      _remainingQuantityOverride ??
      (totalQuantity - redeemedQuantity).clamp(0, totalQuantity);

  bool get isBeforeGst => deductionMode == 'before_gst';
  bool get isAfterGst => deductionMode == 'after_gst';
  bool get isFixed => discountType == 'fixed';
  bool get isPercentage => discountType == 'percentage';
  bool get isActive => status.trim().toLowerCase() == 'active';

  String get gstTimingLabel =>
      isBeforeGst ? 'Deduct Before GST' : 'Deduct After GST';

  String get gstTimingShortLabel => isBeforeGst ? 'Before GST' : 'After GST';

  String get formattedDiscountValue {
    if (isPercentage) {
      final clean = discountValue % 1 == 0
          ? discountValue.toInt().toString()
          : discountValue.toStringAsFixed(2);
      return '$clean%';
    }
    return formatCurrency(discountValue);
  }

  String get validityPeriodSummary {
    final sDate = startDate.trim();
    final eDate = endDate.trim();
    final sTime = _formatHm(startTime);
    final eTime = _formatHm(endTime);
    final datePart = (sDate.isNotEmpty && eDate.isNotEmpty)
        ? '$sDate to $eDate'
        : 'All dates';
    final timePart =
        (sTime.isNotEmpty && eTime.isNotEmpty) ? '$sTime–$eTime' : '';
    return timePart.isNotEmpty ? '$datePart • $timePart' : datePart;
  }

  static String _formatHm(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return trimmed;
  }

  static String normalizeCouponCode(dynamic raw) =>
      (raw?.toString() ?? '').trim().toUpperCase();

  static String normalizeCouponType(dynamic raw) {
    final s = (raw?.toString() ?? '').trim().toLowerCase();
    if (s == 'discount') return 'Discount';
    if (s == 'promo code' || s == 'promo_code' || s == 'promocode') {
      return 'Promo Code';
    }
    if (s == 'voucher') return 'Voucher';
    return 'Discount';
  }

  static String normalizeDiscountType(dynamic raw) {
    final s = (raw?.toString() ?? '').trim().toLowerCase();
    if (s == 'percentage' || s == 'percent' || s == '%') return 'percentage';
    return 'fixed';
  }

  static String deductionModeForType(String couponType, [dynamic rawMode]) {
    final mode = (rawMode?.toString() ?? '').trim().toLowerCase();
    if (mode == 'before_gst' || mode == 'after_gst') return mode;
    return couponType == 'Discount' ? 'before_gst' : 'after_gst';
  }

  static String normalizeYmd(dynamic raw) {
    final s = (raw?.toString() ?? '').trim();
    if (s.isEmpty) return '';
    final match = RegExp(r'^(\d{4}-\d{2}-\d{2})').firstMatch(s);
    return match != null ? match.group(1)! : '';
  }

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    final cType = normalizeCouponType(json['coupon_type']);
    final dType = normalizeDiscountType(json['discount_type']);
    final totalQty = AppConstants.parseInt(
      json['total_quantity'] ?? json['coupon_quantity'],
      1,
    );
    final redeemedQty = AppConstants.parseInt(json['redeemed_quantity'], 0);
    final remainingRaw = json['remaining_quantity'] != null
        ? AppConstants.parseInt(json['remaining_quantity'], 0)
        : null;

    return CouponModel(
      id: AppConstants.parseInt(json['id'], 0),
      businessId: (json['business_id'] ?? '100').toString(),
      couponName: (json['coupon_name'] ?? 'Coupon').toString().trim(),
      couponCode: normalizeCouponCode(json['coupon_code']),
      couponType: cType,
      discountType: dType,
      discountValue: AppConstants.parseDouble(json['discount_value']),
      minPurchaseAmount: AppConstants.parseDouble(json['min_purchase_amount']),
      minQuantity: AppConstants.parseInt(json['min_quantity'], 1),
      totalQuantity: totalQty,
      redeemedQuantity: redeemedQty,
      remainingQuantity: remainingRaw,
      deductionMode: deductionModeForType(cType, json['deduction_mode']),
      startDate: normalizeYmd(json['start_date']),
      endDate: normalizeYmd(json['end_date']),
      startTime: (json['start_time'] ?? '').toString().trim(),
      endTime: (json['end_time'] ?? '').toString().trim(),
      status: (json['status'] ?? 'Active').toString().trim(),
    );
  }

  /// Restores a [CouponModel] from an existing backend order map (`coupon_details`
  /// on staged `Pending`/`KitchenIn` orders or legacy columns).
  static CouponModel? tryFromOrderMap(Map<String, dynamic> order) {
    final rawDetails = order['coupon_details'];
    if (rawDetails is Map) {
      final details = Map<String, dynamic>.from(rawDetails);
      if (details['coupon'] is Map) {
        return CouponModel.fromJson(
          Map<String, dynamic>.from(details['coupon'] as Map),
        );
      }
      final code = normalizeCouponCode(
        details['coupon_code'] ?? order['applied_coupon_code'],
      );
      if (code.isNotEmpty) {
        final cType = normalizeCouponType(details['coupon_type']);
        final dType = normalizeDiscountType(details['discount_type']);
        final dVal = details['coupon_value'] != null
            ? AppConstants.parseDouble(details['coupon_value'])
            : AppConstants.parseDouble(
                details['actual_discount_amount'] ??
                    order['coupon_discount_amount'],
              );
        return CouponModel(
          id: AppConstants.parseInt(
            details['coupon_id'] ?? order['applied_coupon_id'],
            0,
          ),
          businessId:
              (details['business_id'] ?? order['business_id'] ?? '100')
                  .toString(),
          couponName: (details['coupon_name'] ?? code).toString().trim(),
          couponCode: code,
          couponType: cType,
          discountType: dType,
          discountValue: dVal,
          deductionMode: deductionModeForType(
            cType,
            details['deduction_mode'] ?? order['coupon_deduction_mode'],
          ),
          totalQuantity: 1,
          redeemedQuantity: 0,
          status: 'Active',
        );
      }
    }

    final fallbackCode = normalizeCouponCode(order['applied_coupon_code']);
    final fallbackId = AppConstants.parseInt(order['applied_coupon_id'], 0);
    if (fallbackCode.isNotEmpty || fallbackId > 0) {
      final modeRaw = (order['coupon_deduction_mode'] ?? '').toString().trim();
      final cType = modeRaw == 'after_gst' ? 'Voucher' : 'Discount';
      return CouponModel(
        id: fallbackId,
        businessId: (order['business_id'] ?? '100').toString(),
        couponName: fallbackCode.isNotEmpty ? fallbackCode : 'Applied Coupon',
        couponCode: fallbackCode,
        couponType: cType,
        discountType: 'fixed',
        discountValue: AppConstants.parseDouble(order['coupon_discount_amount']),
        deductionMode: deductionModeForType(cType, modeRaw),
        totalQuantity: 1,
        redeemedQuantity: 0,
        status: 'Active',
      );
    }

    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'coupon_name': couponName,
        'coupon_code': couponCode,
        'coupon_type': couponType,
        'discount_type': discountType,
        'discount_value': discountValue,
        'min_purchase_amount': minPurchaseAmount,
        'min_quantity': minQuantity,
        'total_quantity': totalQuantity,
        'redeemed_quantity': redeemedQuantity,
        'remaining_quantity': remainingQuantity,
        'deduction_mode': deductionMode,
        'start_date': startDate,
        'end_date': endDate,
        'start_time': startTime,
        'end_time': endTime,
        'status': status,
      };
}

