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
const {
  POINTS_VALUE_KEY,
  POINTS_MIN_ORDER_AMOUNT_KEY,
  POINTS_REDEEM_AMOUNT_KEY,
  getBusinessPointsConfig,
  saveBusinessPointsConfig,
} = require('../utils/pointsHelper');
const {
  REGISTER_WITH_PASSWORD_KEY,
  PHONE_ONLY_KEY,
  ENABLE_DELIVERY_MODULE_KEY,
  CUSTOMER_SETTING_DEFAULTS,
  parseBooleanSetting,
  formatBooleanSetting,
  isCustomerBooleanSettingKey,
  applyCustomerSettingsDefaults,
} = require('../utils/customerSettingsHelper');
const { disconnectTableSockets } = require('../socket');
const { isCommissionEnabledInDb } = require('../services/commissionService');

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

    const customerCfg = applyCustomerSettingsDefaults(settingsObj);

    const [bizTaxCfg, taxes, taxGroups, pointsCfg, salesCommissionEnabled] = await Promise.all([
      getBusinessTaxConfig(db, businessId),
      fetchTaxesForBusiness(db, businessId, { activeOnly: true }),
      fetchTaxGroupsForBusiness(db, businessId, { activeOnly: true }),
      getBusinessPointsConfig(db, businessId),
      isCommissionEnabledInDb(db, businessId).catch(() => false),
    ]);

    settingsObj[POINTS_VALUE_KEY] = String(pointsCfg.points_value);
    settingsObj[POINTS_MIN_ORDER_AMOUNT_KEY] = pointsCfg.points_min_order_amount.toFixed(2);
    settingsObj[POINTS_REDEEM_AMOUNT_KEY] = pointsCfg.points_redeem_amount.toFixed(2);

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
      points_value: pointsCfg.points_value,
      points_min_order_amount: pointsCfg.points_min_order_amount,
      points_redeem_amount: pointsCfg.points_redeem_amount,
      points_conversion_base: pointsCfg.points_conversion_base,
      register_with_password: customerCfg.register_with_password,
      phone_only: customerCfg.phone_only,
      enable_delivery_module: customerCfg.enable_delivery_module,
      customer_credits_enabled: customerCfg.customer_credits_enabled,
      customer_points_enabled: customerCfg.customer_points_enabled,
      sales_commission_enabled: Boolean(salesCommissionEnabled),
      is_commission_enabled: Boolean(salesCommissionEnabled),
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

async function upsertSettingRow(businessId, settingKey, settingValue) {
  await db.execute(
    `INSERT INTO settings (setting_key, setting_value, business_id) 
     VALUES (?, ?, ?) 
     ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)`,
    [settingKey, settingValue, businessId]
  );
}

async function saveStandardSetting(businessId, keyStr, rawVal) {
  const defaultBool = CUSTOMER_SETTING_DEFAULTS[keyStr] ?? false;
  const valStr = isCustomerBooleanSettingKey(keyStr)
    ? formatBooleanSetting(rawVal, keyStr === PHONE_ONLY_KEY ? true : defaultBool)
    : String(rawVal !== undefined && rawVal !== null ? rawVal : '').trim();

  await upsertSettingRow(businessId, keyStr, valStr);

  if (keyStr === REGISTER_WITH_PASSWORD_KEY) {
    const isPass = parseBooleanSetting(valStr, false);
    await upsertSettingRow(businessId, PHONE_ONLY_KEY, isPass ? 'false' : 'true');
  } else if (keyStr === PHONE_ONLY_KEY) {
    const isPhoneOnly = parseBooleanSetting(valStr, true);
    await upsertSettingRow(businessId, REGISTER_WITH_PASSWORD_KEY, isPhoneOnly ? 'false' : 'true');
  } else if (keyStr === ENABLE_DELIVERY_MODULE_KEY && !parseBooleanSetting(valStr, false)) {
    disconnectTableSockets(businessId);
  }

  return valStr;
}

// POST /api/settings
async function updateSetting(req, res) {
  try {
    const businessId = req.businessId;
    const {
      setting_key,
      setting_value,
      settings,
      points_value,
      points_min_order_amount,
      points_redeem_amount,
    } = req.body;

    // Support direct top-level points config payload alongside `{ settings: {...} }`
    const mergedSettings =
      settings && typeof settings === 'object' && !Array.isArray(settings)
        ? { ...settings }
        : (!setting_key &&
            (points_value !== undefined ||
              points_min_order_amount !== undefined ||
              points_redeem_amount !== undefined)
          ? {}
          : null);

    if (mergedSettings) {
      if (points_value !== undefined && mergedSettings[POINTS_VALUE_KEY] === undefined) {
        mergedSettings[POINTS_VALUE_KEY] = points_value;
      }
      if (
        points_min_order_amount !== undefined &&
        mergedSettings[POINTS_MIN_ORDER_AMOUNT_KEY] === undefined
      ) {
        mergedSettings[POINTS_MIN_ORDER_AMOUNT_KEY] = points_min_order_amount;
      }
      if (
        points_redeem_amount !== undefined &&
        mergedSettings[POINTS_REDEEM_AMOUNT_KEY] === undefined
      ) {
        mergedSettings[POINTS_REDEEM_AMOUNT_KEY] = points_redeem_amount;
      }

      const keys = Object.keys(mergedSettings);
      if (keys.length === 0) {
        return res.status(400).json({
          success: false,
          message: 'Settings object cannot be empty.',
        });
      }

      const pointsPatch = {};
      let hasPointsPatch = false;
      const otherKeys = [];

      for (const k of keys) {
        const keyTrimmed = String(k).trim();
        if (
          keyTrimmed === POINTS_VALUE_KEY ||
          keyTrimmed === POINTS_MIN_ORDER_AMOUNT_KEY ||
          keyTrimmed === POINTS_REDEEM_AMOUNT_KEY
        ) {
          pointsPatch[keyTrimmed] = mergedSettings[k];
          hasPointsPatch = true;
        } else {
          otherKeys.push(keyTrimmed);
        }
      }

      let savedPointsCfg = null;
      if (hasPointsPatch) {
        savedPointsCfg = await saveBusinessPointsConfig(db, businessId, pointsPatch);
        mergedSettings[POINTS_VALUE_KEY] = String(savedPointsCfg.points_value);
        mergedSettings[POINTS_MIN_ORDER_AMOUNT_KEY] = savedPointsCfg.points_min_order_amount.toFixed(2);
        mergedSettings[POINTS_REDEEM_AMOUNT_KEY] = savedPointsCfg.points_redeem_amount.toFixed(2);
      }

      for (const keyTrimmed of otherKeys) {
        if (keyTrimmed === QR_ORDER_TYPE_KEY) {
          await saveBusinessQrOrderType(businessId, mergedSettings[keyTrimmed]);
        } else if (keyTrimmed === ACTIVE_TAX_GROUP_KEY) {
          await setBusinessActiveTaxGroup(db, businessId, mergedSettings[keyTrimmed]);
        } else {
          // If both register_with_password and phone_only are in the batch, skip phone_only
          // here so register_with_password stays authoritative and syncs phone_only deterministically.
          if (
            keyTrimmed === PHONE_ONLY_KEY &&
            otherKeys.includes(REGISTER_WITH_PASSWORD_KEY)
          ) {
            continue;
          }
          const savedVal = await saveStandardSetting(businessId, keyTrimmed, mergedSettings[keyTrimmed]);
          mergedSettings[keyTrimmed] = savedVal;
          if (keyTrimmed === REGISTER_WITH_PASSWORD_KEY) {
            mergedSettings[PHONE_ONLY_KEY] = parseBooleanSetting(savedVal, false) ? 'false' : 'true';
          } else if (keyTrimmed === PHONE_ONLY_KEY) {
            mergedSettings[REGISTER_WITH_PASSWORD_KEY] = parseBooleanSetting(savedVal, true) ? 'false' : 'true';
          }
        }
      }

      return res.status(200).json({
        success: true,
        business_id: businessId,
        message: 'Settings saved successfully.',
        ...(savedPointsCfg
          ? {
              points_value: savedPointsCfg.points_value,
              points_min_order_amount: savedPointsCfg.points_min_order_amount,
              points_redeem_amount: savedPointsCfg.points_redeem_amount,
              points_conversion_base: savedPointsCfg.points_conversion_base,
            }
          : {}),
        settings: mergedSettings,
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

    if (
      keyStr === POINTS_VALUE_KEY ||
      keyStr === POINTS_MIN_ORDER_AMOUNT_KEY ||
      keyStr === POINTS_REDEEM_AMOUNT_KEY
    ) {
      const savedPts = await saveBusinessPointsConfig(db, businessId, {
        [keyStr]: setting_value,
      });
      return res.status(200).json({
        success: true,
        business_id: businessId,
        message: 'Setting saved successfully.',
        key: keyStr,
        value: String(savedPts[keyStr]),
        points_value: savedPts.points_value,
        points_min_order_amount: savedPts.points_min_order_amount,
        points_redeem_amount: savedPts.points_redeem_amount,
        points_conversion_base: savedPts.points_conversion_base,
      });
    }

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

    const savedVal = await saveStandardSetting(businessId, keyStr, setting_value);

    return res.status(200).json({
      success: true,
      business_id: businessId,
      message: 'Setting saved successfully.',
      key: keyStr,
      value: savedVal,
    });
  } catch (error) {
    if (error.statusCode === 400) {
      return res.status(400).json({
        success: false,
        message: error.message,
      });
    }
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
                (SELECT COUNT(*) FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
                (SELECT o.id FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
                (SELECT o.order_number FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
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

    const [taxes, taxGroups, bizTaxCfg, pointsCfg, salesCommissionEnabled] = await Promise.all([
      fetchTaxesForBusiness(db, businessId, { activeOnly: true }),
      fetchTaxGroupsForBusiness(db, businessId, { activeOnly: true }),
      getBusinessTaxConfig(db, businessId),
      getBusinessPointsConfig(db, businessId),
      isCommissionEnabledInDb(db, businessId).catch(() => false),
    ]);

    settingsObj[POINTS_VALUE_KEY] = String(pointsCfg.points_value);
    settingsObj[POINTS_MIN_ORDER_AMOUNT_KEY] = pointsCfg.points_min_order_amount.toFixed(2);
    settingsObj[POINTS_REDEEM_AMOUNT_KEY] = pointsCfg.points_redeem_amount.toFixed(2);

    const customerCfg = applyCustomerSettingsDefaults(settingsObj);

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
      points_value: pointsCfg.points_value,
      points_min_order_amount: pointsCfg.points_min_order_amount,
      points_redeem_amount: pointsCfg.points_redeem_amount,
      points_conversion_base: pointsCfg.points_conversion_base,
      register_with_password: customerCfg.register_with_password,
      phone_only: customerCfg.phone_only,
      enable_delivery_module: customerCfg.enable_delivery_module,
      customer_credits_enabled: customerCfg.customer_credits_enabled,
      customer_points_enabled: customerCfg.customer_points_enabled,
      sales_commission_enabled: Boolean(salesCommissionEnabled),
      is_commission_enabled: Boolean(salesCommissionEnabled),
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
