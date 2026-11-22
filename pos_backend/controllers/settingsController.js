const db = require('../config/db');
const { resolveBusinessId, formatPrinter } = require('./printerController');
const { resolveBusinessIdFromReq, validateBusinessId } = require('../utils/businessValidator');

// GET /api/settings
async function getSettings(req, res) {
  try {
    const [rows] = await db.execute('SELECT setting_key, setting_value FROM settings');

    const settingsObj = {};
    rows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
    });

    return res.status(200).json({
      success: true,
      settings: settingsObj,
    });
  } catch (error) {
    console.error('getSettings error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// POST /api/settings
async function updateSetting(req, res) {
  try {
    const { setting_key, setting_value, settings } = req.body;

    if (settings && typeof settings === 'object' && !Array.isArray(settings)) {
      const keys = Object.keys(settings);
      if (keys.length === 0) {
        return res.status(400).json({
          success: false,
          message: 'Settings object cannot be empty.',
        });
      }

      for (const k of keys) {
        const valStr = String(settings[k] !== undefined && settings[k] !== null ? settings[k] : '').trim();
        await db.execute(
          `INSERT INTO settings (setting_key, setting_value) 
           VALUES (?, ?) 
           ON DUPLICATE KEY UPDATE setting_value = ?`,
          [String(k).trim(), valStr, valStr]
        );
      }

      return res.status(200).json({
        success: true,
        message: 'Settings saved successfully.',
        settings,
      });
    }

    if (!setting_key || setting_value === undefined) {
      return res.status(400).json({
        success: false,
        message: 'setting_key and setting_value are required.',
      });
    }

    const keyStr = String(setting_key).trim();
    const valStr = String(setting_value).trim();

    await db.execute(
      `INSERT INTO settings (setting_key, setting_value) 
       VALUES (?, ?) 
       ON DUPLICATE KEY UPDATE setting_value = ?`,
      [keyStr, valStr, valStr]
    );

    return res.status(200).json({
      success: true,
      message: 'Setting saved successfully.',
      key: keyStr,
      value: valStr,
    });
  } catch (error) {
    console.error('updateSetting error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/settings/sync
// Fetches Taxes/Settings, Floors, Tables, Payment Types, and LAN Printers in one round trip
// for local POS storage (SharedPreferences).
async function syncSettings(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const [
      [settingRows],
      [floors],
      [tables],
      [paymentMethods],
      [lanPrinters],
    ] = await Promise.all([
      db.execute('SELECT setting_key, setting_value FROM settings'),
      db.execute(
        `SELECT f.*, COUNT(t.id) AS table_count
           FROM floors f
           LEFT JOIN tables t ON f.id = t.floor_id
          GROUP BY f.id
          ORDER BY f.id ASC`
      ),
      db.execute(
        `SELECT t.*, f.name AS floor_name,
                (SELECT COUNT(*) FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
                (SELECT o.id FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
                (SELECT o.order_number FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
           FROM tables t
           JOIN floors f ON t.floor_id = f.id
          WHERE (? IS NULL OR t.business_id = ?)
          ORDER BY t.id ASC`,
        [businessId, businessId]
      ),
      db.execute('SELECT * FROM payment_methods ORDER BY display_order ASC, id ASC'),
      db.execute(
        "SELECT * FROM printers WHERE business_id = ? AND connection_type = 'lan' ORDER BY is_default DESC, printer_name ASC",
        [businessId]
      ),
    ]);

    const settingsObj = {};
    settingRows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
    });

    const parsedTax = parseFloat(settingsObj.tax_percentage);
    const taxPercentage = Number.isFinite(parsedTax) ? parsedTax : 5.0;

    const roundOffEnabled = settingsObj.round_off_enabled === 'true' || settingsObj.round_off_enabled === '1';
    const roundOffType = settingsObj.round_off_type || 'Round Up';
    const roundOffValue = settingsObj.round_off_value || '0.05';

    const rawBaseUrl = settingsObj.smart_ordering_base_url;
    const baseUrl = rawBaseUrl && String(rawBaseUrl).trim()
      ? String(rawBaseUrl).trim().replace(/\/+$/, '')
      : 'http://localhost:5173';

    let defaultBiz = '';
    try {
      const [uRows] = await db.execute(
        "SELECT business_id FROM users WHERE role = 'Admin' AND business_id IS NOT NULL AND business_id != '' ORDER BY id ASC LIMIT 1"
      );
      if (uRows.length > 0 && uRows[0].business_id) {
        defaultBiz = String(uRows[0].business_id).trim();
      }
    } catch (_) {}

    const formattedTables = tables.map((t) => {
      const bizId = t.business_id || req.user?.business_id || req.headers['x-business-id'] || req.query?.business_id || defaultBiz;
      const bizParam = bizId ? `&businessId=${encodeURIComponent(bizId)}` : '';
      return {
        ...t,
        business_id: bizId,
        pax: parseInt(t.pax || 0, 10),
        has_active_order: Boolean(t.has_active_order),
        qr_url: `${baseUrl}/?tableId=${t.id}${bizParam}`,
      };
    });

    return res.status(200).json({
      success: true,
      business_id: businessId || null,
      synced_at: new Date().toISOString(),
      settings: settingsObj,
      tax_percentage: taxPercentage,
      round_off_enabled: roundOffEnabled,
      round_off_type: roundOffType,
      round_off_value: roundOffValue,
      floors,
      tables: formattedTables,
      payment_methods: paymentMethods,
      lan_printers: (lanPrinters || []).map(formatPrinter),
      lan_printer_count: (lanPrinters || []).length,
    });
  } catch (error) {
    console.error('syncSettings error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to sync settings.',
    });
  }
}

// GET /api/settings/tax
async function getTaxSettings(req, res) {
  try {
    const rawBiz = resolveBusinessIdFromReq(req);
    let businessId = null;
    if (rawBiz) {
      const bizValidation = await validateBusinessId(rawBiz);
      if (!bizValidation.valid) {
        return res.status(400).json({
          success: false,
          message: bizValidation.message,
        });
      }
      businessId = String(bizValidation.businessId).trim();
    }

    const [rows] = await db.execute(
      "SELECT setting_value FROM settings WHERE setting_key = 'tax_percentage' LIMIT 1"
    );

    const taxPercentage = rows.length > 0 && rows[0].setting_value !== null
      ? parseFloat(rows[0].setting_value) || 5.0
      : 5.0;

    return res.status(200).json({
      success: true,
      business_id: businessId || null,
      tax_percentage: taxPercentage,
    });
  } catch (error) {
    console.error('getTaxSettings error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve tax settings.',
    });
  }
}

module.exports = {
  getSettings,
  updateSetting,
  syncSettings,
  getTaxSettings,
};
