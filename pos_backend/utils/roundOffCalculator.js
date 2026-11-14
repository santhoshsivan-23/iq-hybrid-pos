const db = require('../config/db');

function round2(val) {
  const num = Number(val || 0);
  if (!Number.isFinite(num)) return 0.0;
  const adj = num + (num >= 0 ? 1e-9 : -1e-9);
  return Math.round(adj * 100) / 100;
}

/**
 * Calculates Round-Up or Round-Down adjustment on the final payable amount.
 *
 * Supported step values: 0.05, 0.10, 1.00.
 * Supports both positive and negative adjustments.
 *
 * Example 1:
 * original: $10.23, Round Down 0.10 -> adjustment: -$0.03, payable: $10.20
 *
 * Example 2:
 * original: $10.23, Round Up 0.05 -> adjustment: +$0.02, payable: $10.25
 *
 * Uses integer cents arithmetic to avoid floating-point errors.
 */
function computeRoundOff(amount, { enabled = false, type = 'Round Up', value = 0.05 } = {}) {
  const isEnabled = enabled === true || enabled === 'true' || enabled === 1 || enabled === '1';
  const numAmount = Number(amount || 0);
  const origCents = Math.round(numAmount * 100);

  if (!isEnabled || origCents <= 0) {
    return {
      original_amount: round2(numAmount),
      round_off_amount: 0.0,
      payable_amount: round2(numAmount),
    };
  }

  const parsedStep = parseFloat(value);
  const stepVal = Number.isFinite(parsedStep) && parsedStep > 0 ? parsedStep : 0.05;
  const stepCents = Math.max(1, Math.round(stepVal * 100));

  const isRoundUp = String(type || '').trim().toLowerCase() === 'round up';

  let roundedCents;
  if (isRoundUp) {
    roundedCents = Math.ceil(origCents / stepCents) * stepCents;
  } else {
    roundedCents = Math.floor(origCents / stepCents) * stepCents;
  }

  const adjustmentCents = roundedCents - origCents;

  return {
    original_amount: round2(origCents / 100),
    round_off_amount: round2(adjustmentCents / 100),
    payable_amount: round2(roundedCents / 100),
  };
}

/**
 * Reads Round-Off settings from the `settings` database table.
 */
async function getBusinessRoundOffSettings(conn = db) {
  try {
    const [rows] = await conn.execute(
      "SELECT setting_key, setting_value FROM settings WHERE setting_key IN ('round_off_enabled', 'round_off_type', 'round_off_value')"
    );
    const map = {};
    rows.forEach((r) => {
      map[r.setting_key] = r.setting_value;
    });

    return {
      enabled: map.round_off_enabled === 'true' || map.round_off_enabled === '1',
      type: map.round_off_type || 'Round Up',
      value: map.round_off_value || '0.05',
    };
  } catch (err) {
    console.error('Error fetching round off settings:', err);
    return {
      enabled: false,
      type: 'Round Up',
      value: '0.05',
    };
  }
}

module.exports = {
  round2,
  computeRoundOff,
  getBusinessRoundOffSettings,
};

