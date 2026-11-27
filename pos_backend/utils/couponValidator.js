const db = require('../config/db');

const VALID_COUPON_TYPES = ['Discount', 'Promo Code', 'Voucher'];
const VALID_DISCOUNT_TYPES = ['fixed', 'percentage'];
const VALID_STATUSES = ['Active', 'Inactive'];

function round2(num) {
  return Math.round((Number(num || 0) + Number.EPSILON) * 100) / 100;
}

function roundPct(n) {
  const num = Number(n) || 0;
  return Math.round((num + Number.EPSILON) * 10000) / 10000;
}

/**
 * Deterministic largest-remainder allocator in integer paise so
 * sum(allocations) === round2(targetAmount) with zero penny drift.
 */
function allocateProportionalPaise(targetAmount, weights = []) {
  const n = weights.length;
  if (n === 0) return [];
  const targetPaise = Math.max(0, Math.round(round2(targetAmount) * 100));
  if (targetPaise === 0) return new Array(n).fill(0);

  const weightPaise = weights.map((w) => Math.max(0, Math.round(round2(w) * 100)));
  const totalWeight = weightPaise.reduce((s, v) => s + v, 0);
  if (totalWeight <= 0) {
    const base = Math.trunc(targetPaise / n);
    const rem = targetPaise % n;
    return weights.map((_, idx) => round2((base + (idx < rem ? 1 : 0)) / 100));
  }

  const floors = new Array(n);
  const remainders = new Array(n);
  let used = 0;
  for (let i = 0; i < n; i++) {
    const prod = targetPaise * weightPaise[i];
    const fl = Math.trunc(prod / totalWeight);
    floors[i] = fl;
    remainders[i] = prod % totalWeight;
    used += fl;
  }

  const leftover = targetPaise - used;
  if (leftover > 0) {
    const order = Array.from({ length: n }, (_, i) => i).sort((a, b) => {
      if (remainders[b] !== remainders[a]) return remainders[b] - remainders[a];
      return a - b;
    });
    for (let k = 0; k < leftover && k < n; k++) {
      floors[order[k]] += 1;
    }
  }

  return floors.map((p) => round2(p / 100));
}

function computeMultiTaxBreakdown({
  items = null,
  taxableSubtotal = 0,
  fallbackTaxPercentage = 0,
  taxGroup = null,
}) {
  const tSub = round2(Math.max(0, Number(taxableSubtotal) || 0));
  const tPct = roundPct(Math.max(0, Number(fallbackTaxPercentage) || 0));

  const rawGroupTaxes =
    taxGroup && Array.isArray(taxGroup.taxes) && taxGroup.taxes.length > 0
      ? taxGroup.taxes
      : null;

  const groupIdRaw = taxGroup?.id ?? taxGroup?.tax_group_id ?? null;
  const parsedGid =
    groupIdRaw !== null && groupIdRaw !== undefined && String(groupIdRaw).trim() !== ''
      ? parseInt(groupIdRaw, 10)
      : null;
  const activeTaxGroupId = Number.isFinite(parsedGid) && parsedGid > 0 ? parsedGid : null;
  const activeTaxGroupName =
    rawGroupTaxes && taxGroup?.name ? String(taxGroup.name).trim() || null : null;

  const compList = [];
  if (rawGroupTaxes) {
    const seen = new Set();
    for (const rawTax of rawGroupTaxes) {
      if (!rawTax) continue;
      if (String(rawTax.status || 'Active').trim().toLowerCase() === 'inactive') continue;
      const pct = roundPct(Math.max(0, Number(rawTax.percentage) || 0));
      const rawTid = rawTax.tax_id ?? rawTax.id;
      const taxId =
        rawTid !== undefined && rawTid !== null && String(rawTid).trim() !== '' && Number(rawTid) > 0
          ? parseInt(rawTid, 10)
          : null;
      const taxName = String(rawTax.name || 'Tax').trim() || 'Tax';
      const compKey = taxId !== null ? `id:${taxId}` : `custom:${taxName.toLowerCase()}:${pct}`;
      if (seen.has(compKey)) continue;
      seen.add(compKey);
      compList.push({
        tax_id: taxId,
        name: taxName,
        percentage: pct,
        is_default: Boolean(rawTax.is_default),
      });
    }
  } else if (tPct > 0) {
    compList.push({
      tax_id: null,
      name: 'Tax',
      percentage: tPct,
      is_default: true,
    });
  }

  let totalTaxPaise = 0;
  const taxBreakdown = [];
  for (const comp of compList) {
    const compTaxAmount = round2(tSub * (comp.percentage / 100));
    totalTaxPaise += Math.round(compTaxAmount * 100);
    taxBreakdown.push({
      tax_id: comp.tax_id,
      name: comp.name,
      percentage: comp.percentage,
      taxable_amount: tSub,
      tax_amount: compTaxAmount,
      ...(comp.is_default ? { is_default: true } : {}),
    });
  }

  const totalTax = round2(totalTaxPaise / 100);
  const effectiveTaxPercentage = rawGroupTaxes
    ? roundPct(compList.reduce((s, c) => s + c.percentage, 0))
    : tPct;

  let itemBreakdowns = [];
  if (Array.isArray(items) && items.length > 0) {
    const lineTotals = items.map((it) => {
      const qty = Number(it?.quantity ?? 1);
      const price = Number(it?.price ?? it?.unit_price ?? 0);
      const explicit = it?.line_subtotal ?? it?.subtotal ?? it?.total;
      const val = explicit !== undefined && explicit !== null ? Number(explicit) : qty * price;
      return round2(Math.max(0, Number.isFinite(val) ? val : 0));
    });
    const itemTaxables = allocateProportionalPaise(tSub, lineTotals);
    const perItemTaxes = Array.from({ length: items.length }, () => []);

    for (const tb of taxBreakdown) {
      const allocatedPerItem = allocateProportionalPaise(tb.tax_amount, itemTaxables);
      for (let i = 0; i < items.length; i++) {
        perItemTaxes[i].push({
          tax_id: tb.tax_id,
          name: tb.name,
          percentage: tb.percentage,
          taxable_amount: itemTaxables[i],
          tax_amount: allocatedPerItem[i],
          ...(tb.is_default ? { is_default: true } : {}),
        });
      }
    }

    itemBreakdowns = items.map((_, idx) => {
      const taxes = perItemTaxes[idx];
      const totalItemTax = round2(taxes.reduce((s, t) => s + (Number(t.tax_amount) || 0), 0));
      return {
        taxable_amount: itemTaxables[idx],
        total_tax_amount: totalItemTax,
        taxes,
      };
    });
  }

  return {
    taxAmount: totalTax,
    taxBreakdown,
    itemBreakdowns,
    effectiveTaxPercentage,
    taxGroupId: activeTaxGroupId,
    taxGroupName: activeTaxGroupName,
  };
}

function normalizeCouponCode(code) {
  return String(code ?? '').trim().toUpperCase();
}

function normalizeCouponType(raw) {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'discount') return 'Discount';
  if (s === 'promo code' || s === 'promo_code' || s === 'promocode') return 'Promo Code';
  if (s === 'voucher') return 'Voucher';
  return null;
}

function normalizeDiscountType(raw) {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'fixed' || s === 'fixed amount' || s === 'amount') return 'fixed';
  if (s === 'percentage' || s === 'percent' || s === '%') return 'percentage';
  return null;
}

function getDeductionMode(couponType) {
  return couponType === 'Discount' ? 'before_gst' : 'after_gst';
}

function toYmd(val) {
  if (!val) return '';
  if (val instanceof Date) {
    if (isNaN(val.getTime())) return '';
    const y = val.getFullYear();
    const m = String(val.getMonth() + 1).padStart(2, '0');
    const d = String(val.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }
  const str = String(val).trim();
  const match = str.match(/^(\d{4}-\d{2}-\d{2})/);
  return match ? match[1] : '';
}

function parseTimeToSeconds(val) {
  if (!val && val !== 0) return null;
  const str = String(val).trim();
  const match = str.match(/^(\d{1,2}):(\d{2})(?::(\d{2}))?$/);
  if (!match) return null;
  const hh = parseInt(match[1], 10);
  const mm = parseInt(match[2], 10);
  const ss = match[3] !== undefined ? parseInt(match[3], 10) : 0;
  if (hh < 0 || hh > 23 || mm < 0 || mm > 59 || ss < 0 || ss > 59) return null;
  return {
    seconds: hh * 3600 + mm * 60 + ss,
    hms: `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}:${String(ss).padStart(2, '0')}`,
    hm: `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}`,
  };
}

function getLocalDateParts(now = new Date()) {
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  const hh = now.getHours();
  const mm = now.getMinutes();
  const ss = now.getSeconds();
  return {
    ymd: `${y}-${m}-${d}`,
    hms: `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}:${String(ss).padStart(2, '0')}`,
    seconds: hh * 3600 + mm * 60 + ss,
  };
}

function formatCouponRow(row) {
  if (!row) return null;
  const startDate = toYmd(row.start_date);
  const endDate = toYmd(row.end_date);
  const startTimeParsed = parseTimeToSeconds(row.start_time);
  const endTimeParsed = parseTimeToSeconds(row.end_time);
  const totalQty = parseInt(row.total_quantity, 10) || 0;
  const redeemedQty = parseInt(row.redeemed_quantity, 10) || 0;
  return {
    id: row.id,
    business_id: String(row.business_id || '100'),
    coupon_name: row.coupon_name,
    coupon_code: row.coupon_code,
    coupon_type: row.coupon_type,
    discount_type: row.discount_type,
    discount_value: round2(row.discount_value),
    min_purchase_amount: round2(row.min_purchase_amount),
    min_quantity: parseInt(row.min_quantity, 10) || 1,
    total_quantity: totalQty,
    redeemed_quantity: redeemedQty,
    remaining_quantity: Math.max(0, totalQty - redeemedQty),
    deduction_mode: getDeductionMode(row.coupon_type),
    start_date: startDate,
    end_date: endDate,
    start_time: startTimeParsed ? startTimeParsed.hms : String(row.start_time || ''),
    end_time: endTimeParsed ? endTimeParsed.hms : String(row.end_time || ''),
    status: row.status,
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

/**
 * Computes the manual/normal discount amount already applied in the POS cart.
 */
function computeNormalDiscount(subtotal, discountType = 'none', discountValue = 0) {
  const s = round2(Math.max(0, subtotal));
  const val = Math.max(0, Number(discountValue) || 0);
  if (discountType === 'fixed') {
    return round2(Math.min(s, val));
  }
  if (discountType === 'percentage') {
    return round2(Math.min(s, s * (val / 100)));
  }
  return 0;
}

/**
 * Computes the raw coupon discount amount for the cart subtotal.
 * Does not clamp silently against remaining eligible amount so exceeding
 * combined discounts are rejected explicitly per validation rules.
 */
function computeCouponDiscountAmount(subtotal, coupon) {
  const s = round2(Math.max(0, subtotal));
  if (!coupon) return 0;
  const val = Math.max(0, Number(coupon.discount_value) || 0);
  if (coupon.discount_type === 'fixed') {
    return round2(val);
  }
  if (coupon.discount_type === 'percentage') {
    return round2(s * (val / 100));
  }
  return 0;
}

/**
 * Authoritative GST & Grand Total calculation supporting:
 * - Coupon Type 'Discount' -> Deduct Before GST
 * - Coupon Type 'Voucher' / 'Promo Code' -> Deduct After GST
 */
function computeOrderTotals({
  subtotal = 0,
  normalDiscountType = 'none',
  normalDiscountValue = 0,
  normalDiscountAmountOverride = null,
  taxPercentage = 5.0,
  taxGroup = null,
  coupon = null,
  items = null,
}) {
  const s = round2(Math.max(0, subtotal));
  const dNorm = normalDiscountAmountOverride !== null && normalDiscountAmountOverride !== undefined
    ? round2(Math.min(s, Math.max(0, normalDiscountAmountOverride)))
    : computeNormalDiscount(s, normalDiscountType, normalDiscountValue);
  const remainingEligible = round2(Math.max(0, s - dNorm));
  const tPct = round2(Math.max(0, Number(taxPercentage) || 0));

  if (!coupon) {
    const taxableSubtotal = remainingEligible;
    const taxCalc = computeMultiTaxBreakdown({ items, taxableSubtotal, fallbackTaxPercentage: tPct, taxGroup });
    const taxAmount = taxCalc.taxAmount;
    const totalIncludingGst = round2(taxableSubtotal + taxAmount);
    return {
      subtotal: s,
      normal_discount_amount: dNorm,
      remaining_eligible_amount: remainingEligible,
      coupon_discount_amount: 0,
      deduction_mode: null,
      taxable_subtotal: taxableSubtotal,
      tax_group_id: taxCalc.taxGroupId,
      tax_group_name: taxCalc.taxGroupName,
      tax_percentage: taxCalc.effectiveTaxPercentage,
      tax_amount: taxAmount,
      tax_breakdown: taxCalc.taxBreakdown,
      item_tax_breakdowns: taxCalc.itemBreakdowns,
      total_including_gst: totalIncludingGst,
      grand_total: totalIncludingGst,
    };
  }

  const deductionMode = getDeductionMode(coupon.coupon_type ?? coupon.couponType);
  const dCoupon = computeCouponDiscountAmount(s, coupon);

  if (deductionMode === 'before_gst') {
    // Deduct normal discount + coupon discount BEFORE calculating GST
    const taxableSubtotal = round2(Math.max(0, s - dNorm - dCoupon));
    const taxCalc = computeMultiTaxBreakdown({ items, taxableSubtotal, fallbackTaxPercentage: tPct, taxGroup });
    const taxAmount = taxCalc.taxAmount;
    const totalIncludingGst = round2(taxableSubtotal + taxAmount);
    return {
      subtotal: s,
      normal_discount_amount: dNorm,
      remaining_eligible_amount: remainingEligible,
      coupon_discount_amount: dCoupon,
      deduction_mode: deductionMode,
      taxable_subtotal: taxableSubtotal,
      tax_group_id: taxCalc.taxGroupId,
      tax_group_name: taxCalc.taxGroupName,
      tax_percentage: taxCalc.effectiveTaxPercentage,
      tax_amount: taxAmount,
      tax_breakdown: taxCalc.taxBreakdown,
      item_tax_breakdowns: taxCalc.itemBreakdowns,
      total_including_gst: totalIncludingGst,
      grand_total: totalIncludingGst,
    };
  }

  // 'after_gst': Voucher / Promo Code -> calculate GST after normal discount, then deduct coupon
  const taxableSubtotal = remainingEligible;
  const taxCalc = computeMultiTaxBreakdown({ items, taxableSubtotal, fallbackTaxPercentage: tPct, taxGroup });
  const taxAmount = taxCalc.taxAmount;
  const totalIncludingGst = round2(taxableSubtotal + taxAmount);
  const grandTotal = round2(Math.max(0, totalIncludingGst - dCoupon));

  return {
    subtotal: s,
    normal_discount_amount: dNorm,
    remaining_eligible_amount: remainingEligible,
    coupon_discount_amount: dCoupon,
    deduction_mode: deductionMode,
    taxable_subtotal: taxableSubtotal,
    tax_group_id: taxCalc.taxGroupId,
    tax_group_name: taxCalc.taxGroupName,
    tax_percentage: taxCalc.effectiveTaxPercentage,
    tax_amount: taxAmount,
    tax_breakdown: taxCalc.taxBreakdown,
    item_tax_breakdowns: taxCalc.itemBreakdowns,
    total_including_gst: totalIncludingGst,
    grand_total: grandTotal,
  };
}

/**
 * Pure validation of all 8 coupon conditions + combined Normal Discount validation.
 */
function evaluateCouponEligibility({
  coupon,
  enteredCode = null,
  subtotal = 0,
  totalQuantity = 0,
  normalDiscountAmount = 0,
  now = new Date(),
}) {
  if (!coupon) {
    return {
      ok: false,
      statusCode: 404,
      error_code: 'COUPON_NOT_FOUND',
      title: 'Invalid Coupon',
      message: 'Coupon code not found.',
    };
  }

  const formatted = coupon.deduction_mode ? coupon : formatCouponRow(coupon);

  // Check 7: Code match
  if (enteredCode !== null && enteredCode !== undefined) {
    const cleanEntered = normalizeCouponCode(enteredCode);
    const cleanConfig = normalizeCouponCode(formatted.coupon_code);
    if (!cleanEntered || cleanEntered !== cleanConfig) {
      return {
        ok: false,
        statusCode: 400,
        error_code: 'COUPON_CODE_MISMATCH',
        title: 'Invalid Coupon Code',
        message: 'Entered coupon code does not match the configured coupon code.',
      };
    }
  }

  // Check 1 & 8: Status must be Active
  if (formatted.status !== 'Active') {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'COUPON_INACTIVE',
      title: 'Coupon Unavailable',
      message: `Coupon "${formatted.coupon_name}" is currently inactive or disabled.`,
    };
  }

  // Check 2 & 8: Date window
  const nowParts = getLocalDateParts(now);
  if (formatted.start_date && nowParts.ymd < formatted.start_date) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'COUPON_NOT_STARTED',
      title: 'Coupon Not Active Yet',
      message: `Coupon "${formatted.coupon_name}" becomes active on ${formatted.start_date}.`,
    };
  }
  if (formatted.end_date && nowParts.ymd > formatted.end_date) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'COUPON_EXPIRED',
      title: 'Coupon Expired',
      message: `Coupon "${formatted.coupon_name}" expired on ${formatted.end_date}.`,
    };
  }

  // Check 3: Daily time window
  const startParsed = parseTimeToSeconds(formatted.start_time);
  const endParsed = parseTimeToSeconds(formatted.end_time);
  if (startParsed && endParsed) {
    const inWindow = startParsed.seconds <= endParsed.seconds
      ? (nowParts.seconds >= startParsed.seconds && nowParts.seconds <= endParsed.seconds)
      : (nowParts.seconds >= startParsed.seconds || nowParts.seconds <= endParsed.seconds);
    if (!inWindow) {
      return {
        ok: false,
        statusCode: 400,
        error_code: 'COUPON_TIME_INVALID',
        title: 'Coupon Outside Valid Hours',
        message: `Coupon "${formatted.coupon_name}" is valid only between ${startParsed.hm} and ${endParsed.hm}.`,
      };
    }
  }

  // Check 6: Remaining quantity must be available
  const remainingQty = Math.max(0, formatted.total_quantity - formatted.redeemed_quantity);
  if (remainingQty <= 0) {
    return {
      ok: false,
      statusCode: 409,
      error_code: 'COUPON_OUT_OF_STOCK',
      title: 'Coupon Limit Reached',
      message: `Coupon "${formatted.coupon_name}" has no remaining redemptions available.`,
    };
  }

  // Check 4: Minimum purchase amount (checked against cart subtotal)
  const s = round2(Math.max(0, subtotal));
  if (s < formatted.min_purchase_amount) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'MIN_PURCHASE_NOT_MET',
      title: 'Minimum Purchase Required',
      message: `Minimum cart subtotal of ₹${formatted.min_purchase_amount.toFixed(2)} is required for coupon "${formatted.coupon_name}" (current subtotal: ₹${s.toFixed(2)}).`,
    };
  }

  // Check 5: Minimum quantity
  const qty = parseInt(totalQuantity, 10) || 0;
  if (qty < formatted.min_quantity) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'MIN_QUANTITY_NOT_MET',
      title: 'Minimum Quantity Required',
      message: `At least ${formatted.min_quantity} product(s) are required in the cart for coupon "${formatted.coupon_name}" (current quantity: ${qty}).`,
    };
  }

  // Combined discount check against existing normal discount
  const dNorm = round2(Math.min(s, Math.max(0, normalDiscountAmount)));
  const remainingEligible = round2(Math.max(0, s - dNorm));
  const couponDiscountAmount = computeCouponDiscountAmount(s, formatted);

  if (couponDiscountAmount <= 0) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'INVALID_DISCOUNT_AMOUNT',
      title: 'Unable to Apply Coupon',
      message: 'This coupon yields a ₹0.00 discount for the current cart.',
    };
  }

  if (couponDiscountAmount > remainingEligible) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'EXCEEDS_REMAINING_AFTER_DISCOUNT',
      title: 'Unable to Apply Coupon',
      message:
        'The coupon discount exceeds the remaining eligible amount after the existing discount.\n\nPlease reduce the normal discount or select another coupon.',
      remaining_eligible_amount: remainingEligible,
      existing_discount_amount: dNorm,
      coupon_discount_amount: couponDiscountAmount,
    };
  }

  return {
    ok: true,
    coupon: formatted,
    coupon_discount_amount: couponDiscountAmount,
    remaining_eligible_amount: remainingEligible,
    deduction_mode: formatted.deduction_mode,
  };
}

/**
 * Loads coupon from DB (with optional FOR UPDATE lock) and evaluates all rules.
 */
async function validateCouponForCart({
  runner = db,
  businessId,
  couponCode = null,
  couponId = null,
  subtotal = 0,
  totalQuantity = 0,
  normalDiscountAmount = 0,
  now = new Date(),
  lockForUpdate = false,
}) {
  const bId = String(businessId || '100').trim();
  const cleanCode = couponCode ? normalizeCouponCode(couponCode) : '';
  const parsedId = couponId != null && String(couponId).trim() !== ''
    ? parseInt(couponId, 10)
    : null;

  if (!cleanCode && (!parsedId || isNaN(parsedId))) {
    return {
      ok: false,
      statusCode: 400,
      error_code: 'COUPON_CODE_REQUIRED',
      title: 'Invalid Coupon',
      message: 'Coupon code is required.',
    };
  }

  const lockSql = lockForUpdate ? ' FOR UPDATE' : '';
  let rows;
  if (parsedId && !isNaN(parsedId)) {
    [rows] = await runner.execute(
      `SELECT * FROM coupons WHERE id = ? AND business_id = ? LIMIT 1${lockSql}`,
      [parsedId, bId]
    );
  } else {
    [rows] = await runner.execute(
      `SELECT * FROM coupons WHERE business_id = ? AND UPPER(TRIM(coupon_code)) = ? LIMIT 1${lockSql}`,
      [bId, cleanCode]
    );
  }

  if (!rows || rows.length === 0) {
    return {
      ok: false,
      statusCode: 404,
      error_code: 'COUPON_NOT_FOUND',
      title: 'Invalid Coupon Code',
      message: 'Invalid coupon code. No matching coupon found.',
    };
  }

  return evaluateCouponEligibility({
    coupon: rows[0],
    enteredCode: cleanCode ? cleanCode : null,
    subtotal,
    totalQuantity,
    normalDiscountAmount,
    now,
  });
}

module.exports = {
  VALID_COUPON_TYPES,
  VALID_DISCOUNT_TYPES,
  VALID_STATUSES,
  round2,
  roundPct,
  allocateProportionalPaise,
  computeMultiTaxBreakdown,
  normalizeCouponCode,
  normalizeCouponType,
  normalizeDiscountType,
  getDeductionMode,
  toYmd,
  parseTimeToSeconds,
  getLocalDateParts,
  formatCouponRow,
  computeNormalDiscount,
  computeCouponDiscountAmount,
  computeOrderTotals,
  evaluateCouponEligibility,
  validateCouponForCart,
};

