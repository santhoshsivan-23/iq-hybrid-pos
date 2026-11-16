/**
 * Exact monetary rounding and pricing matching POS Flutter (OrderPricing)
 * and pos_backend (roundOffCalculator / couponValidator).
 */

/**
 * Monetary 2-decimal place round matching POS Flutter AppConstants.round2 / pos_backend round2.
 */
export function round2(value) {
  const num = Number(value || 0);
  if (!Number.isFinite(num)) return 0.0;
  const adjusted = num + (num >= 0 ? 1e-9 : -1e-9);
  const r = Math.round(adjusted * 100) / 100;
  return Object.is(r, -0) ? 0.0 : r;
}

/**
 * Compute integer-cents exact round-off matching POS Flutter `OrderPricing.computeRoundOff`
 * and pos_backend `computeRoundOff`.
 *
 * Supported step values: 0.05, 0.10, 1.00 (or any positive step)
 * Supported types: 'Round Up', 'Round Down'
 *
 * Example 1: $10.23 with Round Down 0.10 -> adjustment -$0.03, payable $10.20
 * Example 2: $10.23 with Round Up 0.05   -> adjustment +$0.02, payable $10.25
 * Example 3: $10.23 with Round Up 1.00   -> adjustment +$0.77, payable $11.00
 * Example 4: $10.23 with Round Down 1.00 -> adjustment -$0.23, payable $10.00
 *
 * @param {number} amount - Original total before round-off (subtotal + tax)
 * @param {Object} [options]
 * @param {boolean} [options.enabled=false]
 * @param {string} [options.type='Round Up']
 * @param {number|string} [options.value=0.05]
 */
export function computeRoundOff(amount, { enabled = false, type = 'Round Up', value = 0.05 } = {}) {
  const isEnabled = enabled === true || enabled === 'true' || enabled === 1 || enabled === '1';
  const numAmount = Number(amount || 0);
  const origCents = Math.round(numAmount * 100);

  if (!isEnabled || origCents <= 0) {
    return {
      originalAmount: round2(numAmount),
      roundOffAmount: 0.0,
      payableAmount: round2(numAmount),
    };
  }

  const parsedStep = parseFloat(value);
  const stepVal = Number.isFinite(parsedStep) && parsedStep > 0 ? parsedStep : 0.05;
  const stepCents = Math.max(1, Math.round(stepVal * 100));

  const isRoundDown = String(type || '').trim().toLowerCase().includes('down');

  let roundedCents;
  if (isRoundDown) {
    roundedCents = Math.floor(origCents / stepCents) * stepCents;
  } else {
    roundedCents = Math.ceil(origCents / stepCents) * stepCents;
  }

  const diffCents = roundedCents - origCents;

  return {
    originalAmount: round2(origCents / 100),
    roundOffAmount: round2(diffCents / 100),
    payableAmount: round2(roundedCents / 100),
  };
}

/**
 * Computes exact cart totals matching POS Dine-In and QuickSale order pricing:
 * 1. Items subtotal = sum(item.quantity * item.unitPrice)
 * 2. Tax amount = round2(taxableSubtotal * (taxPercentage / 100))
 * 3. Original amount = round2(subtotal + taxAmount)
 * 4. Round-off adjustment = computeRoundOff(originalAmount, roundOffOptions)
 * 5. Payable amount = originalAmount + roundOffAmount
 *
 * @param {Array} cart - Array of cart items with { quantity, unitPrice, total }
 * @param {Object} [config]
 * @param {number} [config.taxPercentage=5.0]
 * @param {Object} [config.roundOff]
 * @param {boolean} [config.roundOff.enabled=false]
 * @param {string} [config.roundOff.type='Round Up']
 * @param {number|string} [config.roundOff.value=0.05]
 */
export function calculateCartTotals(cart = [], { taxPercentage = 5.0, roundOff = {} } = {}) {
  const subtotal = round2(
    cart.reduce((sum, item) => {
      const lineTotal = item.total !== undefined
        ? parseFloat(item.total)
        : ((parseFloat(item.unitPrice) || 0) * (parseInt(item.quantity, 10) || 1));
      return sum + (Number.isFinite(lineTotal) ? lineTotal : 0);
    }, 0)
  );

  const tPct = round2(Math.max(0, parseFloat(taxPercentage) || 0));
  const taxAmount = round2(subtotal * (tPct / 100.0));
  const originalAmount = round2(subtotal + taxAmount);

  const ro = computeRoundOff(originalAmount, {
    enabled: roundOff.enabled,
    type: roundOff.type || 'Round Up',
    value: roundOff.value || 0.05,
  });

  return {
    subtotal,
    taxPercentage: tPct,
    taxAmount,
    originalAmount: ro.originalAmount,
    roundOffAmount: ro.roundOffAmount,
    payableAmount: ro.payableAmount,
    hasRoundOff: Math.abs(ro.roundOffAmount) > 0.0001,
    roundOffType: roundOff.type || 'Round Up',
  };
}
