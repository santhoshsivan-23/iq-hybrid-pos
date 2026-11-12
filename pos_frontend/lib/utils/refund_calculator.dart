import 'order_pricing.dart';

class RefundSummaryValues {
  final double subtotal;
  final double discountAmount;
  final double couponAmount;
  final double taxableSubtotal;
  final double taxAmount;
  final double totalInclGst;
  final double finalTotal;

  const RefundSummaryValues({
    required this.subtotal,
    required this.discountAmount,
    required this.couponAmount,
    required this.taxableSubtotal,
    required this.taxAmount,
    required this.totalInclGst,
    required this.finalTotal,
  });

  static const zero = RefundSummaryValues(
    subtotal: 0.0,
    discountAmount: 0.0,
    couponAmount: 0.0,
    taxableSubtotal: 0.0,
    taxAmount: 0.0,
    totalInclGst: 0.0,
    finalTotal: 0.0,
  );
}

class RefundCalculationSnapshot {
  final String deductionMode;
  final double taxPercentage;
  final RefundSummaryValues original;
  final RefundSummaryValues alreadyRefunded;
  final RefundSummaryValues previousRemaining;
  final RefundSummaryValues currentReduction;
  final RefundSummaryValues newRemaining;
  final RefundSummaryValues cumulativeRefunded;

  const RefundCalculationSnapshot({
    required this.deductionMode,
    required this.taxPercentage,
    required this.original,
    required this.alreadyRefunded,
    required this.previousRemaining,
    required this.currentReduction,
    required this.newRemaining,
    required this.cumulativeRefunded,
  });

  bool get isBeforeGst => deductionMode == 'before_gst';
  bool get isAfterGst => !isBeforeGst;
}

class RefundCalculator {
  static double round2(double value) => OrderPricing.round2(value);

  static double _parseDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim()) ?? 0.0;
  }

  static String resolveDeductionMode(Map<String, dynamic> order) {
    final couponDetails = order['coupon_details'];
    final detailsMap = couponDetails is Map
        ? Map<String, dynamic>.from(couponDetails)
        : null;

    final explicit =
        (order['coupon_deduction_mode'] ??
                detailsMap?['deduction_mode'] ??
                order['deduction_mode'])
            ?.toString()
            .trim()
            .toLowerCase();
    if (explicit == 'before_gst' || explicit == 'after_gst') {
      return explicit!;
    }

    final cType = (order['coupon_type'] ?? detailsMap?['coupon_type'])
        ?.toString()
        .trim()
        .toLowerCase();
    if (cType == 'discount') {
      return 'before_gst';
    }
    return 'after_gst';
  }

  static RefundSummaryValues extractOriginalSummary(
    Map<String, dynamic> order, {
    String? deductionMode,
  }) {
    final mode = deductionMode ?? resolveDeductionMode(order);
    final subtotal = round2(_parseDouble(order['subtotal']).clamp(0.0, double.infinity));
    final discount = round2(
      _parseDouble(order['discount_amount']).clamp(0.0, double.infinity),
    );
    final coupon = round2(
      _parseDouble(order['coupon_discount_amount']).clamp(0.0, double.infinity),
    );
    final taxAmount = round2(
      _parseDouble(order['tax_amount']).clamp(0.0, double.infinity),
    );

    final taxableSubtotal = mode == 'before_gst'
        ? round2((subtotal - discount - coupon).clamp(0.0, double.infinity))
        : round2((subtotal - discount).clamp(0.0, double.infinity));

    final totalInclGst = round2(taxableSubtotal + taxAmount);

    final rawGrand = order['grand_total'];
    final finalTotal = rawGrand != null
        ? round2(_parseDouble(rawGrand).clamp(0.0, double.infinity))
        : (mode == 'before_gst'
            ? totalInclGst
            : round2((totalInclGst - coupon).clamp(0.0, double.infinity)));

    return RefundSummaryValues(
      subtotal: subtotal,
      discountAmount: discount,
      couponAmount: coupon,
      taxableSubtotal: taxableSubtotal,
      taxAmount: taxAmount,
      totalInclGst: totalInclGst,
      finalTotal: finalTotal,
    );
  }

  static RefundSummaryValues computeRemainingAt({
    required RefundSummaryValues original,
    required double taxPercentage,
    required String deductionMode,
    required double refundedSubtotal,
    bool isAllRefunded = false,
  }) {
    final s0 = original.subtotal;
    final d0 = original.discountAmount;
    final c0 = original.couponAmount;
    final clampedR = round2(refundedSubtotal).clamp(0.0, s0);

    if (isAllRefunded || s0 <= 0 || clampedR >= s0 - 0.001) {
      return RefundSummaryValues.zero;
    }

    if (clampedR <= 0.0001) {
      return original;
    }

    final ratio = clampedR / s0;
    final remSubtotal = round2((s0 - clampedR).clamp(0.0, double.infinity));

    final discReductionCum = d0 > 0 ? round2(ratio * d0) : 0.0;
    final remDiscount = round2((d0 - discReductionCum).clamp(0.0, double.infinity));

    final couponReductionCum = c0 > 0 ? round2(ratio * c0) : 0.0;
    final remCoupon = round2((c0 - couponReductionCum).clamp(0.0, double.infinity));

    if (deductionMode == 'before_gst') {
      final remTaxable = round2(
        (remSubtotal - remDiscount - remCoupon).clamp(0.0, double.infinity),
      );
      final remTax = round2(remTaxable * (taxPercentage / 100.0));
      final remTotalInclGst = round2(remTaxable + remTax);
      return RefundSummaryValues(
        subtotal: remSubtotal,
        discountAmount: remDiscount,
        couponAmount: remCoupon,
        taxableSubtotal: remTaxable,
        taxAmount: remTax,
        totalInclGst: remTotalInclGst,
        finalTotal: remTotalInclGst,
      );
    }

    final remTaxable = round2(
      (remSubtotal - remDiscount).clamp(0.0, double.infinity),
    );
    final remTax = round2(remTaxable * (taxPercentage / 100.0));
    final remTotalInclGst = round2(remTaxable + remTax);
    final remFinalTotal = round2(
      (remTotalInclGst - remCoupon).clamp(0.0, double.infinity),
    );

    return RefundSummaryValues(
      subtotal: remSubtotal,
      discountAmount: remDiscount,
      couponAmount: remCoupon,
      taxableSubtotal: remTaxable,
      taxAmount: remTax,
      totalInclGst: remTotalInclGst,
      finalTotal: remFinalTotal,
    );
  }

  static RefundSummaryValues _diff(
    RefundSummaryValues higher,
    RefundSummaryValues lower,
  ) {
    return RefundSummaryValues(
      subtotal: round2(higher.subtotal - lower.subtotal),
      discountAmount: round2(higher.discountAmount - lower.discountAmount),
      couponAmount: round2(higher.couponAmount - lower.couponAmount),
      taxableSubtotal: round2(higher.taxableSubtotal - lower.taxableSubtotal),
      taxAmount: round2(higher.taxAmount - lower.taxAmount),
      totalInclGst: round2(higher.totalInclGst - lower.totalInclGst),
      finalTotal: round2(higher.finalTotal - lower.finalTotal),
    );
  }

  static RefundCalculationSnapshot computeSnapshot(
    Map<String, dynamic> order, {
    double currentRefundSubtotal = 0.0,
    bool isAllRefunded = false,
  }) {
    final deductionMode = resolveDeductionMode(order);
    final taxPct = round2(
      _parseDouble(order['tax_percentage']).clamp(0.0, double.infinity),
    );
    final original = extractOriginalSummary(order, deductionMode: deductionMode);

    final prevRefSub = round2(
      _parseDouble(order['refunded_subtotal']).clamp(0.0, original.subtotal),
    );
    final prevAlreadyAllRefunded =
        order['refund_status'] == 'Fully Refunded' ||
        (original.subtotal > 0 && prevRefSub >= original.subtotal - 0.001);

    final formulaPrevRemaining = computeRemainingAt(
      original: original,
      taxPercentage: taxPct,
      deductionMode: deductionMode,
      refundedSubtotal: prevRefSub,
      isAllRefunded: prevAlreadyAllRefunded,
    );

    final prevStoredTotal = _parseDouble(order['total_refunded_amount']);
    final hasPrevRefund = prevRefSub > 0.001 || prevStoredTotal > 0.001;

    final prevStoredDisc = round2(
      _parseDouble(order['refunded_discount_amount'])
          .clamp(0.0, original.discountAmount),
    );
    final prevStoredCoup = round2(
      _parseDouble(order['refunded_coupon_amount'])
          .clamp(0.0, original.couponAmount),
    );
    final prevStoredTax = round2(
      _parseDouble(order['refunded_tax_amount']).clamp(0.0, original.taxAmount),
    );
    final prevStoredFinal = round2(
      prevStoredTotal.clamp(0.0, original.finalTotal),
    );

    final formulaPrevCum = _diff(original, formulaPrevRemaining);
    final storedMatchesFormula = !hasPrevRefund ||
        ((prevStoredFinal - formulaPrevCum.finalTotal).abs() <= 0.02 &&
            (prevStoredCoup - formulaPrevCum.couponAmount).abs() <= 0.02);

    final RefundSummaryValues previousRemaining;
    if (storedMatchesFormula) {
      previousRemaining = formulaPrevRemaining;
    } else {
      final remSub = round2(
        (original.subtotal - prevRefSub).clamp(0.0, double.infinity),
      );
      final remDisc = round2(
        (original.discountAmount - prevStoredDisc).clamp(0.0, double.infinity),
      );
      final remCoup = round2(
        (original.couponAmount - prevStoredCoup).clamp(0.0, double.infinity),
      );
      final remTax = round2(
        (original.taxAmount - prevStoredTax).clamp(0.0, double.infinity),
      );
      final remTaxable = deductionMode == 'before_gst'
          ? round2((remSub - remDisc - remCoup).clamp(0.0, double.infinity))
          : round2((remSub - remDisc).clamp(0.0, double.infinity));
      final remInclGst = round2(remTaxable + remTax);
      final remFinal = round2(
        (original.finalTotal - prevStoredFinal).clamp(0.0, double.infinity),
      );
      previousRemaining = RefundSummaryValues(
        subtotal: remSub,
        discountAmount: remDisc,
        couponAmount: remCoup,
        taxableSubtotal: remTaxable,
        taxAmount: remTax,
        totalInclGst: remInclGst,
        finalTotal: remFinal,
      );
    }

    final alreadyRefunded = _diff(original, previousRemaining);

    final curSub = round2(currentRefundSubtotal.clamp(0.0, double.infinity));
    final cumulativeSubtotal = round2(
      (prevRefSub + curSub).clamp(0.0, original.subtotal),
    );
    final nowAllRefunded =
        isAllRefunded ||
        prevAlreadyAllRefunded ||
        (original.subtotal > 0 && cumulativeSubtotal >= original.subtotal - 0.001);

    final newRemaining = (curSub <= 0.0001 && !isAllRefunded)
        ? previousRemaining
        : computeRemainingAt(
            original: original,
            taxPercentage: taxPct,
            deductionMode: deductionMode,
            refundedSubtotal: cumulativeSubtotal,
            isAllRefunded: nowAllRefunded,
          );

    final cumulativeRefunded = _diff(original, newRemaining);

    final currentReduction = (curSub <= 0.0001 && !isAllRefunded)
        ? RefundSummaryValues.zero
        : RefundSummaryValues(
            subtotal: round2(
              (previousRemaining.subtotal - newRemaining.subtotal)
                  .clamp(0.0, double.infinity),
            ),
            discountAmount: round2(
              (previousRemaining.discountAmount - newRemaining.discountAmount)
                  .clamp(0.0, double.infinity),
            ),
            couponAmount: round2(
              (previousRemaining.couponAmount - newRemaining.couponAmount)
                  .clamp(0.0, double.infinity),
            ),
            taxableSubtotal: round2(
              (previousRemaining.taxableSubtotal - newRemaining.taxableSubtotal)
                  .clamp(0.0, double.infinity),
            ),
            taxAmount: round2(
              (previousRemaining.taxAmount - newRemaining.taxAmount)
                  .clamp(0.0, double.infinity),
            ),
            totalInclGst: round2(
              (previousRemaining.totalInclGst - newRemaining.totalInclGst)
                  .clamp(0.0, double.infinity),
            ),
            finalTotal: round2(
              (previousRemaining.finalTotal - newRemaining.finalTotal)
                  .clamp(0.0, double.infinity),
            ),
          );

    return RefundCalculationSnapshot(
      deductionMode: deductionMode,
      taxPercentage: taxPct,
      original: original,
      alreadyRefunded: alreadyRefunded,
      previousRemaining: previousRemaining,
      currentReduction: currentReduction,
      newRemaining: newRemaining,
      cumulativeRefunded: cumulativeRefunded,
    );
  }
}

