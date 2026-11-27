const db = require('../config/db');
const { formatPrinter } = require('./printerController');
const {
  QR_ORDER_TYPE_KEY,
  normalizeQrOrderType,
  saveBusinessQrOrderType,
} = require('../utils/qrOrderTypeHelper');
const {
  ACTIVE_TAX_GROUP_KEY,
  fetchTaxesForBusiness,
  fetchTaxGroupsForBusiness,
  getBusinessTaxConfig,
  setBusinessActiveTaxGroup,
} = require('../utils/taxHelper');

// GET /api/settings
async function getSettings(req, res) {
  try {
    const businessId = req.businessId;
    const [rows] = await db.execute(
      'SELECT setting_key, setting_value, order_type FROM settings WHERE business_id = ?',
      [businessId]
    );

    const settingsObj = {};
    let qrOrderType = 0; // Default: 0 = Dynamic QR
    rows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
      if (row.setting_key === QR_ORDER_TYPE_KEY) {
        const rawOt = (row.order_type !== undefined && row.order_type !== null)
          ? row.order_type
          : row.setting_value;
        qrOrderType = normalizeQrOrderType(rawOt);
      }
    });
    settingsObj[QR_ORDER_TYPE_KEY] = String(qrOrderType);

    const [bizTaxCfg, taxes, taxGroups] = await Promise.all([
      getBusinessTaxConfig(db, businessId),
      fetchTaxesForBusiness(db, businessId, { activeOnly: true }),
      fetchTaxGroupsForBusiness(db, businessId, { activeOnly: true }),
    ]);

    return res.status(200).json({
      success: true,
      business_id: businessId,
      tax_percentage: bizTaxCfg.fallbackTaxPercentage,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
      taxes,
      tax_groups: taxGroups,
      order_type: qrOrderType,
      qr_order_type: qrOrderType,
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
    const businessId = req.businessId;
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
        const keyTrimmed = String(k).trim();
        if (keyTrimmed === QR_ORDER_TYPE_KEY) {
          await saveBusinessQrOrderType(businessId, settings[k]);
        } else if (keyTrimmed === ACTIVE_TAX_GROUP_KEY) {
          await setBusinessActiveTaxGroup(db, businessId, settings[k]);
        } else {
          const valStr = String(settings[k] !== undefined && settings[k] !== null ? settings[k] : '').trim();
          await db.execute(
            `INSERT INTO settings (setting_key, setting_value, business_id) 
             VALUES (?, ?, ?) 
             ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)`,
            [keyTrimmed, valStr, businessId]
          );
        }
      }

      return res.status(200).json({
        success: true,
        business_id: businessId,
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

    if (keyStr === QR_ORDER_TYPE_KEY) {
      const savedOt = await saveBusinessQrOrderType(businessId, valStr);
      return res.status(200).json({
        success: true,
        business_id: businessId,
        message: 'Setting saved successfully.',
        key: keyStr,
        value: String(savedOt),
        order_type: savedOt,
      });
    }

    if (keyStr === ACTIVE_TAX_GROUP_KEY) {
      const savedGroupId = await setBusinessActiveTaxGroup(db, businessId, valStr);
      return res.status(200).json({
        success: true,
        business_id: businessId,
        message: 'Setting saved successfully.',
        key: keyStr,
        value: savedGroupId ? String(savedGroupId) : '',
        active_tax_group_id: savedGroupId,
      });
    }

    await db.execute(
      `INSERT INTO settings (setting_key, setting_value, business_id) 
       VALUES (?, ?, ?) 
       ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)`,
      [keyStr, valStr, businessId]
    );

    return res.status(200).json({
      success: true,
      business_id: businessId,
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
// Fetches Taxes/Settings, Floors, Tables, Payment Types, QR Order Type, and LAN Printers in one round trip
// for local POS storage (SharedPreferences).
async function syncSettings(req, res) {
  try {
    const businessId = req.businessId;
    const [
      [settingRows],
      [floors],
      [tables],
      [paymentMethods],
      [lanPrinters],
    ] = await Promise.all([
      db.execute('SELECT setting_key, setting_value, order_type FROM settings WHERE business_id = ?', [businessId]),
      db.execute(
        `SELECT f.*, COUNT(t.id) AS table_count
           FROM floors f
           LEFT JOIN tables t ON f.id = t.floor_id AND t.business_id = f.business_id
          WHERE f.business_id = ?
          GROUP BY f.id
          ORDER BY f.id ASC`,
        [businessId]
      ),
      db.execute(
        `SELECT t.*, f.name AS floor_name,
                (SELECT COUNT(*) FROM orders o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
                (SELECT o.id FROM orders o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
                (SELECT o.order_number FROM orders o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
           FROM tables t
           JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
          WHERE t.business_id = ?
          ORDER BY t.id ASC`,
        [businessId]
      ),
      db.execute(
        'SELECT * FROM payment_methods WHERE business_id = ? ORDER BY display_order ASC, id ASC',
        [businessId]
      ),
      db.execute(
        "SELECT * FROM printers WHERE business_id = ? AND connection_type = 'lan' ORDER BY is_default DESC, printer_name ASC",
        [businessId]
      ),
    ]);

    const settingsObj = {};
    let qrOrderType = 0; // Default: 0 = Dynamic QR
    settingRows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
      if (row.setting_key === QR_ORDER_TYPE_KEY) {
        const rawOt = (row.order_type !== undefined && row.order_type !== null)
          ? row.order_type
          : row.setting_value;
        qrOrderType = normalizeQrOrderType(rawOt);
      }
    });
    settingsObj[QR_ORDER_TYPE_KEY] = String(qrOrderType);

    const parsedTax = parseFloat(settingsObj.tax_percentage);
    const taxPercentage = Number.isFinite(parsedTax) ? parsedTax : 5.0;

    const [taxes, taxGroups, bizTaxCfg] = await Promise.all([
      fetchTaxesForBusiness(db, businessId, { activeOnly: true }),
      fetchTaxGroupsForBusiness(db, businessId, { activeOnly: true }),
      getBusinessTaxConfig(db, businessId),
    ]);

    const roundOffEnabled = settingsObj.round_off_enabled === 'true' || settingsObj.round_off_enabled === '1';
    const roundOffType = settingsObj.round_off_type || 'Round Up';
    const roundOffValue = settingsObj.round_off_value || '0.05';

    const rawBaseUrl = settingsObj.smart_ordering_base_url;
    const baseUrl = rawBaseUrl && String(rawBaseUrl).trim()
      ? String(rawBaseUrl).trim().replace(/\/+$/, '')
      : 'http://localhost:5173';

    const formattedTables = tables.map((t) => {
      const bizParam = `&business_id=${encodeURIComponent(businessId)}`;
      return {
        ...t,
        business_id: businessId,
        pax: parseInt(t.pax || 0, 10),
        has_active_order: Boolean(t.has_active_order),
        qr_url: `${baseUrl}/?tableId=${t.id}${bizParam}`,
      };
    });

    return res.status(200).json({
      success: true,
      business_id: businessId,
      synced_at: new Date().toISOString(),
      settings: settingsObj,
      tax_percentage: bizTaxCfg.fallbackTaxPercentage,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
      taxes,
      tax_groups: taxGroups,
      round_off_enabled: roundOffEnabled,
      round_off_type: roundOffType,
      round_off_value: roundOffValue,
      order_type: qrOrderType,
      qr_order_type: qrOrderType,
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
    const businessId = req.businessId;
    const [rows] = await db.execute(
      "SELECT setting_value FROM settings WHERE setting_key = 'tax_percentage' AND business_id = ? LIMIT 1",
      [businessId]
    );

    const taxPercentage = rows.length > 0 && rows[0].setting_value !== null
      ? parseFloat(rows[0].setting_value) || 5.0
      : 5.0;

    return res.status(200).json({
      success: true,
      business_id: businessId,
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
