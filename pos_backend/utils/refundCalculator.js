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

function parseJsonSafe(raw, fallback = null) {
  if (raw === undefined || raw === null || raw === '') return fallback;
  if (typeof raw === 'object') return raw;
  if (typeof raw === 'string') {
    try {
      return JSON.parse(raw);
    } catch (_) {
      return fallback;
    }
  }
  return fallback;
}

function normalizeTaxBreakdownArray(raw) {
  const arr = parseJsonSafe(raw, null);
  if (!Array.isArray(arr)) return [];
  const merged = new Map();
  for (const entry of arr) {
    if (!entry || typeof entry !== 'object') continue;
    const rawTid = entry.tax_id ?? entry.id;
    const taxId =
      rawTid !== undefined && rawTid !== null && String(rawTid).trim() !== '' && Number(rawTid) > 0
        ? parseInt(rawTid, 10)
        : null;
    const name = String(entry.name || 'Tax').trim() || 'Tax';
    const pct = Math.round(((Number(entry.percentage) || 0) + Number.EPSILON) * 10000) / 10000;
    const key = taxId !== null ? `id:${taxId}` : `name:${name.toLowerCase()}:${pct}`;
    if (!merged.has(key)) {
      merged.set(key, {
        tax_id: taxId,
        name,
        percentage: pct,
        taxable_amount: round2(Number(entry.taxable_amount) || 0),
        tax_amount: round2(Number(entry.tax_amount ?? entry.refunded_tax_amount ?? 0)),
        ...(entry.is_default ? { is_default: true } : {}),
      });
    } else {
      const ex = merged.get(key);
      ex.taxable_amount = round2(ex.taxable_amount + (Number(entry.taxable_amount) || 0));
      ex.tax_amount = round2(ex.tax_amount + (Number(entry.tax_amount ?? entry.refunded_tax_amount ?? 0)));
    }
  }
  return Array.from(merged.values());
}

function taxComponentKey(entry) {
  const taxId =
    entry?.tax_id !== undefined && entry?.tax_id !== null && Number(entry.tax_id) > 0
      ? parseInt(entry.tax_id, 10)
      : null;
  if (taxId !== null) return `id:${taxId}`;
  const name = String(entry?.name || 'Tax').trim().toLowerCase() || 'tax';
  const pct = Math.round(((Number(entry?.percentage) || 0) + Number.EPSILON) * 10000) / 10000;
  return `name:${name}:${pct}`;
}

function scaleTaxBreakdownProportional(baseBreakdown = [], ratio = 0, targetSumOverride = null) {
  if (!Array.isArray(baseBreakdown) || baseBreakdown.length === 0) return [];
  const totalBase = round2(baseBreakdown.reduce((s, c) => s + (Number(c.tax_amount) || 0), 0));
  const rawTarget =
    targetSumOverride !== null && targetSumOverride !== undefined
      ? round2(Math.max(0, targetSumOverride))
      : round2(Math.max(0, totalBase * ratio));
  if (rawTarget <= 0 || totalBase <= 0) {
    return baseBreakdown.map((c) => ({ ...c, tax_amount: 0 }));
  }

  const targetPaise = Math.round(rawTarget * 100);
  const weightPaise = baseBreakdown.map((c) => Math.max(0, Math.round(round2(c.tax_amount) * 100)));
  const totalWeight = weightPaise.reduce((s, v) => s + v, 0);
  if (totalWeight <= 0) {
    return baseBreakdown.map((c) => ({ ...c, tax_amount: 0 }));
  }

  const floors = new Array(baseBreakdown.length);
  const rems = new Array(baseBreakdown.length);
  let used = 0;
  for (let i = 0; i < baseBreakdown.length; i++) {
    const prod = targetPaise * weightPaise[i];
    const fl = Math.trunc(prod / totalWeight);
    floors[i] = fl;
    rems[i] = prod % totalWeight;
    used += fl;
  }
  const leftover = targetPaise - used;
  if (leftover > 0) {
    const order = Array.from({ length: baseBreakdown.length }, (_, i) => i).sort((a, b) =>
      rems[b] !== rems[a] ? rems[b] - rems[a] : a - b
    );
    for (let k = 0; k < leftover && k < order.length; k++) {
      floors[order[k]] += 1;
    }
  }
  return baseBreakdown.map((c, idx) => ({
    ...c,
    tax_amount: round2(floors[idx] / 100),
  }));
}

function subtractTaxBreakdowns(higher = [], lower = []) {
  const lowerMap = new Map();
  for (const item of lower || []) {
    const key = taxComponentKey(item);
    lowerMap.set(key, (lowerMap.get(key) || 0) + (Number(item.tax_amount) || 0));
  }
  return (higher || []).map((item) => {
    const key = taxComponentKey(item);
    const sub = round2(lowerMap.get(key) || 0);
    return {
      ...item,
      tax_amount: round2(Math.max(0, (Number(item.tax_amount) || 0) - sub)),
    };
  });
}

function computeMultiTaxRefundDetails({
  order,
  original,
  prevAlreadyAllRefunded,
  nowAllRefunded,
  previousRemaining,
  newRemainingBase,
  refundItems = null,
}) {
  const origBreakdown = normalizeTaxBreakdownArray(order.tax_breakdown);
  if (origBreakdown.length === 0) return null;

  const storedPrevRefundedBreakdown = normalizeTaxBreakdownArray(order.refunded_tax_breakdown);
  let alreadyRefundedBreakdown;
  if (storedPrevRefundedBreakdown.length > 0) {
    const prevMap = new Map(storedPrevRefundedBreakdown.map((x) => [taxComponentKey(x), x.tax_amount]));
    alreadyRefundedBreakdown = origBreakdown.map((orig) => ({
      ...orig,
      tax_amount: clamp(round2(prevMap.get(taxComponentKey(orig)) || 0), 0, orig.tax_amount),
    }));
  } else if (prevAlreadyAllRefunded) {
    alreadyRefundedBreakdown = origBreakdown.map((orig) => ({ ...orig }));
  } else {
    const prevRefTaxTotal = clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.tax_amount);
    alreadyRefundedBreakdown =
      prevRefTaxTotal > 0
        ? scaleTaxBreakdownProportional(origBreakdown, 0, prevRefTaxTotal)
        : origBreakdown.map((orig) => ({ ...orig, tax_amount: 0 }));
  }

  const prevRemainingBreakdown = subtractTaxBreakdowns(origBreakdown, alreadyRefundedBreakdown);
  const prevRemTaxSum = round2(prevRemainingBreakdown.reduce((s, c) => s + c.tax_amount, 0));

  const reqItems = Array.isArray(refundItems) ? refundItems : [];
  const orderItems = Array.isArray(order.items) ? order.items : [];
  const itemTaxRefundsByOrderItemId = {};

  if (!nowAllRefunded && reqItems.length > 0 && orderItems.length > 0) {
    const orderItemById = new Map();
    for (const oi of orderItems) {
      if (oi && oi.id != null) orderItemById.set(Number(oi.id), oi);
    }

    const accumCurrentByKey = new Map();
    let allReqHaveSnapshot = true;

    for (const ri of reqItems) {
      const oiId = Number(ri.order_item_id ?? ri.id);
      const refQty = parseInt(ri.refund_quantity ?? ri.refund_qty ?? ri.quantity ?? 0, 10) || 0;
      if (!oiId || refQty <= 0) continue;
      const oi = orderItemById.get(oiId);
      const parsedSnap = parseJsonSafe(oi?.tax_breakdown, null);
      const snapTaxes = Array.isArray(parsedSnap?.taxes)
        ? parsedSnap.taxes
        : Array.isArray(parsedSnap)
          ? parsedSnap
          : null;
      if (!oi || !snapTaxes) {
        allReqHaveSnapshot = false;
        break;
      }

      const origQty = Math.max(1, parseInt(oi.quantity, 10) || 1);
      const alreadyRefQty = Math.min(origQty, Math.max(0, parseInt(oi.refunded_quantity, 10) || 0));
      const remainingQtyBefore = Math.max(0, origQty - alreadyRefQty);
      const clampedQty = Math.min(refQty, remainingQtyBefore);
      if (clampedQty <= 0) continue;

      const parsedPrevItemRef = parseJsonSafe(oi.refunded_tax_breakdown, []);
      const prevItemRefMap = new Map();
      if (Array.isArray(parsedPrevItemRef)) {
        for (const p of parsedPrevItemRef) {
          prevItemRefMap.set(taxComponentKey(p), round2(Number(p.tax_amount) || 0));
        }
      }

      const isFinalItemUnits = clampedQty >= remainingQtyBefore;
      const itemRefundTaxes = [];

      for (const t of snapTaxes) {
        const key = taxComponentKey(t);
        const origItemTaxAmt = round2(Math.max(0, Number(t.tax_amount) || 0));
        const prevItemTaxAmt = clamp(round2(prevItemRefMap.get(key) || 0), 0, origItemTaxAmt);
        const remItemTaxAmt = round2(Math.max(0, origItemTaxAmt - prevItemTaxAmt));
        const refAmt = isFinalItemUnits
          ? remItemTaxAmt
          : clamp(round2((origItemTaxAmt * clampedQty) / origQty), 0, remItemTaxAmt);

        accumCurrentByKey.set(key, round2((accumCurrentByKey.get(key) || 0) + refAmt));
        itemRefundTaxes.push({
          tax_id: t.tax_id ?? null,
          name: String(t.name || 'Tax').trim(),
          percentage: Number(t.percentage) || 0,
          tax_amount: refAmt,
        });
      }

      itemTaxRefundsByOrderItemId[oiId] = {
        total_tax_amount: round2(itemRefundTaxes.reduce((s, x) => s + x.tax_amount, 0)),
        taxes: itemRefundTaxes,
      };
    }

    if (allReqHaveSnapshot && accumCurrentByKey.size > 0) {
      const currentReductionBreakdown = origBreakdown.map((orig, idx) => {
        const key = taxComponentKey(orig);
        const remCap = prevRemainingBreakdown[idx].tax_amount;
        return {
          ...orig,
          tax_amount: clamp(round2(accumCurrentByKey.get(key) || 0), 0, remCap),
        };
      });
      const curTaxSum = round2(currentReductionBreakdown.reduce((s, c) => s + c.tax_amount, 0));
      const newRemainingBreakdown = subtractTaxBreakdowns(prevRemainingBreakdown, currentReductionBreakdown);
      const remTaxSum = round2(newRemainingBreakdown.reduce((s, c) => s + c.tax_amount, 0));
      const cumulativeBreakdown = origBreakdown.map((orig, idx) => ({
        ...orig,
        tax_amount: round2(alreadyRefundedBreakdown[idx].tax_amount + currentReductionBreakdown[idx].tax_amount),
      }));

      return {
        usedItemSnapshots: true,
        origBreakdown,
        alreadyRefundedBreakdown,
        prevRemainingBreakdown,
        currentReductionBreakdown,
        newRemainingBreakdown,
        cumulativeBreakdown,
        prevRemTaxSum,
        curTaxSum,
        remTaxSum,
        itemTaxRefundsByOrderItemId,
      };
    }
  }

  const newRemainingBreakdown = nowAllRefunded
    ? origBreakdown.map((orig) => ({ ...orig, tax_amount: 0 }))
    : previousRemaining.subtotal > 0 && newRemainingBase.subtotal < previousRemaining.subtotal
      ? scaleTaxBreakdownProportional(
          prevRemainingBreakdown,
          newRemainingBase.subtotal / previousRemaining.subtotal
        )
      : prevRemainingBreakdown.map((x) => ({ ...x }));

  const currentReductionBreakdown = subtractTaxBreakdowns(prevRemainingBreakdown, newRemainingBreakdown);
  const cumulativeBreakdown = subtractTaxBreakdowns(origBreakdown, newRemainingBreakdown);
  const remTaxSum = round2(newRemainingBreakdown.reduce((s, c) => s + c.tax_amount, 0));
  const curTaxSum = round2(currentReductionBreakdown.reduce((s, c) => s + c.tax_amount, 0));

  return {
    usedItemSnapshots: false,
    origBreakdown,
    alreadyRefundedBreakdown,
    prevRemainingBreakdown,
    currentReductionBreakdown,
    newRemainingBreakdown,
    cumulativeBreakdown,
    prevRemTaxSum,
    curTaxSum,
    remTaxSum,
    itemTaxRefundsByOrderItemId,
  };
}

/**
 * Computes full proportional refund breakdown for an order given:
 *  - existing order record (with original totals + cumulative refunded_* columns)
 *  - `currentRefundSubtotal`: product value being refunded right now (0 for preview-only)
 *  - `isAllRefunded`: true if after this refund zero quantities remain across all items
 *  - `refundItems`: optional array of selected refund line items for per-item multi-tax calculation
 */
function computeOrderRefundSnapshot(order = {}, options = {}) {
  const { currentRefundSubtotal = 0, isAllRefunded = false, refundItems = null } = options;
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

  // Multi-tax override using stored order/order_item snapshots when order.tax_breakdown is present
  const multiTax = computeMultiTaxRefundDetails({
    order,
    original,
    deductionMode,
    prevAlreadyAllRefunded,
    nowAllRefunded,
    previousRemaining,
    newRemainingBase: newRemaining,
    refundItems,
  });

  let effectivePrevRemaining = previousRemaining;
  let effectiveAlreadyRefunded = alreadyRefunded;
  let effectiveNewRemaining = newRemaining;
  let effectiveCumulativeRefunded = cumulativeRefunded;

  if (multiTax) {
    const rebuildSummaryWithTax = (baseSum, taxAmt, isZero = false) => {
      if (isZero) {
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
      const inclGst = round2(baseSum.taxable_subtotal + taxAmt);
      const fin =
        deductionMode === 'before_gst'
          ? inclGst
          : round2(Math.max(0, inclGst - baseSum.coupon_amount));
      return {
        ...baseSum,
        tax_amount: taxAmt,
        total_incl_gst: inclGst,
        final_total: fin,
      };
    };

    const prevTaxTotal = multiTax.prevRemTaxSum;
    effectivePrevRemaining = prevAlreadyAllRefunded
      ? rebuildSummaryWithTax(previousRemaining, 0, true)
      : rebuildSummaryWithTax(previousRemaining, prevTaxTotal, false);
    effectiveAlreadyRefunded = diffSummary(original, effectivePrevRemaining);

    if (curSub <= 0.0001 && !isAllRefunded) {
      effectiveNewRemaining = effectivePrevRemaining;
    } else if (nowAllRefunded) {
      effectiveNewRemaining = rebuildSummaryWithTax(newRemaining, 0, true);
    } else {
      effectiveNewRemaining = rebuildSummaryWithTax(newRemaining, multiTax.remTaxSum, false);
    }
    effectiveCumulativeRefunded = diffSummary(original, effectiveNewRemaining);
  }

  // Current transaction delta = effectivePrevRemaining - effectiveNewRemaining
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
          subtotal: round2(Math.max(0, effectivePrevRemaining.subtotal - effectiveNewRemaining.subtotal)),
          discount_amount: round2(
            Math.max(0, effectivePrevRemaining.discount_amount - effectiveNewRemaining.discount_amount)
          ),
          coupon_amount: round2(
            Math.max(0, effectivePrevRemaining.coupon_amount - effectiveNewRemaining.coupon_amount)
          ),
          taxable_subtotal: round2(
            Math.max(0, effectivePrevRemaining.taxable_subtotal - effectiveNewRemaining.taxable_subtotal)
          ),
          tax_amount: round2(Math.max(0, effectivePrevRemaining.tax_amount - effectiveNewRemaining.tax_amount)),
          total_incl_gst: round2(
            Math.max(0, effectivePrevRemaining.total_incl_gst - effectiveNewRemaining.total_incl_gst)
          ),
          final_total: round2(
            Math.max(0, effectivePrevRemaining.final_total - effectiveNewRemaining.final_total)
          ),
        };

  return {
    deduction_mode: deductionMode,
    tax_percentage: taxPercentage,
    original,
    already_refunded: effectiveAlreadyRefunded,
    previous_remaining: effectivePrevRemaining,
    current_reduction: currentReduction,
    new_remaining: effectiveNewRemaining,
    cumulative_refunded: effectiveCumulativeRefunded,
    ...(multiTax
      ? {
          original_tax_breakdown: multiTax.origBreakdown,
          already_refunded_tax_breakdown: multiTax.alreadyRefundedBreakdown,
          previous_remaining_tax_breakdown: multiTax.prevRemainingBreakdown,
          current_reduction_tax_breakdown:
            curSub <= 0.0001 && !isAllRefunded
              ? multiTax.origBreakdown.map((orig) => ({ ...orig, tax_amount: 0 }))
              : multiTax.currentReductionBreakdown,
          new_remaining_tax_breakdown:
            curSub <= 0.0001 && !isAllRefunded
              ? multiTax.prevRemainingBreakdown
              : multiTax.newRemainingBreakdown,
          cumulative_refunded_tax_breakdown:
            curSub <= 0.0001 && !isAllRefunded
              ? multiTax.alreadyRefundedBreakdown
              : multiTax.cumulativeBreakdown,
          item_tax_refunds: multiTax.itemTaxRefundsByOrderItemId,
        }
      : {
          original_tax_breakdown: [],
          already_refunded_tax_breakdown: [],
          previous_remaining_tax_breakdown: [],
          current_reduction_tax_breakdown: [],
          new_remaining_tax_breakdown: [],
          cumulative_refunded_tax_breakdown: [],
          item_tax_refunds: {},
        }),
  };
}

module.exports = {
  round2,
  resolveDeductionMode,
  extractOriginalSummary,
  computeRemainingSummaryAt,
  computeOrderRefundSnapshot,
  normalizeTaxBreakdownArray,
  scaleTaxBreakdownProportional,
};

