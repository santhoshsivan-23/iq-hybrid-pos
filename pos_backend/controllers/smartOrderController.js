const QRCode = require('qrcode');
const db = require('../config/db');
const {
  getDefaultBusinessId,
  resolveBusinessIdFromReq,
  validateBusinessId,
} = require('../utils/businessValidator');
const { validateDynamicQrToken } = require('../services/dynamicQrService');
const {
  fetchTaxesForBusiness,
  fetchTaxGroupsForBusiness,
  getBusinessTaxConfig,
} = require('../utils/taxHelper');

/**
 * GET /api/smart-order/products
 * Dedicated 20-product paginated endpoint for Smart Ordering web app.
 * Query params: page (default 1), limit (default 20), category_id (optional), business_id (optional)
 */
async function getSmartOrderProducts(req, res) {
  try {
    const {
      page = 1,
      limit = 20,
      category_id = '',
    } = req.query;

    const rawBiz = resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(rawBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        message: bizValidation.message,
      });
    }
    const effectiveBiz = String(bizValidation.businessId).trim();

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);
    const offset = (pageNum - 1) * limitNum;

    let sql = `
      SELECT p.*, c.name AS category_name
      FROM products p
      LEFT JOIN categories c ON p.category_id = c.id
      WHERE p.status = 'Active'
    `;
    let countSql = `
      SELECT COUNT(*) AS total
      FROM products p
      WHERE p.status = 'Active'
    `;
    const params = [];
    const countParams = [];

    sql += ' AND p.business_id = ?';
    countSql += ' AND p.business_id = ?';
    params.push(effectiveBiz);
    countParams.push(effectiveBiz);

    if (category_id && category_id !== 'all' && !isNaN(parseInt(category_id, 10))) {
      sql += ' AND p.category_id = ?';
      countSql += ' AND p.category_id = ?';
      params.push(parseInt(category_id, 10));
      countParams.push(parseInt(category_id, 10));
    }

    sql += ` ORDER BY p.category_id ASC, p.id ASC LIMIT ${limitNum} OFFSET ${offset}`;

    const [products] = await db.execute(sql, params);
    const [countResult] = await db.execute(countSql, countParams);
    const total = countResult[0].total;

    // Attach modifiers and combo items for each product
    for (const prod of products) {
      if (prod.product_type === 'modifier') {
        const [modifiers] = await db.execute(
          'SELECT id, name, price FROM product_modifiers WHERE product_id = ? ORDER BY id ASC',
          [prod.id]
        );
        prod.modifiers = modifiers;
      } else {
        prod.modifiers = [];
      }

      if (prod.product_type === 'combo') {
        const [comboItems] = await db.execute(
          `SELECT ci.id, ci.item_product_id, p.name, p.price
           FROM combo_items ci
           JOIN products p ON ci.item_product_id = p.id
           WHERE ci.combo_id = ?
           ORDER BY ci.id ASC`,
          [prod.id]
        );
        prod.combo_items = comboItems;
      } else {
        prod.combo_items = [];
      }
    }

    return res.status(200).json({
      success: true,
      products,
      pagination: {
        total,
        page: pageNum,
        limit: limitNum,
        totalPages: Math.ceil(total / limitNum) || 1,
      },
    });
  } catch (error) {
    console.error('getSmartOrderProducts error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch smart order products.',
    });
  }
}

/**
 * GET /api/smart-order/products/search
 * Search endpoint for Smart Ordering searching name, SKU, barcode, category.
 * Query params: q (search query string)
 */
async function searchSmartOrderProducts(req, res) {
  try {
    const { q = '', query = '' } = req.query;
    const searchTerm = String(q || query).trim();
    const rawBiz = resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(rawBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        message: bizValidation.message,
      });
    }
    const effectiveBiz = String(bizValidation.businessId).trim();

    if (!searchTerm) {
      return res.status(200).json({
        success: true,
        products: [],
        count: 0,
      });
    }

    const wildcard = `%${searchTerm}%`;

    let sql = `
      SELECT p.*, c.name AS category_name
      FROM products p
      LEFT JOIN categories c ON p.category_id = c.id
      WHERE p.status = 'Active' AND p.business_id = ?
        AND (
          p.name LIKE ?
          OR p.sku LIKE ?
          OR p.barcode LIKE ?
          OR p.subtitle LIKE ?
          OR c.name LIKE ?
        )
      ORDER BY p.name ASC
      LIMIT 50
    `;
    const params = [effectiveBiz, wildcard, wildcard, wildcard, wildcard, wildcard];

    const [products] = await db.execute(sql, params);

    for (const prod of products) {
      if (prod.product_type === 'modifier') {
        const [modifiers] = await db.execute(
          'SELECT id, name, price FROM product_modifiers WHERE product_id = ? ORDER BY id ASC',
          [prod.id]
        );
        prod.modifiers = modifiers;
      } else {
        prod.modifiers = [];
      }

      if (prod.product_type === 'combo') {
        const [comboItems] = await db.execute(
          `SELECT ci.id, ci.item_product_id, p.name, p.price
           FROM combo_items ci
           JOIN products p ON ci.item_product_id = p.id
           WHERE ci.combo_id = ?
           ORDER BY ci.id ASC`,
          [prod.id]
        );
        prod.combo_items = comboItems;
      } else {
        prod.combo_items = [];
      }
    }

    return res.status(200).json({
      success: true,
      products,
      count: products.length,
    });
  } catch (error) {
    console.error('searchSmartOrderProducts error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to search products.',
    });
  }
}

// GET /api/smart-order/qr?mode=signup|takeaway
async function getSmartOrderQR(req, res) {
  try {
    const { mode = 'signup' } = req.query;
    const isTakeaway = String(mode).toLowerCase() === 'takeaway';

    const reqBiz = resolveBusinessIdFromReq(req);
    if (!reqBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(reqBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        message: bizValidation.message,
      });
    }
    const businessId = String(bizValidation.businessId).trim();

    // Retrieve configured base URL
    const [settingRows] = await db.execute(
      "SELECT setting_value FROM settings WHERE setting_key = 'smart_ordering_base_url' LIMIT 1"
    );
    let baseUrl = 'http://localhost:5173';
    if (settingRows.length > 0 && settingRows[0].setting_value) {
      baseUrl = settingRows[0].setting_value.replace(/\/+$/, '');
    }

    const bizParam = `&business_id=${encodeURIComponent(businessId)}`;
    const targetUrl = isTakeaway
      ? `${baseUrl}/?takeaway${bizParam}`
      : `${baseUrl}/?signup${bizParam}`;

    // Fetch company name dynamically for this specific business ID
    let businessName = 'Smart Ordering';
    if (businessId) {
      try {
        const [bizRows] = await db.execute(
          "SELECT company_name FROM businesses WHERE business_id = ? AND company_name IS NOT NULL AND company_name != '' LIMIT 1",
          [businessId]
        );
        if (bizRows.length > 0 && bizRows[0].company_name) {
          businessName = bizRows[0].company_name;
        }
      } catch (_) {}

      if (businessName === 'Smart Ordering') {
        const [userRows] = await db.execute(
          "SELECT company_name FROM users WHERE business_id = ? AND company_name IS NOT NULL AND company_name != '' LIMIT 1",
          [businessId]
        );
        if (userRows.length > 0 && userRows[0].company_name) {
          businessName = userRows[0].company_name;
        }
      }
    }

    const qrDataUrl = await QRCode.toDataURL(targetUrl, {
      width: 450,
      margin: 2,
      color: { dark: '#111827', light: '#FFFFFF' },
    });

    const qrSvg = await QRCode.toString(targetUrl, {
      type: 'svg',
      margin: 2,
      color: { dark: '#111827', light: '#FFFFFF' },
    });

    return res.status(200).json({
      success: true,
      mode: isTakeaway ? 'Takeaway' : 'Sign Up',
      business_id: businessId,
      business_name: businessName,
      target_url: targetUrl,
      targetUrl: targetUrl,
      qr_url: targetUrl,
      qr_data_url: qrDataUrl,
      qr_svg: qrSvg,
    });
  } catch (error) {
    console.error('getSmartOrderQR error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate Smart Ordering QR code.',
    });
  }
}

/**
 * Helper to fetch Top 5 best-selling active products for a business from last 3 days.
 * Excludes Cancelled/Voided orders and refunded quantities.
 * Strictly filtered by business_id.
 */
async function getTopSellingProductsLast3Days(businessId, limit = 5) {
  const limitNum = Math.max(1, Math.min(20, parseInt(limit, 10) || 5));
  const sql = `
    SELECT 
      p.id, 
      p.name, 
      p.price, 
      p.image_url, 
      p.product_type, 
      p.category_id, 
      p.status, 
      p.stock,
      p.stock_status,
      p.track_stock,
      p.brand,
      p.subtitle,
      c.name AS category_name,
      SUM(oi.quantity - COALESCE(oi.refunded_quantity, 0)) AS total_sold_qty
    FROM order_items oi
    INNER JOIN orders o ON oi.order_id = o.id
    INNER JOIN products p ON oi.product_id = p.id AND p.business_id = o.business_id
    LEFT JOIN categories c ON p.category_id = c.id
    WHERE o.business_id = ?
      AND o.order_status NOT IN ('Cancelled', 'Voided')
      AND (o.payment_status IS NULL OR o.payment_status != 'Cancelled')
      AND o.created_at >= DATE_SUB(NOW(), INTERVAL 3 DAY)
      AND p.status = 'Active'
    GROUP BY 
      p.id, 
      p.name, 
      p.price, 
      p.image_url, 
      p.product_type, 
      p.category_id, 
      p.status, 
      p.stock,
      p.stock_status,
      p.track_stock,
      p.brand,
      p.subtitle,
      c.name
    HAVING total_sold_qty > 0
    ORDER BY total_sold_qty DESC, p.id ASC
    LIMIT ${limitNum}
  `;

  const [products] = await db.execute(sql, [businessId]);

  // Attach modifiers / combos if any
  for (const prod of products) {
    prod.price = parseFloat(prod.price || 0);
    prod.total_sold_qty = parseInt(prod.total_sold_qty, 10) || 0;

    if (prod.product_type === 'modifier') {
      const [modifiers] = await db.execute(
        'SELECT id, name, price FROM product_modifiers WHERE product_id = ? ORDER BY id ASC',
        [prod.id]
      );
      prod.modifiers = modifiers.map((m) => ({
        id: m.id,
        name: m.name,
        price: parseFloat(m.price || 0),
      }));
    } else {
      prod.modifiers = [];
    }

    if (prod.product_type === 'combo') {
      const [comboItems] = await db.execute(
        `SELECT ci.id, ci.item_product_id, p.name, p.price
         FROM combo_items ci
         JOIN products p ON ci.item_product_id = p.id
         WHERE ci.combo_id = ?
         ORDER BY ci.id ASC`,
        [prod.id]
      );
      prod.combo_items = comboItems.map((ci) => ({
        id: ci.id,
        item_product_id: ci.item_product_id,
        name: ci.name,
        price: parseFloat(ci.price || 0),
      }));
    } else {
      prod.combo_items = [];
    }
  }

  return products;
}

/**
 * GET /api/smart-order/recommended-products
 * Dedicated NEW endpoint specifically for the Smart Ordering Cart.
 * Called only when customer views the cart to display recommended products
 * above the bill breakdown.
 * If disabled (default), returns { success: true, enabled: false, products: [] }.
 * If enabled, returns Top 5 best-selling products from the last 3 days for that business_id.
 */
async function getSmartOrderRecommendedProducts(req, res) {
  try {
    const rawBiz = resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(rawBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        message: bizValidation.message,
      });
    }
    const businessId = String(bizValidation.businessId).trim();

    // Check setting: smart_order_recommended_products_enabled (default OFF)
    const [settingRows] = await db.execute(
      "SELECT setting_value FROM settings WHERE business_id = ? AND setting_key = 'smart_order_recommended_products_enabled' LIMIT 1",
      [businessId]
    );

    const isEnabled = settingRows.length > 0 && (
      settingRows[0].setting_value === '1' ||
      settingRows[0].setting_value === 'true' ||
      settingRows[0].setting_value === 'on'
    );

    // If disabled (default), return enabled: false with empty list
    if (!isEnabled) {
      return res.status(200).json({
        success: true,
        business_id: businessId,
        enabled: false,
        message: 'Recommended products is disabled.',
        products: [],
      });
    }

    // If enabled, calculate top 5 best-selling products from the last 3 days
    const products = await getTopSellingProductsLast3Days(businessId, 5);

    return res.status(200).json({
      success: true,
      business_id: businessId,
      enabled: true,
      count: products.length,
      products,
    });
  } catch (error) {
    console.error('getSmartOrderRecommendedProducts error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve recommended products.',
    });
  }
}

/**
 * GET /api/smart-order/recommended-config
 * Dedicated Admin Panel API to fetch current Recommended Products configuration and live Top 5 preview.
 */
async function getSmartOrderRecommendedConfig(req, res) {
  try {
    const rawBiz = req.businessId || resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }
    const businessId = String(rawBiz).trim();

    const [settingRows] = await db.execute(
      "SELECT setting_value FROM settings WHERE business_id = ? AND setting_key = 'smart_order_recommended_products_enabled' LIMIT 1",
      [businessId]
    );

    const isEnabled = settingRows.length > 0 && (
      settingRows[0].setting_value === '1' ||
      settingRows[0].setting_value === 'true' ||
      settingRows[0].setting_value === 'on'
    );

    // Fetch live top 5 products from last 3 days for Admin Panel preview
    const topProducts = await getTopSellingProductsLast3Days(businessId, 5);

    return res.status(200).json({
      success: true,
      business_id: businessId,
      enabled: isEnabled,
      products: topProducts,
    });
  } catch (error) {
    console.error('getSmartOrderRecommendedConfig error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch recommended products configuration.',
    });
  }
}

/**
 * POST /api/smart-order/recommended-config
 * Dedicated Admin Panel API to enable or disable Recommended Products in settings table.
 * Body: { enabled: boolean }
 */
async function saveSmartOrderRecommendedConfig(req, res) {
  try {
    const rawBiz = req.businessId || resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }
    const businessId = String(rawBiz).trim();

    const isEnabled = Boolean(
      req.body.enabled === true ||
      req.body.enabled === 'true' ||
      req.body.enabled === '1' ||
      req.body.enabled === 1 ||
      req.body.enabled === 'on'
    );

    const settingVal = isEnabled ? '1' : '0';

    await db.execute(
      `INSERT INTO settings (business_id, setting_key, setting_value)
       VALUES (?, 'smart_order_recommended_products_enabled', ?)
       ON DUPLICATE KEY UPDATE setting_value = ?`,
      [businessId, settingVal, settingVal]
    );

    const topProducts = await getTopSellingProductsLast3Days(businessId, 5);

    return res.status(200).json({
      success: true,
      message: isEnabled
        ? 'Recommended Products enabled successfully.'
        : 'Recommended Products disabled successfully.',
      business_id: businessId,
      enabled: isEnabled,
      products: topProducts,
    });
  } catch (error) {
    console.error('saveSmartOrderRecommendedConfig error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to save recommended products configuration.',
    });
  }
}

/**
 * GET /api/smart-order/cart-config
 * Dedicated lightweight endpoint bringing ONLY:
 * 1. Round off configuration (round_off_enabled, round_off_type, round_off_value)
 * 2. Available payment methods (filtered for smart ordering / both)
 * 3. Tax configuration (tax_percentage)
 */
async function getSmartOrderCartConfig(req, res) {
  try {
    const rawBiz = resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(rawBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        message: bizValidation.message,
      });
    }
    const businessId = String(bizValidation.businessId).trim();

    const [
      [settingRows],
      [paymentMethodRows],
    ] = await Promise.all([
      db.execute(
        "SELECT setting_key, setting_value FROM settings WHERE setting_key IN ('tax_percentage', 'round_off_enabled', 'round_off_type', 'round_off_value') AND business_id = ?",
        [businessId]
      ),
      db.execute(
        "SELECT id, name, code, is_enabled, available_in, display_order FROM payment_methods WHERE (is_enabled = 1 OR is_enabled = '1' OR is_enabled = true) AND (LOWER(available_in) IN ('smart ordering', 'smart_ordering', 'both') OR available_in IS NULL) AND business_id = ? ORDER BY display_order ASC, id ASC",
        [businessId]
      ),
    ]);

    const settingsObj = {};
    settingRows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
    });

    const parsedTax = parseFloat(settingsObj.tax_percentage);
    const taxPercentage = Number.isFinite(parsedTax) ? parsedTax : 5.0;

    const bizTaxCfg = await getBusinessTaxConfig(db, businessId);
    const roundOffEnabled = settingsObj.round_off_enabled === 'true' || settingsObj.round_off_enabled === '1';
    const roundOffType = settingsObj.round_off_type || 'Round Up';
    const roundOffVal = parseFloat(settingsObj.round_off_value) || 0.05;

    return res.status(200).json({
      success: true,
      business_id: businessId,
      tax_percentage: bizTaxCfg.fallbackTaxPercentage,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
      taxes: await fetchTaxesForBusiness(db, businessId, { activeOnly: true }),
      tax_groups: await fetchTaxGroupsForBusiness(db, businessId, { activeOnly: true }),
      round_off_enabled: roundOffEnabled,
      round_off_type: roundOffType,
      round_off_value: roundOffVal,
      round_off: {
        enabled: roundOffEnabled,
        type: roundOffType,
        value: roundOffVal,
      },
      payment_methods: paymentMethodRows,
    });
  } catch (error) {
    console.error('getSmartOrderCartConfig error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to load cart checkout settings: ' + (error.message || 'Server error'),
    });
  }
}

/**
 * GET /api/smart-order/validate-qr
 * Validates a Dynamic QR token scanned by a Smart Ordering customer.
 * Returns { valid: true } while Active, or { valid: false, expired: true } once expired.
 */
async function validateSmartOrderQr(req, res) {
  try {
    const token =
      req.query.token ||
      req.query.qr_token ||
      req.query.qrToken ||
      req.headers['x-qr-token'] ||
      '';
    const rawTableId =
      req.query.tableId ||
      req.query.table_id ||
      req.query.tid ||
      null;
    const reqBiz = resolveBusinessIdFromReq(req);

    if (!reqBiz) {
      return res.status(400).json({
        success: false,
        valid: false,
        message: 'Business ID is required.',
      });
    }

    const bizValidation = await validateBusinessId(reqBiz);
    if (!bizValidation.valid) {
      return res.status(400).json({
        success: false,
        valid: false,
        message: bizValidation.message,
      });
    }
    const effectiveBiz = String(bizValidation.businessId).trim();

    const validation = await validateDynamicQrToken({
      token,
      businessId: effectiveBiz,
      tableId: rawTableId,
    });

    if (!validation.valid) {
      return res.status(validation.statusCode || 403).json({
        success: false,
        valid: false,
        expired: Boolean(validation.expired),
        code: validation.code || 'QR_TOKEN_EXPIRED',
        message: validation.message,
      });
    }

    const { tokenRow, table } = validation;
    return res.status(200).json({
      success: true,
      valid: true,
      expired: false,
      is_dynamic: true,
      token: tokenRow.token,
      business_id: tokenRow.business_id,
      table_id: table.id,
      table_name: table.table_name,
      floor_name: table.floor_name,
      table_status: table.status,
      order_id: tokenRow.order_id,
    });
  } catch (error) {
    console.error('validateSmartOrderQr error:', error);
    return res.status(500).json({
      success: false,
      valid: false,
      message: 'Failed to validate QR code.',
    });
  }
}

module.exports = {
  getSmartOrderProducts,
  searchSmartOrderProducts,
  getSmartOrderQR,
  validateSmartOrderQr,
  getSmartOrderCartConfig,
  getSmartOrderRecommendedProducts,
  getSmartOrderRecommendedConfig,
  saveSmartOrderRecommendedConfig,
  getTopSellingProductsLast3Days,
};
