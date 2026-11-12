/**
 * Proportional Refund Calculator
 * ------------------------------
 * Always computes remaining order amounts from the ORIGINAL order snapshot using
 * the CUMULATIVE refunded product subtotal, so repeated partial refunds never
 * double-deduct discounts or coupons and never drift across refunds.
 */

function round2(n) {
  const num = Number(n) || 0;
  return Math.round((num >= 0 ? num + 1e-9 : num - 1e-9) * 100) / 100;
}

function clamp(n, min, max) {
  return Math.max(min, Math.min(max, n));
}

function resolveDeductionMode(order = {}) {
  const explicitMode =
    order.coupon_deduction_mode ||
    (order.coupon_details && order.coupon_details.deduction_mode) ||
    order.deduction_mode;
  if (explicitMode === 'before_gst' || explicitMode === 'after_gst') {
    return explicitMode;
  }

  const couponType =
    order.coupon_type ||
    (order.coupon_details && order.coupon_details.coupon_type) ||
    '';
  if (String(couponType).trim().toLowerCase() === 'discount') {
    return 'before_gst';
  }
  return 'after_gst';
}

function extractOriginalSummary(order = {}) {
  const subtotal = round2(Math.max(0, Number(order.subtotal) || 0));
  const discountAmount = round2(Math.max(0, Number(order.discount_amount) || 0));
  const couponAmount = round2(Math.max(0, Number(order.coupon_discount_amount) || 0));
  const taxPercentage = round2(Math.max(0, Number(order.tax_percentage) || 0));
  const taxAmount = round2(Math.max(0, Number(order.tax_amount) || 0));
  const deductionMode = resolveDeductionMode(order);

  const taxableSubtotal =
    deductionMode === 'before_gst'
      ? round2(Math.max(0, subtotal - discountAmount - couponAmount))
      : round2(Math.max(0, subtotal - discountAmount));

  const totalInclGst = round2(taxableSubtotal + taxAmount);

  // Use persisted grand_total as the authoritative Original Final Total when present
  const parsedGrandTotal = Number(order.grand_total);
  const finalTotal =
    Number.isFinite(parsedGrandTotal) && parsedGrandTotal >= 0
      ? round2(parsedGrandTotal)
      : deductionMode === 'before_gst'
        ? totalInclGst
        : round2(Math.max(0, totalInclGst - couponAmount));

  return {
    deductionMode,
    taxPercentage,
    summary: {
      subtotal,
      discount_amount: discountAmount,
      coupon_amount: couponAmount,
      taxable_subtotal: taxableSubtotal,
      tax_amount: taxAmount,
      total_incl_gst: totalInclGst,
      final_total: finalTotal,
    },
  };
}

/**
 * Computes the remaining order summary when `refundedSubtotal` has been refunded
 * cumulatively out of `original.subtotal`.
 */
function computeRemainingSummaryAt({
  original,
  taxPercentage,
  deductionMode,
  refundedSubtotal,
  isAllRefunded = false,
}) {
  const S0 = original.subtotal;
  const D0 = original.discount_amount;
  const C0 = original.coupon_amount;

  const clampedR = clamp(round2(refundedSubtotal), 0, S0);

  if (isAllRefunded || S0 <= 0 || clampedR >= S0 - 0.001) {
    return {
      subtotal: 0,
      discount_amount: 0,
      coupon_amount: 0,
      taxable_subtotal: 0,
      tax_amount: 0,
      total_incl_gst: 0,
      final_total: 0,
    };
  }

  if (clampedR <= 0.0001) {
    return { ...original };
  }

  const ratio = clampedR / S0;
  const remSubtotal = round2(Math.max(0, S0 - clampedR));

  const discReductionCum = D0 > 0 ? round2(ratio * D0) : 0;
  const remDiscount = round2(Math.max(0, D0 - discReductionCum));

  const couponReductionCum = C0 > 0 ? round2(ratio * C0) : 0;
  const remCoupon = round2(Math.max(0, C0 - couponReductionCum));

  if (deductionMode === 'before_gst') {
    const remTaxable = round2(Math.max(0, remSubtotal - remDiscount - remCoupon));
    const remTax = round2(remTaxable * (taxPercentage / 100));
    const remTotalInclGst = round2(remTaxable + remTax);
    return {
      subtotal: remSubtotal,
      discount_amount: remDiscount,
      coupon_amount: remCoupon,
      taxable_subtotal: remTaxable,
      tax_amount: remTax,
      total_incl_gst: remTotalInclGst,
      final_total: remTotalInclGst,
    };
  }

  const remTaxable = round2(Math.max(0, remSubtotal - remDiscount));
  const remTax = round2(remTaxable * (taxPercentage / 100));
  const remTotalInclGst = round2(remTaxable + remTax);
  const remFinalTotal = round2(Math.max(0, remTotalInclGst - remCoupon));

  return {
    subtotal: remSubtotal,
    discount_amount: remDiscount,
    coupon_amount: remCoupon,
    taxable_subtotal: remTaxable,
    tax_amount: remTax,
    total_incl_gst: remTotalInclGst,
    final_total: remFinalTotal,
  };
}

function diffSummary(higher, lower) {
  return {
    subtotal: round2(higher.subtotal - lower.subtotal),
    discount_amount: round2(higher.discount_amount - lower.discount_amount),
    coupon_amount: round2(higher.coupon_amount - lower.coupon_amount),
    taxable_subtotal: round2(higher.taxable_subtotal - lower.taxable_subtotal),
    tax_amount: round2(higher.tax_amount - lower.tax_amount),
    total_incl_gst: round2(higher.total_incl_gst - lower.total_incl_gst),
    final_total: round2(higher.final_total - lower.final_total),
  };
}

/**
 * Computes full proportional refund breakdown for an order given:
 *  - existing order record (with original totals + cumulative refunded_* columns)
 *  - `currentRefundSubtotal`: product value being refunded right now (0 for preview-only)
 *  - `isAllRefunded`: true if after this refund zero quantities remain across all items
 */
function computeOrderRefundSnapshot(order = {}, options = {}) {
  const { currentRefundSubtotal = 0, isAllRefunded = false } = options;
  const { deductionMode, taxPercentage, summary: original } = extractOriginalSummary(order);

  const prevRefSub = clamp(round2(Number(order.refunded_subtotal) || 0), 0, original.subtotal);
  const prevAlreadyAllRefunded =
    order.refund_status === 'Fully Refunded' ||
    (original.subtotal > 0 && prevRefSub >= original.subtotal - 0.001);

  // Remaining state before the current refund action (computed from Original @ prevRefSub)
  const formulaPrevRemaining = computeRemainingSummaryAt({
    original,
    taxPercentage,
    deductionMode,
    refundedSubtotal: prevRefSub,
    isAllRefunded: prevAlreadyAllRefunded,
  });

  // Stored cumulative columns on `orders` (used to stay consistent if any legacy pre-migration
  // partial refund existed with slightly different stored values)
  const hasPrevRefund = prevRefSub > 0.001 || (Number(order.total_refunded_amount) || 0) > 0.001;
  const storedPrevCum = hasPrevRefund
    ? {
        subtotal: prevRefSub,
        discount_amount: clamp(round2(Number(order.refunded_discount_amount) || 0), 0, original.discount_amount),
        coupon_amount: clamp(round2(Number(order.refunded_coupon_amount) || 0), 0, original.coupon_amount),
        tax_amount: clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.tax_amount),
        final_total: clamp(round2(Number(order.total_refunded_amount) || 0), 0, original.final_total),
      }
    : {
        subtotal: 0,
        discount_amount: 0,
        coupon_amount: 0,
        tax_amount: 0,
        final_total: 0,
      };

  // Detect whether stored prior refund matches the proportional formula (within 1 cent)
  // vs an older pre-enhancement partial refund that lacked `refunded_coupon_amount`.
  const formulaPrevCum = diffSummary(original, formulaPrevRemaining);
  const storedMatchesFormula =
    !hasPrevRefund ||
    (Math.abs(storedPrevCum.final_total - formulaPrevCum.final_total) <= 0.02 &&
      Math.abs(storedPrevCum.coupon_amount - formulaPrevCum.coupon_amount) <= 0.02);

  const previousRemaining = storedMatchesFormula
    ? formulaPrevRemaining
    : (() => {
        const remSub = round2(Math.max(0, original.subtotal - storedPrevCum.subtotal));
        const remDisc = round2(Math.max(0, original.discount_amount - storedPrevCum.discount_amount));
        const remCoup = round2(Math.max(0, original.coupon_amount - storedPrevCum.coupon_amount));
        const remTax = round2(Math.max(0, original.tax_amount - storedPrevCum.tax_amount));
        const remTaxable =
          deductionMode === 'before_gst'
            ? round2(Math.max(0, remSub - remDisc - remCoup))
            : round2(Math.max(0, remSub - remDisc));
        const remInclGst = round2(remTaxable + remTax);
        const remFinal = round2(Math.max(0, original.final_total - storedPrevCum.final_total));
        return {
          subtotal: remSub,
          discount_amount: remDisc,
          coupon_amount: remCoup,
          taxable_subtotal: remTaxable,
          tax_amount: remTax,
          total_incl_gst: remInclGst,
          final_total: remFinal,
        };
      })();

  const alreadyRefunded = diffSummary(original, previousRemaining);

  const curSub = round2(Math.max(0, Number(currentRefundSubtotal) || 0));
  const cumulativeSubtotal = clamp(round2(prevRefSub + curSub), 0, original.subtotal);
  const nowAllRefunded =
    isAllRefunded ||
    prevAlreadyAllRefunded ||
    (original.subtotal > 0 && cumulativeSubtotal >= original.subtotal - 0.001);

  const newRemaining =
    curSub <= 0.0001 && !isAllRefunded
      ? previousRemaining
      : computeRemainingSummaryAt({
          original,
          taxPercentage,
          deductionMode,
          refundedSubtotal: cumulativeSubtotal,
          isAllRefunded: nowAllRefunded,
        });

  const cumulativeRefunded = diffSummary(original, newRemaining);

  // Current transaction delta = previousRemaining - newRemaining
  // Guaranteed: sum(deltas) === original when fully refunded, no duplicate deductions!
  const currentReduction =
    curSub <= 0.0001 && !isAllRefunded
      ? {
          subtotal: 0,
          discount_amount: 0,
          coupon_amount: 0,
          taxable_subtotal: 0,
          tax_amount: 0,
          total_incl_gst: 0,
          final_total: 0,
        }
      : {
          subtotal: round2(Math.max(0, previousRemaining.subtotal - newRemaining.subtotal)),
          discount_amount: round2(Math.max(0, previousRemaining.discount_amount - newRemaining.discount_amount)),
          coupon_amount: round2(Math.max(0, previousRemaining.coupon_amount - newRemaining.coupon_amount)),
          taxable_subtotal: round2(Math.max(0, previousRemaining.taxable_subtotal - newRemaining.taxable_subtotal)),
          tax_amount: round2(Math.max(0, previousRemaining.tax_amount - newRemaining.tax_amount)),
          total_incl_gst: round2(Math.max(0, previousRemaining.total_incl_gst - newRemaining.total_incl_gst)),
          final_total: round2(Math.max(0, previousRemaining.final_total - newRemaining.final_total)),
        };

  return {
    deduction_mode: deductionMode,
    tax_percentage: taxPercentage,
    original,
    already_refunded: alreadyRefunded,
    previous_remaining: previousRemaining,
    current_reduction: currentReduction,
    new_remaining: newRemaining,
    cumulative_refunded: cumulativeRefunded,
  };
}

module.exports = {
  round2,
  resolveDeductionMode,
  extractOriginalSummary,
  computeRemainingSummaryAt,
  computeOrderRefundSnapshot,
};

