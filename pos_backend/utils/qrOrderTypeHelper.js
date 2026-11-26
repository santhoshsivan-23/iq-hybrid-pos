const db = require('../config/db');

const QR_ORDER_TYPE_KEY = 'qr_order_type';
const QR_ORDER_TYPE_DYNAMIC = 0;
const QR_ORDER_TYPE_STATIC = 1;

/**
 * Normalizes any raw order_type input into 0 (Dynamic QR) or 1 (Static QR).
 * Defaults to 0 (Dynamic QR).
 */
function normalizeQrOrderType(raw) {
  if (raw === undefined || raw === null || raw === '') return QR_ORDER_TYPE_DYNAMIC;
  if (raw === true || raw === 1 || raw === '1') return QR_ORDER_TYPE_STATIC;
  const s = String(raw).trim().toLowerCase();
  if (s === '1' || s === 'static' || s === 'static_qr' || s === 'true') {
    return QR_ORDER_TYPE_STATIC;
  }
  return QR_ORDER_TYPE_DYNAMIC;
}

/**
 * Resolves the QR Order Type (0 = Dynamic QR, 1 = Static QR) for a business from `settings`.
 * Defaults to 0 (Dynamic QR) when no business-specific record exists.
 */
async function getBusinessQrOrderType(businessId) {
  if (!businessId || !String(businessId).trim()) {
    return QR_ORDER_TYPE_DYNAMIC;
  }
  const biz = String(businessId).trim();
  const [rows] = await db.execute(
    `SELECT order_type, setting_value
       FROM settings
      WHERE business_id = ? AND setting_key = ?
      LIMIT 1`,
    [biz, QR_ORDER_TYPE_KEY]
  );
  if (rows.length > 0) {
    const colVal = rows[0].order_type;
    const strVal = rows[0].setting_value;
    if (colVal !== undefined && colVal !== null) {
      return normalizeQrOrderType(colVal);
    }
    return normalizeQrOrderType(strVal);
  }
  return QR_ORDER_TYPE_DYNAMIC;
}

/**
 * Inserts or updates the QR Order Type row in `settings` for a specific business_id.
 * Prevents duplicate records via the (business_id, setting_key) unique key and leaves
 * all other settings rows untouched.
 */
async function saveBusinessQrOrderType(businessId, rawOrderType) {
  const biz = String(businessId).trim();
  const orderType = normalizeQrOrderType(rawOrderType);
  await db.execute(
    `INSERT INTO settings (business_id, setting_key, setting_value, order_type)
     VALUES (?, ?, ?, ?)
     ON DUPLICATE KEY UPDATE
       setting_value = VALUES(setting_value),
       order_type = VALUES(order_type)`,
    [biz, QR_ORDER_TYPE_KEY, String(orderType), orderType]
  );
  return orderType;
}

module.exports = {
  QR_ORDER_TYPE_KEY,
  QR_ORDER_TYPE_DYNAMIC,
  QR_ORDER_TYPE_STATIC,
  normalizeQrOrderType,
  getBusinessQrOrderType,
  saveBusinessQrOrderType,
};
