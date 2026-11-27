/**
 * Proportional Refund Calculator (Admin Portal ES Module)
 * Mirrors pos_backend/public/portal/js/refund-calculator.js
 */

export function round2(n) {
  const num = Number(n) || 0;
  return Math.round((num >= 0 ? num + 1e-9 : num - 1e-9) * 100) / 100;
}

function clamp(n, min, max) {
  return Math.max(min, Math.min(max, n));
}

export function computeRoundOff(amount, opts = {}) {
  const orig = round2(Math.max(0, Number(amount) || 0));
  if (!opts.enabled || orig <= 0) {
    return { original_amount: orig, round_off_amount: 0, payable_amount: orig };
  }
  const val = Number(opts.value);
  const stepCents = Math.round((Number.isFinite(val) && val > 0 ? val : 0.05) * 100);
  if (stepCents <= 0) {
    return { original_amount: orig, round_off_amount: 0, payable_amount: orig };
  }
  const cents = Math.round(orig * 100);
  const rem = cents % stepCents;
  if (rem === 0) {
    return { original_amount: orig, round_off_amount: 0, payable_amount: orig };
  }
  const isDown = String(opts.type || 'Round Up').trim().toLowerCase() === 'round down';
  const roundedCents = isDown ? cents - rem : cents + (stepCents - rem);
  return {
    original_amount: orig,
    round_off_amount: round2((roundedCents - cents) / 100),
    payable_amount: round2(roundedCents / 100),
  };
}

function parseOptionalBool(v) {
  if (v === undefined || v === null || v === '') return null;
  if (typeof v === 'boolean') return v;
  if (typeof v === 'number') return v !== 0;
  const s = String(v).trim().toLowerCase();
  if (s === 'true' || s === '1' || s === 'yes') return true;
  if (s === 'false' || s === '0' || s === 'no') return false;
  return null;
}

function resolveOrderRoundOffSettings(order = {}, explicitOpts = null) {
  const rawRo = round2(Number(order.round_off_amount) || 0);
  const hasNonZeroRo = Math.abs(rawRo) > 0.0001;
  const rawOrig = Number(order.original_amount);
  const rawPay = Number(order.payable_amount);
  const rawGrand = Number(order.grand_total);
  const origPre =
    Number.isFinite(rawOrig) && rawOrig > 0
      ? round2(rawOrig)
      : Number.isFinite(rawPay) && rawPay > 0
        ? round2(Math.max(0, rawPay - rawRo))
        : Number.isFinite(rawGrand) && rawGrand >= 0
          ? round2(Math.max(0, rawGrand - rawRo))
          : 0;

  const ordEnabled = parseOptionalBool(order.round_off_enabled);
  const ordType =
    order.round_off_type != null && String(order.round_off_type).trim() !== ''
      ? String(order.round_off_type).trim()
      : null;
  const enabled = hasNonZeroRo
    ? true
    : ordEnabled !== null
      ? ordEnabled
      : Boolean(ordType);
  const optType =
    explicitOpts && explicitOpts.type != null && String(explicitOpts.type).trim() !== ''
      ? String(explicitOpts.type).trim()
      : null;
  const roType =
    ordType ||
    (hasNonZeroRo ? (rawRo > 0 ? 'Round Up' : 'Round Down') : optType || 'Round Up');

  const ordVal = Number(order.round_off_value);
  const optVal = explicitOpts ? Number(explicitOpts.value) : NaN;
  let step = 0.05;
  if (Number.isFinite(ordVal) && ordVal > 0) {
    step = ordVal;
  } else if (hasNonZeroRo && origPre > 0) {
    const candidates = [];
    if (Number.isFinite(optVal) && optVal > 0) candidates.push(optVal);
    [0.05, 0.1, 0.25, 0.5, 1.0].forEach((c) => {
      if (!candidates.includes(c)) candidates.push(c);
    });
    let matched = null;
    for (let i = 0; i < candidates.length; i += 1) {
      const trial = computeRoundOff(origPre, { enabled: true, type: roType, value: candidates[i] });
      if (Math.abs(trial.round_off_amount - rawRo) <= 0.001) {
        matched = candidates[i];
        break;
      }
    }
    step = matched !== null ? matched : Number.isFinite(optVal) && optVal > 0 ? optVal : 0.05;
  } else if (Number.isFinite(optVal) && optVal > 0) {
    step = optVal;
  }

  return { enabled, type: roType, value: step };
}

function makeSummaryObj(fields) {
  const s = round2(fields.subtotal || 0);
  const d = round2(fields.discountAmount || 0);
  const c = round2(fields.couponAmount || 0);
  const ts = round2(fields.taxableSubtotal || 0);
  const t = round2(fields.taxAmount || 0);
  const ig = round2(fields.totalInclGst || 0);
  const fin = round2(fields.finalTotal != null ? fields.finalTotal : fields.payableAmount || 0);
  const roAmt = round2(fields.roundOffAmount || 0);
  const origAmt = round2(
    fields.originalAmount != null ? fields.originalAmount : Math.max(0, fin - roAmt)
  );
  const payAmt = round2(fields.payableAmount != null ? fields.payableAmount : fin);
  return {
    subtotal: s,
    discountAmount: d,
    discount_amount: d,
    couponAmount: c,
    coupon_amount: c,
    taxableSubtotal: ts,
    taxable_subtotal: ts,
    taxAmount: t,
    tax_amount: t,
    totalInclGst: ig,
    total_incl_gst: ig,
    originalAmount: origAmt,
    original_amount: origAmt,
    roundOffAmount: roAmt,
    round_off_amount: roAmt,
    payableAmount: payAmt,
    payable_amount: payAmt,
    finalTotal: payAmt,
    final_total: payAmt,
  };
}

function resolveDeductionMode(order = {}) {
  const couponDetails = order.coupon_details;
  const detailsMap = couponDetails && typeof couponDetails === 'object' ? couponDetails : null;
  const explicit =
    order.coupon_deduction_mode || (detailsMap && detailsMap.deduction_mode) || order.deduction_mode;
  if (explicit) {
    const s = String(explicit).trim().toLowerCase();
    if (s === 'before_gst' || s === 'after_gst') return s;
  }
  const cType = order.coupon_type || (detailsMap && detailsMap.coupon_type) || '';
  if (String(cType).trim().toLowerCase() === 'discount') return 'before_gst';
  return 'after_gst';
}

function extractCouponSplitAmounts(order = {}, totalCouponAmount, mode) {
  const total = round2(Math.max(0, Number(totalCouponAmount) || 0));
  if (total <= 0.0001) return { beforeGst: 0, afterGst: 0, mode };
  const rawBefore = Number(order.coupon_before_gst_amount);
  const rawAfter = Number(order.coupon_after_gst_amount);
  if (Number.isFinite(rawBefore) && Number.isFinite(rawAfter) && (rawBefore > 0 || rawAfter > 0)) {
    const b = clamp(round2(rawBefore), 0, total);
    const a = clamp(round2(rawAfter), 0, total);
    if (Math.abs(b + a - total) <= 0.02) {
      return {
        beforeGst: b,
        afterGst: round2(Math.max(0, total - b)),
        mode: b > 0 && a > 0 ? 'mixed' : b > 0 ? 'before_gst' : 'after_gst',
      };
    }
  }
  const list = Array.isArray(order.applied_coupons)
    ? order.applied_coupons
    : Array.isArray(order.coupon_details_list)
      ? order.coupon_details_list
      : null;
  if (list && list.length > 0) {
    let sumB = 0;
    let sumA = 0;
    list.forEach((entry) => {
      if (!entry) return;
      const amt = round2(
        Math.max(
          0,
          Number(
            entry.actual_discount_amount != null
              ? entry.actual_discount_amount
              : entry.coupon_discount_amount
          ) || 0
        )
      );
      const dMode =
        entry.deduction_mode ||
        (String(entry.coupon_type || '').trim().toLowerCase() === 'discount'
          ? 'before_gst'
          : 'after_gst');
      if (dMode === 'before_gst') sumB = round2(sumB + amt);
      else sumA = round2(sumA + amt);
    });
    if (sumB > 0 || sumA > 0) {
      const cb = clamp(sumB, 0, total);
      const ca = round2(Math.max(0, total - cb));
      return {
        beforeGst: cb,
        afterGst: ca,
        mode: cb > 0 && ca > 0 ? 'mixed' : cb > 0 ? 'before_gst' : 'after_gst',
      };
    }
  }
  return mode === 'before_gst'
    ? { beforeGst: total, afterGst: 0, mode: 'before_gst' }
    : { beforeGst: 0, afterGst: total, mode: 'after_gst' };
}

function splitCouponAmountProportional(couponAmt, origBefore, origAfter, fallbackMode) {
  const amt = round2(Math.max(0, Number(couponAmt) || 0));
  if (amt <= 0.0001) return { beforeGst: 0, afterGst: 0 };
  const origTotal = round2((origBefore || 0) + (origAfter || 0));
  if (origTotal <= 0.0001) {
    return fallbackMode === 'before_gst'
      ? { beforeGst: amt, afterGst: 0 }
      : { beforeGst: 0, afterGst: amt };
  }
  if ((origAfter || 0) <= 0.0001) return { beforeGst: amt, afterGst: 0 };
  if ((origBefore || 0) <= 0.0001) return { beforeGst: 0, afterGst: amt };
  const b = clamp(round2(amt * (origBefore / origTotal)), 0, amt);
  return { beforeGst: b, afterGst: round2(Math.max(0, amt - b)) };
}

function extractOriginalSummary(order = {}, deductionMode) {
  let mode = deductionMode || resolveDeductionMode(order);
  const subtotal = round2(Math.max(0, Number(order.subtotal) || 0));
  const discount = round2(Math.max(0, Number(order.discount_amount) || 0));
  const coupon = round2(
    Math.max(
      0,
      Number(
        order.coupon_discount_amount != null ? order.coupon_discount_amount : order.coupon_discount
      ) || 0
    )
  );
  const couponSplit = extractCouponSplitAmounts(order, coupon, mode);
  mode = couponSplit.mode || mode;
  const taxAmount = round2(Math.max(0, Number(order.tax_amount) || 0));
  const taxPercentage = round2(Math.max(0, Number(order.tax_percentage) || 0));
  const taxableSubtotal = round2(Math.max(0, subtotal - discount - couponSplit.beforeGst));
  const totalInclGst = round2(taxableSubtotal + taxAmount);
  const preRoundFallback = round2(Math.max(0, totalInclGst - couponSplit.afterGst));

  const rawRo = round2(Number(order.round_off_amount) || 0);
  const rawPay = Number(order.payable_amount);
  const rawGrand = Number(order.grand_total);
  const rawOrig = Number(order.original_amount);

  const payableAmount =
    order.payable_amount != null && Number.isFinite(rawPay) && rawPay > 0
      ? round2(rawPay)
      : order.grand_total != null && Number.isFinite(rawGrand) && rawGrand >= 0
        ? round2(rawGrand)
        : round2(Math.max(0, preRoundFallback + rawRo));

  const originalAmount =
    order.original_amount != null && Number.isFinite(rawOrig) && rawOrig > 0
      ? round2(rawOrig)
      : Math.abs(rawRo) > 0.0001
        ? round2(Math.max(0, payableAmount - rawRo))
        : preRoundFallback;

  const roundOffAmount =
    Math.abs(rawRo) > 0.0001 ? rawRo : round2(payableAmount - originalAmount);

  return {
    deductionMode: mode,
    taxPercentage,
    beforeGstCouponAmount: couponSplit.beforeGst,
    afterGstCouponAmount: couponSplit.afterGst,
    summary: makeSummaryObj({
      subtotal,
      discountAmount: discount,
      couponAmount: coupon,
      taxableSubtotal,
      taxAmount,
      totalInclGst,
      originalAmount,
      roundOffAmount,
      payableAmount,
      finalTotal: payableAmount,
    }),
  };
}

function computeRemainingAt(params) {
  const {
    original,
    taxPercentage,
    deductionMode,
    beforeGstCouponAmount = 0,
    afterGstCouponAmount = 0,
    refundedSubtotal,
    isAllRefunded,
    roundOffSettings = null,
  } = params;

  const s0 = original.subtotal;
  const d0 = original.discountAmount != null ? original.discountAmount : original.discount_amount || 0;
  const c0 = original.couponAmount != null ? original.couponAmount : original.coupon_amount || 0;
  const clampedR = clamp(round2(refundedSubtotal), 0, s0);

  if (isAllRefunded || s0 <= 0 || clampedR >= s0 - 0.001) {
    return makeSummaryObj({
      subtotal: 0,
      discountAmount: 0,
      couponAmount: 0,
      taxableSubtotal: 0,
      taxAmount: 0,
      totalInclGst: 0,
      originalAmount: 0,
      roundOffAmount: 0,
      payableAmount: 0,
      finalTotal: 0,
    });
  }

  if (clampedR <= 0.0001) return { ...original };

  const ratio = clampedR / s0;
  const remSubtotal = round2(Math.max(0, s0 - clampedR));
  const remDiscount = round2(Math.max(0, d0 - (d0 > 0 ? round2(ratio * d0) : 0)));
  const remCoupon = round2(Math.max(0, c0 - (c0 > 0 ? round2(ratio * c0) : 0)));
  const remSplit = splitCouponAmountProportional(
    remCoupon,
    beforeGstCouponAmount,
    afterGstCouponAmount,
    deductionMode
  );

  const remTaxable = round2(Math.max(0, remSubtotal - remDiscount - remSplit.beforeGst));
  const remTax = round2(remTaxable * (taxPercentage / 100.0));
  const remTotalInclGst = round2(remTaxable + remTax);
  const remPreRound = round2(Math.max(0, remTotalInclGst - remSplit.afterGst));
  const ro = computeRoundOff(remPreRound, roundOffSettings);

  return makeSummaryObj({
    subtotal: remSubtotal,
    discountAmount: remDiscount,
    couponAmount: remCoupon,
    taxableSubtotal: remTaxable,
    taxAmount: remTax,
    totalInclGst: remTotalInclGst,
    originalAmount: ro.original_amount,
    roundOffAmount: ro.round_off_amount,
    payableAmount: ro.payable_amount,
    finalTotal: ro.payable_amount,
  });
}

function diff(higher, lower) {
  const hDisc = higher.discountAmount ?? higher.discount_amount ?? 0;
  const lDisc = lower.discountAmount ?? lower.discount_amount ?? 0;
  const hCoup = higher.couponAmount ?? higher.coupon_amount ?? 0;
  const lCoup = lower.couponAmount ?? lower.coupon_amount ?? 0;
  const hTaxable = higher.taxableSubtotal ?? higher.taxable_subtotal ?? 0;
  const lTaxable = lower.taxableSubtotal ?? lower.taxable_subtotal ?? 0;
  const hTax = higher.taxAmount ?? higher.tax_amount ?? 0;
  const lTax = lower.taxAmount ?? lower.tax_amount ?? 0;
  const hIncl = higher.totalInclGst ?? higher.total_incl_gst ?? 0;
  const lIncl = lower.totalInclGst ?? lower.total_incl_gst ?? 0;
  const hFinal = higher.finalTotal ?? higher.final_total ?? 0;
  const lFinal = lower.finalTotal ?? lower.final_total ?? 0;
  const hOrig = higher.originalAmount ?? higher.original_amount ?? hFinal;
  const lOrig = lower.originalAmount ?? lower.original_amount ?? lFinal;
  const hRo = higher.roundOffAmount ?? higher.round_off_amount ?? 0;
  const lRo = lower.roundOffAmount ?? lower.round_off_amount ?? 0;
  const hPay = higher.payableAmount ?? higher.payable_amount ?? hFinal;
  const lPay = lower.payableAmount ?? lower.payable_amount ?? lFinal;

  return makeSummaryObj({
    subtotal: round2(higher.subtotal - lower.subtotal),
    discountAmount: round2(hDisc - lDisc),
    couponAmount: round2(hCoup - lCoup),
    taxableSubtotal: round2(hTaxable - lTaxable),
    taxAmount: round2(hTax - lTax),
    totalInclGst: round2(hIncl - lIncl),
    originalAmount: round2(hOrig - lOrig),
    roundOffAmount: round2(hRo - lRo),
    payableAmount: round2(hPay - lPay),
    finalTotal: round2(hPay - lPay),
  });
}

function parseJsonSafe(raw, fallback) {
  if (raw === undefined || raw === null || raw === '') return fallback;
  if (typeof raw === 'object') return raw;
  if (typeof raw === 'string') {
    try {
      return JSON.parse(raw);
    } catch {
      return fallback;
    }
  }
  return fallback;
}

function taxKey(entry) {
  const tid =
    entry && entry.tax_id != null && Number(entry.tax_id) > 0 ? parseInt(entry.tax_id, 10) : null;
  if (tid !== null) return `id:${tid}`;
  const name = String((entry && entry.name) || 'Tax').trim().toLowerCase() || 'tax';
  const pct = Math.round(((Number(entry && entry.percentage) || 0) + 1e-12) * 10000) / 10000;
  return `name:${name}:${pct}`;
}

function normalizeTaxBreakdown(raw) {
  const arr = parseJsonSafe(raw, null);
  if (!Array.isArray(arr)) return [];
  const mergedMap = {};
  const keys = [];
  arr.forEach((e) => {
    if (!e || typeof e !== 'object') return;
    const k = taxKey(e);
    if (!mergedMap[k]) {
      keys.push(k);
      mergedMap[k] = {
        tax_id: e.tax_id != null && Number(e.tax_id) > 0 ? parseInt(e.tax_id, 10) : null,
        name: String(e.name || 'Tax').trim() || 'Tax',
        percentage: Math.round(((Number(e.percentage) || 0) + 1e-12) * 10000) / 10000,
        taxable_amount: round2(Number(e.taxable_amount) || 0),
        tax_amount: round2(Number(e.tax_amount != null ? e.tax_amount : e.refunded_tax_amount || 0)),
        is_default: !!e.is_default,
      };
    } else {
      mergedMap[k].taxable_amount = round2(
        mergedMap[k].taxable_amount + (Number(e.taxable_amount) || 0)
      );
      mergedMap[k].tax_amount = round2(
        mergedMap[k].tax_amount +
          (Number(e.tax_amount != null ? e.tax_amount : e.refunded_tax_amount || 0))
      );
    }
  });
  return keys.map((k) => mergedMap[k]);
}

function scaleTaxBreakdown(base, ratio, targetOverride) {
  if (!Array.isArray(base) || !base.length) return [];
  const totalBase = round2(base.reduce((s, c) => s + (Number(c.tax_amount) || 0), 0));
  const target =
    targetOverride != null
      ? round2(Math.max(0, targetOverride))
      : round2(Math.max(0, totalBase * ratio));
  if (target <= 0 || totalBase <= 0) return base.map((c) => ({ ...c, tax_amount: 0 }));

  const targetPaise = Math.round(target * 100);
  const weights = base.map((c) => Math.max(0, Math.round(round2(c.tax_amount) * 100)));
  const totalWeight = weights.reduce((s, v) => s + v, 0);
  if (totalWeight <= 0) return base.map((c) => ({ ...c, tax_amount: 0 }));

  const floors = [];
  const rems = [];
  let used = 0;
  for (let i = 0; i < base.length; i += 1) {
    const prod = targetPaise * weights[i];
    const fl = Math.trunc(prod / totalWeight);
    floors.push(fl);
    rems.push(prod % totalWeight);
    used += fl;
  }
  const leftover = targetPaise - used;
  if (leftover > 0) {
    const order = base
      .map((_, idx) => idx)
      .sort((a, b) => (rems[b] !== rems[a] ? rems[b] - rems[a] : a - b));
    for (let k = 0; k < leftover && k < order.length; k += 1) floors[order[k]] += 1;
  }
  return base.map((c, idx) => ({ ...c, tax_amount: round2(floors[idx] / 100) }));
}

function subtractTaxBreakdown(higher, lower) {
  const lMap = {};
  (lower || []).forEach((x) => {
    const k = taxKey(x);
    lMap[k] = round2((lMap[k] || 0) + (Number(x.tax_amount) || 0));
  });
  return (higher || []).map((h) => {
    const k = taxKey(h);
    return {
      ...h,
      tax_amount: round2(Math.max(0, (Number(h.tax_amount) || 0) - (lMap[k] || 0))),
    };
  });
}

function computeMultiTaxDetails(
  order,
  original,
  prevAlreadyAllRefunded,
  nowAllRefunded,
  previousRemaining,
  newRemaining,
  refundItems
) {
  const origBk = normalizeTaxBreakdown(
    order.original_tax_breakdown && order.original_tax_breakdown.length
      ? order.original_tax_breakdown
      : order.tax_breakdown
  );
  if (!origBk.length) return null;

  const prevStoredBk = normalizeTaxBreakdown(
    order.refunded_tax_breakdown_summary && order.refunded_tax_breakdown_summary.length
      ? order.refunded_tax_breakdown_summary
      : order.refunded_tax_breakdown
  );
  let alreadyBk;
  if (prevStoredBk.length) {
    const pMap = {};
    prevStoredBk.forEach((x) => {
      pMap[taxKey(x)] = x.tax_amount;
    });
    alreadyBk = origBk.map((o) => ({
      ...o,
      tax_amount: clamp(round2(pMap[taxKey(o)] || 0), 0, o.tax_amount),
    }));
  } else if (prevAlreadyAllRefunded) {
    alreadyBk = origBk.map((o) => ({ ...o }));
  } else {
    const prevTaxAmt = clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.taxAmount);
    alreadyBk =
      prevTaxAmt > 0
        ? scaleTaxBreakdown(origBk, 0, prevTaxAmt)
        : origBk.map((o) => ({ ...o, tax_amount: 0 }));
  }

  const prevRemBk = subtractTaxBreakdown(origBk, alreadyBk);
  const prevRemTaxSum = round2(prevRemBk.reduce((s, c) => s + c.tax_amount, 0));
  const reqItems = Array.isArray(refundItems) ? refundItems : [];
  const orderItems = Array.isArray(order.items) ? order.items : [];

  if (!nowAllRefunded && reqItems.length > 0 && orderItems.length > 0) {
    const oiMap = {};
    orderItems.forEach((oi) => {
      if (oi && oi.id != null) oiMap[Number(oi.id)] = oi;
    });
    const accumByKey = {};
    let hasAny = false;
    let allSnap = true;
    for (let i = 0; i < reqItems.length; i += 1) {
      const ri = reqItems[i];
      const oiId = Number(ri.order_item_id || ri.id);
      const refQty = parseInt(ri.refund_qty != null ? ri.refund_qty : ri.quantity, 10) || 0;
      if (!oiId || refQty <= 0) continue;
      const oi = oiMap[oiId];
      const parsedSnap = parseJsonSafe(oi && oi.tax_breakdown, null);
      const snapTaxes =
        parsedSnap && Array.isArray(parsedSnap.taxes)
          ? parsedSnap.taxes
          : Array.isArray(parsedSnap)
            ? parsedSnap
            : null;
      if (!oi || !snapTaxes) {
        allSnap = false;
        break;
      }
      const origQty = Math.max(1, parseInt(oi.quantity, 10) || 1);
      const prevRefQty = Math.min(origQty, Math.max(0, parseInt(oi.refunded_quantity, 10) || 0));
      const remQtyBefore = Math.max(0, origQty - prevRefQty);
      const clampedQty = Math.min(refQty, remQtyBefore);
      if (clampedQty <= 0) continue;
      const prevItemRefArr = parseJsonSafe(oi.refunded_tax_breakdown, []);
      const prevItemMap = {};
      if (Array.isArray(prevItemRefArr)) {
        prevItemRefArr.forEach((p) => {
          prevItemMap[taxKey(p)] = round2(Number(p.tax_amount) || 0);
        });
      }
      const isFinalUnits = clampedQty >= remQtyBefore;
      snapTaxes.forEach((t) => {
        const k = taxKey(t);
        const origAmt = round2(Math.max(0, Number(t.tax_amount) || 0));
        const prevAmt = clamp(round2(prevItemMap[k] || 0), 0, origAmt);
        const remAmt = round2(Math.max(0, origAmt - prevAmt));
        const curAmt = isFinalUnits
          ? remAmt
          : clamp(round2((origAmt * clampedQty) / origQty), 0, remAmt);
        accumByKey[k] = round2((accumByKey[k] || 0) + curAmt);
        hasAny = true;
      });
    }
    if (allSnap && hasAny) {
      const curRedBk = origBk.map((o, idx) => ({
        ...o,
        tax_amount: clamp(round2(accumByKey[taxKey(o)] || 0), 0, prevRemBk[idx].tax_amount),
      }));
      const newRemBk = subtractTaxBreakdown(prevRemBk, curRedBk);
      const cumBk = origBk.map((o, idx) => ({
        ...o,
        tax_amount: round2(alreadyBk[idx].tax_amount + curRedBk[idx].tax_amount),
      }));
      return {
        origBk,
        alreadyBk,
        prevRemBk,
        curRedBk,
        newRemBk,
        cumBk,
        prevRemTaxSum,
        remTaxSum: round2(newRemBk.reduce((s, c) => s + c.tax_amount, 0)),
      };
    }
  }

  const fallbackNewRem = nowAllRefunded
    ? origBk.map((o) => ({ ...o, tax_amount: 0 }))
    : previousRemaining.subtotal > 0 && newRemaining.subtotal < previousRemaining.subtotal
      ? scaleTaxBreakdown(prevRemBk, newRemaining.subtotal / previousRemaining.subtotal)
      : prevRemBk.map((x) => ({ ...x }));
  const fallbackCurRed = subtractTaxBreakdown(prevRemBk, fallbackNewRem);
  const fallbackCum = subtractTaxBreakdown(origBk, fallbackNewRem);
  return {
    origBk,
    alreadyBk,
    prevRemBk,
    curRedBk: fallbackCurRed,
    newRemBk: fallbackNewRem,
    cumBk: fallbackCum,
    prevRemTaxSum,
    remTaxSum: round2(fallbackNewRem.reduce((s, c) => s + c.tax_amount, 0)),
  };
}

export function computeRefundSnapshot(
  order = {},
  currentRefundSubtotal = 0,
  isAllRefunded = false,
  refundItems = [],
  roundOffSettings = null
) {
  let deductionMode = resolveDeductionMode(order);
  const taxPercentage = round2(Math.max(0, Number(order.tax_percentage) || 0));
  const extracted = extractOriginalSummary(order, deductionMode);
  deductionMode = extracted.deductionMode || deductionMode;
  const origBeforeCoupon = extracted.beforeGstCouponAmount || 0;
  const origAfterCoupon = extracted.afterGstCouponAmount || 0;
  const original = extracted.summary;
  const roSettings = resolveOrderRoundOffSettings(order, roundOffSettings);

  const prevRefSub = clamp(round2(Number(order.refunded_subtotal) || 0), 0, original.subtotal);
  const prevAlreadyAllRefunded =
    order.refund_status === 'Fully Refunded' ||
    (original.subtotal > 0 && prevRefSub >= original.subtotal - 0.001);

  let formulaPrevRemaining = computeRemainingAt({
    original,
    taxPercentage,
    deductionMode,
    beforeGstCouponAmount: origBeforeCoupon,
    afterGstCouponAmount: origAfterCoupon,
    refundedSubtotal: prevRefSub,
    isAllRefunded: prevAlreadyAllRefunded,
    roundOffSettings: roSettings,
  });

  const prevStoredTotal = Number(order.total_refunded_amount) || 0;
  const hasPrevRefund = prevRefSub > 0.001 || prevStoredTotal > 0.001;
  const prevStoredDisc = clamp(
    round2(Number(order.refunded_discount_amount) || 0),
    0,
    original.discountAmount
  );
  const prevStoredCoup = clamp(
    round2(Number(order.refunded_coupon_amount) || 0),
    0,
    original.couponAmount
  );
  const prevStoredTax = clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.taxAmount);
  const prevStoredFinal = clamp(round2(prevStoredTotal), 0, original.finalTotal);

  const curSub = round2(Math.max(0, Number(currentRefundSubtotal) || 0));
  const cumulativeSubtotal = clamp(round2(prevRefSub + curSub), 0, original.subtotal);
  const nowAllRefunded =
    !!isAllRefunded ||
    prevAlreadyAllRefunded ||
    (original.subtotal > 0 && cumulativeSubtotal >= original.subtotal - 0.001);

  const prelimNewRemaining =
    curSub <= 0.0001 && !isAllRefunded
      ? formulaPrevRemaining
      : computeRemainingAt({
          original,
          taxPercentage,
          deductionMode,
          beforeGstCouponAmount: origBeforeCoupon,
          afterGstCouponAmount: origAfterCoupon,
          refundedSubtotal: cumulativeSubtotal,
          isAllRefunded: nowAllRefunded,
          roundOffSettings: roSettings,
        });

  const multiTax = computeMultiTaxDetails(
    order,
    original,
    prevAlreadyAllRefunded,
    nowAllRefunded,
    formulaPrevRemaining,
    prelimNewRemaining,
    refundItems
  );

  function rebuildSummaryWithTax(baseSum, taxAmt, isZero) {
    if (isZero) {
      return makeSummaryObj({
        subtotal: 0,
        discountAmount: 0,
        couponAmount: 0,
        taxableSubtotal: 0,
        taxAmount: 0,
        totalInclGst: 0,
        originalAmount: 0,
        roundOffAmount: 0,
        payableAmount: 0,
        finalTotal: 0,
      });
    }
    const tSub = baseSum.taxableSubtotal ?? baseSum.taxable_subtotal ?? 0;
    const cAmt = baseSum.couponAmount ?? baseSum.coupon_amount ?? 0;
    const cSplit = splitCouponAmountProportional(cAmt, origBeforeCoupon, origAfterCoupon, deductionMode);
    const incl = round2(tSub + taxAmt);
    const preRo = round2(Math.max(0, incl - cSplit.afterGst));
    const ro = computeRoundOff(preRo, roSettings);
    return makeSummaryObj({
      subtotal: baseSum.subtotal,
      discountAmount: baseSum.discountAmount ?? baseSum.discount_amount ?? 0,
      couponAmount: cAmt,
      taxableSubtotal: tSub,
      taxAmount: taxAmt,
      totalInclGst: incl,
      originalAmount: ro.original_amount,
      roundOffAmount: ro.round_off_amount,
      payableAmount: ro.payable_amount,
      finalTotal: ro.payable_amount,
    });
  }

  if (multiTax && !prevAlreadyAllRefunded) {
    formulaPrevRemaining =
      prevRefSub <= 0.0001
        ? { ...original }
        : rebuildSummaryWithTax(formulaPrevRemaining, multiTax.prevRemTaxSum, false);
  }

  const formulaPrevCum = diff(original, formulaPrevRemaining);
  const storedMatchesFormula =
    !hasPrevRefund ||
    (Math.abs(prevStoredFinal - formulaPrevCum.finalTotal) <= 0.02 &&
      Math.abs(prevStoredCoup - formulaPrevCum.couponAmount) <= 0.02);

  let previousRemaining;
  if (storedMatchesFormula) {
    previousRemaining = formulaPrevRemaining;
  } else if (prevAlreadyAllRefunded) {
    previousRemaining = rebuildSummaryWithTax({}, 0, true);
  } else {
    const remSub = round2(Math.max(0, original.subtotal - prevRefSub));
    const remDisc = round2(Math.max(0, original.discountAmount - prevStoredDisc));
    const remCoup = round2(Math.max(0, original.couponAmount - prevStoredCoup));
    const remCoupSplit = splitCouponAmountProportional(
      remCoup,
      origBeforeCoupon,
      origAfterCoupon,
      deductionMode
    );
    const remTax = multiTax
      ? multiTax.prevRemTaxSum
      : round2(Math.max(0, original.taxAmount - prevStoredTax));
    const remTaxable = round2(Math.max(0, remSub - remDisc - remCoupSplit.beforeGst));
    const remInclGst = round2(remTaxable + remTax);
    const remPreRo = round2(Math.max(0, remInclGst - remCoupSplit.afterGst));
    const remRo = computeRoundOff(remPreRo, roSettings);
    previousRemaining = makeSummaryObj({
      subtotal: remSub,
      discountAmount: remDisc,
      couponAmount: remCoup,
      taxableSubtotal: remTaxable,
      taxAmount: remTax,
      totalInclGst: remInclGst,
      originalAmount: remRo.original_amount,
      roundOffAmount: roSettings.enabled ? remRo.round_off_amount : 0,
      payableAmount: roSettings.enabled
        ? remRo.payable_amount
        : round2(Math.max(0, original.finalTotal - prevStoredFinal)),
      finalTotal: roSettings.enabled
        ? remRo.payable_amount
        : round2(Math.max(0, original.finalTotal - prevStoredFinal)),
    });
  }

  const alreadyRefunded = diff(original, previousRemaining);
  const newRemaining =
    curSub <= 0.0001 && !isAllRefunded
      ? previousRemaining
      : multiTax
        ? rebuildSummaryWithTax(
            prelimNewRemaining,
            nowAllRefunded ? 0 : multiTax.remTaxSum,
            nowAllRefunded
          )
        : prelimNewRemaining;

  const cumulativeRefunded = diff(original, newRemaining);
  const currentReduction =
    curSub <= 0.0001 && !isAllRefunded
      ? makeSummaryObj({
          subtotal: 0,
          discountAmount: 0,
          couponAmount: 0,
          taxableSubtotal: 0,
          taxAmount: 0,
          totalInclGst: 0,
          originalAmount: 0,
          roundOffAmount: 0,
          payableAmount: 0,
          finalTotal: 0,
        })
      : makeSummaryObj({
          subtotal: round2(Math.max(0, previousRemaining.subtotal - newRemaining.subtotal)),
          discountAmount: round2(
            Math.max(0, (previousRemaining.discountAmount || 0) - (newRemaining.discountAmount || 0))
          ),
          couponAmount: round2(
            Math.max(0, (previousRemaining.couponAmount || 0) - (newRemaining.couponAmount || 0))
          ),
          taxableSubtotal: round2(
            Math.max(0, (previousRemaining.taxableSubtotal || 0) - (newRemaining.taxableSubtotal || 0))
          ),
          taxAmount: round2(
            Math.max(0, (previousRemaining.taxAmount || 0) - (newRemaining.taxAmount || 0))
          ),
          totalInclGst: round2(
            Math.max(0, (previousRemaining.totalInclGst || 0) - (newRemaining.totalInclGst || 0))
          ),
          originalAmount: round2(
            Math.max(0, (previousRemaining.originalAmount || 0) - (newRemaining.originalAmount || 0))
          ),
          roundOffAmount: round2(
            (previousRemaining.roundOffAmount || 0) - (newRemaining.roundOffAmount || 0)
          ),
          payableAmount: round2(
            Math.max(0, (previousRemaining.payableAmount || 0) - (newRemaining.payableAmount || 0))
          ),
          finalTotal: round2(
            Math.max(0, (previousRemaining.finalTotal || 0) - (newRemaining.finalTotal || 0))
          ),
        });

  return {
    deductionMode,
    taxPercentage,
    isBeforeGst: deductionMode === 'before_gst',
    isAfterGst: deductionMode !== 'before_gst',
    roundOffEnabled: roSettings.enabled,
    roundOffType: roSettings.enabled ? roSettings.type : null,
    roundOffValue: roSettings.value,
    original,
    alreadyRefunded,
    previousRemaining,
    currentReduction,
    newRemaining,
    cumulativeRefunded,
    originalTaxBreakdown: multiTax ? multiTax.origBk : [],
    alreadyRefundedTaxBreakdown: multiTax ? multiTax.alreadyBk : [],
    previousRemainingTaxBreakdown: multiTax ? multiTax.prevRemBk : [],
    currentReductionTaxBreakdown: multiTax
      ? curSub <= 0.0001 && !isAllRefunded
        ? multiTax.origBk.map((o) => ({ ...o, tax_amount: 0 }))
        : multiTax.curRedBk
      : [],
    newRemainingTaxBreakdown: multiTax
      ? curSub <= 0.0001 && !isAllRefunded
        ? multiTax.prevRemBk
        : multiTax.newRemBk
      : [],
    cumulativeRefundedTaxBreakdown: multiTax ? multiTax.cumBk : [],
  };
}
