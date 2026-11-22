const QRCode = require('qrcode');
const db = require('../config/db');
const {
  getDefaultBusinessId,
  resolveBusinessIdFromReq,
  validateBusinessId,
} = require('../utils/businessValidator');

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
      const [userRows] = await db.execute(
        "SELECT company_name FROM users WHERE business_id = ? AND company_name IS NOT NULL AND company_name != '' LIMIT 1",
        [businessId]
      );
      if (userRows.length > 0 && userRows[0].company_name) {
        businessName = userRows[0].company_name;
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
        "SELECT setting_key, setting_value FROM settings WHERE setting_key IN ('tax_percentage', 'round_off_enabled', 'round_off_type', 'round_off_value')"
      ),
      db.execute(
        "SELECT id, name, code, is_enabled, available_in, display_order FROM payment_methods WHERE (is_enabled = 1 OR is_enabled = '1' OR is_enabled = true) AND (LOWER(available_in) IN ('smart ordering', 'smart_ordering', 'both') OR available_in IS NULL) ORDER BY display_order ASC, id ASC"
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
    const roundOffVal = parseFloat(settingsObj.round_off_value) || 0.05;

    return res.status(200).json({
      success: true,
      business_id: businessId,
      tax_percentage: taxPercentage,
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

module.exports = {
  getSmartOrderProducts,
  searchSmartOrderProducts,
  getSmartOrderQR,
  getSmartOrderCartConfig,
};
