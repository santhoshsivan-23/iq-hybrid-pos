/**
 * Proportional Refund Calculator (Portal Client-side)
 * ----------------------------------------------------
 * Mirrors `pos_frontend/lib/utils/refund_calculator.dart` and `pos_backend/utils/refundCalculator.js`.
 * Always computes remaining order amounts from the ORIGINAL order snapshot using
 * the CUMULATIVE refunded product subtotal, so repeated partial refunds never
 * double-deduct discounts or coupons and never drift across refunds.
 */

(function (global) {
  'use strict';

  function round2(n) {
    var num = Number(n) || 0;
    return Math.round((num >= 0 ? num + 1e-9 : num - 1e-9) * 100) / 100;
  }

  function clamp(n, min, max) {
    return Math.max(min, Math.min(max, n));
  }

  function resolveDeductionMode(order) {
    order = order || {};
    var couponDetails = order.coupon_details;
    var detailsMap = (couponDetails && typeof couponDetails === 'object') ? couponDetails : null;

    var explicit =
      order.coupon_deduction_mode ||
      (detailsMap && detailsMap.deduction_mode) ||
      order.deduction_mode;

    if (explicit) {
      var s = String(explicit).trim().toLowerCase();
      if (s === 'before_gst' || s === 'after_gst') return s;
    }

    var cType =
      order.coupon_type ||
      (detailsMap && detailsMap.coupon_type) ||
      '';
    if (String(cType).trim().toLowerCase() === 'discount') {
      return 'before_gst';
    }
    return 'after_gst';
  }

  function extractOriginalSummary(order, deductionMode) {
    order = order || {};
    var mode = deductionMode || resolveDeductionMode(order);
    var subtotal = round2(Math.max(0, Number(order.subtotal) || 0));
    var discount = round2(Math.max(0, Number(order.discount_amount) || 0));
    var coupon = round2(Math.max(0, Number(order.coupon_discount_amount != null ? order.coupon_discount_amount : order.coupon_discount) || 0));
    var taxAmount = round2(Math.max(0, Number(order.tax_amount) || 0));
    var taxPercentage = round2(Math.max(0, Number(order.tax_percentage) || 0));

    var taxableSubtotal =
      mode === 'before_gst'
        ? round2(Math.max(0, subtotal - discount - coupon))
        : round2(Math.max(0, subtotal - discount));

    var totalInclGst = round2(taxableSubtotal + taxAmount);

    var rawGrand = order.grand_total;
    var parsedGrand = Number(rawGrand);
    var finalTotal =
      (rawGrand != null && Number.isFinite(parsedGrand) && parsedGrand >= 0)
        ? round2(parsedGrand)
        : (mode === 'before_gst' ? totalInclGst : round2(Math.max(0, totalInclGst - coupon)));

    return {
      deductionMode: mode,
      taxPercentage: taxPercentage,
      summary: {
        subtotal: subtotal,
        discountAmount: discount,
        discount_amount: discount,
        couponAmount: coupon,
        coupon_amount: coupon,
        taxableSubtotal: taxableSubtotal,
        taxable_subtotal: taxableSubtotal,
        taxAmount: taxAmount,
        tax_amount: taxAmount,
        totalInclGst: totalInclGst,
        total_incl_gst: totalInclGst,
        finalTotal: finalTotal,
        final_total: finalTotal,
      },
    };
  }

  function computeRemainingAt(params) {
    var original = params.original;
    var taxPercentage = params.taxPercentage;
    var deductionMode = params.deductionMode;
    var refundedSubtotal = params.refundedSubtotal;
    var isAllRefunded = !!params.isAllRefunded;

    var s0 = original.subtotal;
    var d0 = original.discountAmount != null ? original.discountAmount : (original.discount_amount || 0);
    var c0 = original.couponAmount != null ? original.couponAmount : (original.coupon_amount || 0);

    var clampedR = clamp(round2(refundedSubtotal), 0, s0);

    if (isAllRefunded || s0 <= 0 || clampedR >= s0 - 0.001) {
      return {
        subtotal: 0,
        discountAmount: 0,
        discount_amount: 0,
        couponAmount: 0,
        coupon_amount: 0,
        taxableSubtotal: 0,
        taxable_subtotal: 0,
        taxAmount: 0,
        tax_amount: 0,
        totalInclGst: 0,
        total_incl_gst: 0,
        finalTotal: 0,
        final_total: 0,
      };
    }

    if (clampedR <= 0.0001) {
      return Object.assign({}, original);
    }

    var ratio = clampedR / s0;
    var remSubtotal = round2(Math.max(0, s0 - clampedR));

    var discReductionCum = d0 > 0 ? round2(ratio * d0) : 0;
    var remDiscount = round2(Math.max(0, d0 - discReductionCum));

    var couponReductionCum = c0 > 0 ? round2(ratio * c0) : 0;
    var remCoupon = round2(Math.max(0, c0 - couponReductionCum));

    if (deductionMode === 'before_gst') {
      var remTaxable = round2(Math.max(0, remSubtotal - remDiscount - remCoupon));
      var remTax = round2(remTaxable * (taxPercentage / 100.0));
      var remTotalInclGst = round2(remTaxable + remTax);
      return {
        subtotal: remSubtotal,
        discountAmount: remDiscount,
        discount_amount: remDiscount,
        couponAmount: remCoupon,
        coupon_amount: remCoupon,
        taxableSubtotal: remTaxable,
        taxable_subtotal: remTaxable,
        taxAmount: remTax,
        tax_amount: remTax,
        totalInclGst: remTotalInclGst,
        total_incl_gst: remTotalInclGst,
        finalTotal: remTotalInclGst,
        final_total: remTotalInclGst,
      };
    }

    var remTaxable2 = round2(Math.max(0, remSubtotal - remDiscount));
    var remTax2 = round2(remTaxable2 * (taxPercentage / 100.0));
    var remTotalInclGst2 = round2(remTaxable2 + remTax2);
    var remFinalTotal2 = round2(Math.max(0, remTotalInclGst2 - remCoupon));

    return {
      subtotal: remSubtotal,
      discountAmount: remDiscount,
      discount_amount: remDiscount,
      couponAmount: remCoupon,
      coupon_amount: remCoupon,
      taxableSubtotal: remTaxable2,
      taxable_subtotal: remTaxable2,
      taxAmount: remTax2,
      tax_amount: remTax2,
      totalInclGst: remTotalInclGst2,
      total_incl_gst: remTotalInclGst2,
      finalTotal: remFinalTotal2,
      final_total: remFinalTotal2,
    };
  }

  function diff(higher, lower) {
    var hDisc = higher.discountAmount != null ? higher.discountAmount : (higher.discount_amount || 0);
    var lDisc = lower.discountAmount != null ? lower.discountAmount : (lower.discount_amount || 0);
    var hCoup = higher.couponAmount != null ? higher.couponAmount : (higher.coupon_amount || 0);
    var lCoup = lower.couponAmount != null ? lower.couponAmount : (lower.coupon_amount || 0);
    var hTaxable = higher.taxableSubtotal != null ? higher.taxableSubtotal : (higher.taxable_subtotal || 0);
    var lTaxable = lower.taxableSubtotal != null ? lower.taxableSubtotal : (lower.taxable_subtotal || 0);
    var hTax = higher.taxAmount != null ? higher.taxAmount : (higher.tax_amount || 0);
    var lTax = lower.taxAmount != null ? lower.taxAmount : (lower.tax_amount || 0);
    var hIncl = higher.totalInclGst != null ? higher.totalInclGst : (higher.total_incl_gst || 0);
    var lIncl = lower.totalInclGst != null ? lower.totalInclGst : (lower.total_incl_gst || 0);
    var hFinal = higher.finalTotal != null ? higher.finalTotal : (higher.final_total || 0);
    var lFinal = lower.finalTotal != null ? lower.finalTotal : (lower.final_total || 0);

    var s = round2(higher.subtotal - lower.subtotal);
    var d = round2(hDisc - lDisc);
    var c = round2(hCoup - lCoup);
    var ts = round2(hTaxable - lTaxable);
    var t = round2(hTax - lTax);
    var ig = round2(hIncl - lIncl);
    var f = round2(hFinal - lFinal);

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
      finalTotal: f,
      final_total: f,
    };
  }

  function parseJsonSafe(raw, fallback) {
    if (raw === undefined || raw === null || raw === '') return fallback;
    if (typeof raw === 'object') return raw;
    if (typeof raw === 'string') {
      try { return JSON.parse(raw); } catch (_) { return fallback; }
    }
    return fallback;
  }

  function taxKey(entry) {
    var tid = entry && entry.tax_id != null && Number(entry.tax_id) > 0 ? parseInt(entry.tax_id, 10) : null;
    if (tid !== null) return 'id:' + tid;
    var name = String((entry && entry.name) || 'Tax').trim().toLowerCase() || 'tax';
    var pct = Math.round(((Number(entry && entry.percentage) || 0) + 1e-12) * 10000) / 10000;
    return 'name:' + name + ':' + pct;
  }

  function normalizeTaxBreakdown(raw) {
    var arr = parseJsonSafe(raw, null);
    if (!Array.isArray(arr)) return [];
    var mergedMap = {};
    var keys = [];
    for (var i = 0; i < arr.length; i++) {
      var e = arr[i];
      if (!e || typeof e !== 'object') continue;
      var k = taxKey(e);
      if (!mergedMap[k]) {
        keys.push(k);
        mergedMap[k] = {
          tax_id: e.tax_id != null && Number(e.tax_id) > 0 ? parseInt(e.tax_id, 10) : null,
          name: String(e.name || 'Tax').trim() || 'Tax',
          percentage: Math.round(((Number(e.percentage) || 0) + 1e-12) * 10000) / 10000,
          taxable_amount: round2(Number(e.taxable_amount) || 0),
          tax_amount: round2(Number(e.tax_amount != null ? e.tax_amount : (e.refunded_tax_amount || 0))),
          is_default: !!e.is_default,
        };
      } else {
        mergedMap[k].taxable_amount = round2(mergedMap[k].taxable_amount + (Number(e.taxable_amount) || 0));
        mergedMap[k].tax_amount = round2(mergedMap[k].tax_amount + (Number(e.tax_amount != null ? e.tax_amount : (e.refunded_tax_amount || 0))));
      }
    }
    return keys.map(function (k) { return mergedMap[k]; });
  }

  function scaleTaxBreakdown(base, ratio, targetOverride) {
    if (!Array.isArray(base) || !base.length) return [];
    var totalBase = round2(base.reduce(function (s, c) { return s + (Number(c.tax_amount) || 0); }, 0));
    var target = targetOverride != null ? round2(Math.max(0, targetOverride)) : round2(Math.max(0, totalBase * ratio));
    if (target <= 0 || totalBase <= 0) {
      return base.map(function (c) { return Object.assign({}, c, { tax_amount: 0 }); });
    }
    var targetPaise = Math.round(target * 100);
    var weights = base.map(function (c) { return Math.max(0, Math.round(round2(c.tax_amount) * 100)); });
    var totalWeight = weights.reduce(function (s, v) { return s + v; }, 0);
    if (totalWeight <= 0) return base.map(function (c) { return Object.assign({}, c, { tax_amount: 0 }); });
    var floors = [];
    var rems = [];
    var used = 0;
    for (var i = 0; i < base.length; i++) {
      var prod = targetPaise * weights[i];
      var fl = Math.trunc(prod / totalWeight);
      floors.push(fl);
      rems.push(prod % totalWeight);
      used += fl;
    }
    var leftover = targetPaise - used;
    if (leftover > 0) {
      var order = base.map(function (_, idx) { return idx; }).sort(function (a, b) {
        return rems[b] !== rems[a] ? rems[b] - rems[a] : a - b;
      });
      for (var k = 0; k < leftover && k < order.length; k++) floors[order[k]] += 1;
    }
    return base.map(function (c, idx) {
      return Object.assign({}, c, { tax_amount: round2(floors[idx] / 100) });
    });
  }

  function subtractTaxBreakdown(higher, lower) {
    var lMap = {};
    (lower || []).forEach(function (x) {
      var k = taxKey(x);
      lMap[k] = round2((lMap[k] || 0) + (Number(x.tax_amount) || 0));
    });
    return (higher || []).map(function (h) {
      var k = taxKey(h);
      return Object.assign({}, h, {
        tax_amount: round2(Math.max(0, (Number(h.tax_amount) || 0) - (lMap[k] || 0))),
      });
    });
  }

  function computeMultiTaxDetails(order, original, prevAlreadyAllRefunded, nowAllRefunded, previousRemaining, newRemaining, refundItems) {
    var origBk = normalizeTaxBreakdown(order.original_tax_breakdown && order.original_tax_breakdown.length ? order.original_tax_breakdown : order.tax_breakdown);
    if (!origBk.length) return null;

    var prevStoredBk = normalizeTaxBreakdown(order.refunded_tax_breakdown_summary && order.refunded_tax_breakdown_summary.length ? order.refunded_tax_breakdown_summary : order.refunded_tax_breakdown);
    var alreadyBk;
    if (prevStoredBk.length) {
      var pMap = {};
      prevStoredBk.forEach(function (x) { pMap[taxKey(x)] = x.tax_amount; });
      alreadyBk = origBk.map(function (o) {
        return Object.assign({}, o, { tax_amount: clamp(round2(pMap[taxKey(o)] || 0), 0, o.tax_amount) });
      });
    } else if (prevAlreadyAllRefunded) {
      alreadyBk = origBk.map(function (o) { return Object.assign({}, o); });
    } else {
      var prevTaxAmt = clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.taxAmount);
      alreadyBk = prevTaxAmt > 0 ? scaleTaxBreakdown(origBk, 0, prevTaxAmt) : origBk.map(function (o) { return Object.assign({}, o, { tax_amount: 0 }); });
    }

    var prevRemBk = subtractTaxBreakdown(origBk, alreadyBk);
    var prevRemTaxSum = round2(prevRemBk.reduce(function (s, c) { return s + c.tax_amount; }, 0));
    var reqItems = Array.isArray(refundItems) ? refundItems : [];
    var orderItems = Array.isArray(order.items) ? order.items : [];

    if (!nowAllRefunded && reqItems.length > 0 && orderItems.length > 0) {
      var oiMap = {};
      orderItems.forEach(function (oi) { if (oi && oi.id != null) oiMap[Number(oi.id)] = oi; });
      var accumByKey = {};
      var hasAny = false;
      var allSnap = true;
      for (var i = 0; i < reqItems.length; i++) {
        var ri = reqItems[i];
        var oiId = Number(ri.order_item_id || ri.id);
        var refQty = parseInt(ri.refund_qty != null ? ri.refund_qty : ri.quantity, 10) || 0;
        if (!oiId || refQty <= 0) continue;
        var oi = oiMap[oiId];
        var parsedSnap = parseJsonSafe(oi && oi.tax_breakdown, null);
        var snapTaxes = parsedSnap && Array.isArray(parsedSnap.taxes) ? parsedSnap.taxes : (Array.isArray(parsedSnap) ? parsedSnap : null);
        if (!oi || !snapTaxes) { allSnap = false; break; }
        var origQty = Math.max(1, parseInt(oi.quantity, 10) || 1);
        var prevRefQty = Math.min(origQty, Math.max(0, parseInt(oi.refunded_quantity, 10) || 0));
        var remQtyBefore = Math.max(0, origQty - prevRefQty);
        var clampedQty = Math.min(refQty, remQtyBefore);
        if (clampedQty <= 0) continue;
        var prevItemRefArr = parseJsonSafe(oi.refunded_tax_breakdown, []);
        var prevItemMap = {};
        if (Array.isArray(prevItemRefArr)) {
          prevItemRefArr.forEach(function (p) { prevItemMap[taxKey(p)] = round2(Number(p.tax_amount) || 0); });
        }
        var isFinalUnits = clampedQty >= remQtyBefore;
        snapTaxes.forEach(function (t) {
          var k = taxKey(t);
          var origAmt = round2(Math.max(0, Number(t.tax_amount) || 0));
          var prevAmt = clamp(round2(prevItemMap[k] || 0), 0, origAmt);
          var remAmt = round2(Math.max(0, origAmt - prevAmt));
          var curAmt = isFinalUnits ? remAmt : clamp(round2((origAmt * clampedQty) / origQty), 0, remAmt);
          accumByKey[k] = round2((accumByKey[k] || 0) + curAmt);
          hasAny = true;
        });
      }
      if (allSnap && hasAny) {
        var curRedBk = origBk.map(function (o, idx) {
          var k = taxKey(o);
          return Object.assign({}, o, { tax_amount: clamp(round2(accumByKey[k] || 0), 0, prevRemBk[idx].tax_amount) });
        });
        var newRemBk = subtractTaxBreakdown(prevRemBk, curRedBk);
        var cumBk = origBk.map(function (o, idx) {
          return Object.assign({}, o, { tax_amount: round2(alreadyBk[idx].tax_amount + curRedBk[idx].tax_amount) });
        });
        return {
          origBk: origBk,
          alreadyBk: alreadyBk,
          prevRemBk: prevRemBk,
          curRedBk: curRedBk,
          newRemBk: newRemBk,
          cumBk: cumBk,
          prevRemTaxSum: prevRemTaxSum,
          remTaxSum: round2(newRemBk.reduce(function (s, c) { return s + c.tax_amount; }, 0)),
        };
      }
    }

    var fallbackNewRem = nowAllRefunded
      ? origBk.map(function (o) { return Object.assign({}, o, { tax_amount: 0 }); })
      : (previousRemaining.subtotal > 0 && newRemaining.subtotal < previousRemaining.subtotal
        ? scaleTaxBreakdown(prevRemBk, newRemaining.subtotal / previousRemaining.subtotal)
        : prevRemBk.map(function (x) { return Object.assign({}, x); }));
    var fallbackCurRed = subtractTaxBreakdown(prevRemBk, fallbackNewRem);
    var fallbackCum = subtractTaxBreakdown(origBk, fallbackNewRem);
    return {
      origBk: origBk,
      alreadyBk: alreadyBk,
      prevRemBk: prevRemBk,
      curRedBk: fallbackCurRed,
      newRemBk: fallbackNewRem,
      cumBk: fallbackCum,
      prevRemTaxSum: prevRemTaxSum,
      remTaxSum: round2(fallbackNewRem.reduce(function (s, c) { return s + c.tax_amount; }, 0)),
    };
  }

  function computeSnapshot(order, currentRefundSubtotal, isAllRefunded, refundItems) {
    order = order || {};
    currentRefundSubtotal = Number(currentRefundSubtotal) || 0;
    isAllRefunded = !!isAllRefunded;

    var deductionMode = resolveDeductionMode(order);
    var taxPercentage = round2(Math.max(0, Number(order.tax_percentage) || 0));
    var extracted = extractOriginalSummary(order, deductionMode);
    var original = extracted.summary;

    var prevRefSub = clamp(round2(Number(order.refunded_subtotal) || 0), 0, original.subtotal);
    var prevAlreadyAllRefunded =
      order.refund_status === 'Fully Refunded' ||
      (original.subtotal > 0 && prevRefSub >= original.subtotal - 0.001);

    var formulaPrevRemaining = computeRemainingAt({
      original: original,
      taxPercentage: taxPercentage,
      deductionMode: deductionMode,
      refundedSubtotal: prevRefSub,
      isAllRefunded: prevAlreadyAllRefunded,
    });

    var prevStoredTotal = Number(order.total_refunded_amount) || 0;
    var hasPrevRefund = prevRefSub > 0.001 || prevStoredTotal > 0.001;

    var prevStoredDisc = clamp(round2(Number(order.refunded_discount_amount) || 0), 0, original.discountAmount);
    var prevStoredCoup = clamp(round2(Number(order.refunded_coupon_amount) || 0), 0, original.couponAmount);
    var prevStoredTax = clamp(round2(Number(order.refunded_tax_amount) || 0), 0, original.taxAmount);
    var prevStoredFinal = clamp(round2(prevStoredTotal), 0, original.finalTotal);

    var formulaPrevCum = diff(original, formulaPrevRemaining);
    var storedMatchesFormula =
      !hasPrevRefund ||
      (Math.abs(prevStoredFinal - formulaPrevCum.finalTotal) <= 0.02 &&
        Math.abs(prevStoredCoup - formulaPrevCum.couponAmount) <= 0.02);

    var previousRemaining;
    if (storedMatchesFormula) {
      previousRemaining = formulaPrevRemaining;
    } else {
      var remSub = round2(Math.max(0, original.subtotal - prevRefSub));
      var remDisc = round2(Math.max(0, original.discountAmount - prevStoredDisc));
      var remCoup = round2(Math.max(0, original.couponAmount - prevStoredCoup));
      var remTax = round2(Math.max(0, original.taxAmount - prevStoredTax));
      var remTaxable =
        deductionMode === 'before_gst'
          ? round2(Math.max(0, remSub - remDisc - remCoup))
          : round2(Math.max(0, remSub - remDisc));
      var remInclGst = round2(remTaxable + remTax);
      var remFinal = round2(Math.max(0, original.finalTotal - prevStoredFinal));
      previousRemaining = {
        subtotal: remSub,
        discountAmount: remDisc,
        discount_amount: remDisc,
        couponAmount: remCoup,
        coupon_amount: remCoup,
        taxableSubtotal: remTaxable,
        taxable_subtotal: remTaxable,
        taxAmount: remTax,
        tax_amount: remTax,
        totalInclGst: remInclGst,
        total_incl_gst: remInclGst,
        finalTotal: remFinal,
        final_total: remFinal,
      };
    }

    var alreadyRefunded = diff(original, previousRemaining);

    var curSub = round2(Math.max(0, currentRefundSubtotal));
    var cumulativeSubtotal = clamp(round2(prevRefSub + curSub), 0, original.subtotal);
    var nowAllRefunded =
      isAllRefunded ||
      prevAlreadyAllRefunded ||
      (original.subtotal > 0 && cumulativeSubtotal >= original.subtotal - 0.001);

    var newRemaining =
      curSub <= 0.0001 && !isAllRefunded
        ? previousRemaining
        : computeRemainingAt({
            original: original,
            taxPercentage: taxPercentage,
            deductionMode: deductionMode,
            refundedSubtotal: cumulativeSubtotal,
            isAllRefunded: nowAllRefunded,
          });

    var cumulativeRefunded = diff(original, newRemaining);

    var multiTax = computeMultiTaxDetails(order, original, prevAlreadyAllRefunded, nowAllRefunded, previousRemaining, newRemaining, refundItems);
    if (multiTax) {
      function rebuildSummaryWithTax(baseSum, taxAmt, isZero) {
        if (isZero) {
          return {
            subtotal: 0, discountAmount: 0, discount_amount: 0, couponAmount: 0, coupon_amount: 0,
            taxableSubtotal: 0, taxable_subtotal: 0, taxAmount: 0, tax_amount: 0,
            totalInclGst: 0, total_incl_gst: 0, finalTotal: 0, final_total: 0,
          };
        }
        var tSub = baseSum.taxableSubtotal != null ? baseSum.taxableSubtotal : (baseSum.taxable_subtotal || 0);
        var cAmt = baseSum.couponAmount != null ? baseSum.couponAmount : (baseSum.coupon_amount || 0);
        var incl = round2(tSub + taxAmt);
        var fin = deductionMode === 'before_gst' ? incl : round2(Math.max(0, incl - cAmt));
        return Object.assign({}, baseSum, {
          taxAmount: taxAmt, tax_amount: taxAmt, totalInclGst: incl, total_incl_gst: incl, finalTotal: fin, final_total: fin,
        });
      }
      previousRemaining = prevAlreadyAllRefunded
        ? rebuildSummaryWithTax(previousRemaining, 0, true)
        : rebuildSummaryWithTax(previousRemaining, multiTax.prevRemTaxSum, false);
      alreadyRefunded = diff(original, previousRemaining);
      if (curSub <= 0.0001 && !isAllRefunded) {
        newRemaining = previousRemaining;
      } else if (nowAllRefunded) {
        newRemaining = rebuildSummaryWithTax(newRemaining, 0, true);
      } else {
        newRemaining = rebuildSummaryWithTax(newRemaining, multiTax.remTaxSum, false);
      }
      cumulativeRefunded = diff(original, newRemaining);
    }

    var currentReduction =
      curSub <= 0.0001 && !isAllRefunded
        ? {
            subtotal: 0,
            discountAmount: 0,
            discount_amount: 0,
            couponAmount: 0,
            coupon_amount: 0,
            taxableSubtotal: 0,
            taxable_subtotal: 0,
            taxAmount: 0,
            tax_amount: 0,
            totalInclGst: 0,
            total_incl_gst: 0,
            finalTotal: 0,
            final_total: 0,
          }
        : {
            subtotal: round2(Math.max(0, previousRemaining.subtotal - newRemaining.subtotal)),
            discountAmount: round2(Math.max(0, (previousRemaining.discountAmount || 0) - (newRemaining.discountAmount || 0))),
            discount_amount: round2(Math.max(0, (previousRemaining.discountAmount || 0) - (newRemaining.discountAmount || 0))),
            couponAmount: round2(Math.max(0, (previousRemaining.couponAmount || 0) - (newRemaining.couponAmount || 0))),
            coupon_amount: round2(Math.max(0, (previousRemaining.couponAmount || 0) - (newRemaining.couponAmount || 0))),
            taxableSubtotal: round2(Math.max(0, (previousRemaining.taxableSubtotal || 0) - (newRemaining.taxableSubtotal || 0))),
            taxable_subtotal: round2(Math.max(0, (previousRemaining.taxableSubtotal || 0) - (newRemaining.taxableSubtotal || 0))),
            taxAmount: round2(Math.max(0, (previousRemaining.taxAmount || 0) - (newRemaining.taxAmount || 0))),
            tax_amount: round2(Math.max(0, (previousRemaining.taxAmount || 0) - (newRemaining.taxAmount || 0))),
            totalInclGst: round2(Math.max(0, (previousRemaining.totalInclGst || 0) - (newRemaining.totalInclGst || 0))),
            total_incl_gst: round2(Math.max(0, (previousRemaining.totalInclGst || 0) - (newRemaining.totalInclGst || 0))),
            finalTotal: round2(Math.max(0, (previousRemaining.finalTotal || 0) - (newRemaining.finalTotal || 0))),
            final_total: round2(Math.max(0, (previousRemaining.finalTotal || 0) - (newRemaining.finalTotal || 0))),
          };

    return {
      deductionMode: deductionMode,
      deduction_mode: deductionMode,
      taxPercentage: taxPercentage,
      tax_percentage: taxPercentage,
      isBeforeGst: deductionMode === 'before_gst',
      isAfterGst: deductionMode !== 'before_gst',
      original: original,
      alreadyRefunded: alreadyRefunded,
      already_refunded: alreadyRefunded,
      previousRemaining: previousRemaining,
      previous_remaining: previousRemaining,
      currentReduction: currentReduction,
      current_reduction: currentReduction,
      newRemaining: newRemaining,
      new_remaining: newRemaining,
      cumulativeRefunded: cumulativeRefunded,
      cumulative_refunded: cumulativeRefunded,
      originalTaxBreakdown: multiTax ? multiTax.origBk : [],
      original_tax_breakdown: multiTax ? multiTax.origBk : [],
      alreadyRefundedTaxBreakdown: multiTax ? multiTax.alreadyBk : [],
      previousRemainingTaxBreakdown: multiTax ? multiTax.prevRemBk : [],
      currentReductionTaxBreakdown: multiTax
        ? (curSub <= 0.0001 && !isAllRefunded ? multiTax.origBk.map(function (o) { return Object.assign({}, o, { tax_amount: 0 }); }) : multiTax.curRedBk)
        : [],
      newRemainingTaxBreakdown: multiTax
        ? (curSub <= 0.0001 && !isAllRefunded ? multiTax.prevRemBk : multiTax.newRemBk)
        : [],
      cumulativeRefundedTaxBreakdown: multiTax
        ? (curSub <= 0.0001 && !isAllRefunded ? multiTax.alreadyBk : multiTax.cumBk)
        : [],
    };
  }

  global.RefundCalculator = {
    round2: round2,
    clamp: clamp,
    resolveDeductionMode: resolveDeductionMode,
    extractOriginalSummary: extractOriginalSummary,
    computeRemainingAt: computeRemainingAt,
    diff: diff,
    computeSnapshot: computeSnapshot,
  };
})(typeof window !== 'undefined' ? window : this);
