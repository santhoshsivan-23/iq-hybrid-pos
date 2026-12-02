const db = require('../config/db');
const { formatProductServingSchedule } = require('../utils/servingScheduleHelper');
const { attachModifierSetsToFormattedProducts } = require('../utils/modifierHelper');

// ─────────────────────────────────────────
// HELPER FUNCTIONS FOR MODIFIERS & COMBOS
// ─────────────────────────────────────────
async function getModifiersForProduct(productId) {
  try {
    const [rows] = await db.execute(
      'SELECT id, product_id, name, price FROM product_modifiers WHERE product_id = ? ORDER BY id ASC',
      [productId]
    );
    return rows.map((r) => ({
      id: r.id,
      product_id: r.product_id,
      name: r.name,
      price: parseFloat(r.price) || 0.0,
    }));
  } catch (err) {
    return [];
  }
}

async function getComboItemsForProduct(comboId) {
  try {
    const [rows] = await db.execute(
      `SELECT p.*, c.name AS category_name
       FROM combo_items ci
       JOIN products p ON ci.item_product_id = p.id
       LEFT JOIN categories c ON p.category_id = c.id
       WHERE ci.combo_id = ?
       ORDER BY p.id ASC`,
      [comboId]
    );

    const formattedItems = [];
    for (let item of rows) {
      const formatted = { ...item, ...formatProductServingSchedule(item) };
      formatted.price = parseFloat(formatted.price) || 0.0;
      formatted.product_type = formatted.product_type || 'normal';
      if (formatted.product_type === 'modifier') {
        formatted.modifiers = await getModifiersForProduct(formatted.id);
      } else {
        formatted.modifiers = [];
      }
      formatted.modifier_sets = [];
      formattedItems.push(formatted);
    }
    return formattedItems;
  } catch (err) {
    return [];
  }
}

const STOCK_STATUSES = ['InStock', 'OutOfStock'];

function normalizeStockStatus(value, fallback = 'InStock') {
  if (value === undefined || value === null) return fallback;
  return STOCK_STATUSES.includes(value) ? value : fallback;
}

function normalizeImageUrl(value) {
  if (value === undefined || value === null) return null;
  const trimmed = String(value).trim();
  if (trimmed === '') return null;
  const match = trimmed.match(/\/uploads\/[^?#\s]+/);
  if (match) {
    return match[0];
  }
  return trimmed;
}

async function formatProduct(p, options = {}) {
  if (!p) return null;
  const product = { ...p, ...formatProductServingSchedule(p) };
  product.price = parseFloat(product.price) || 0.0;
  product.product_type = product.product_type || 'normal';
  product.stock_status = normalizeStockStatus(product.stock_status);
  product.image_url = normalizeImageUrl(product.image_url);

  if (product.product_type === 'modifier') {
    product.modifiers = await getModifiersForProduct(product.id);
  } else {
    product.modifiers = [];
  }

  if (product.product_type === 'combo') {
    product.combo_items = await getComboItemsForProduct(product.id);
  } else {
    product.combo_items = [];
  }

  product.modifier_sets = [];
  if (!options.skipModifierSets) {
    await attachModifierSetsToFormattedProducts(db, product.business_id, [product]);
  }

  return product;
}

// ─────────────────────────────────────────
// GET /api/category-products - Category-Wise Product Filtering with Pagination
// ─────────────────────────────────────────
/**
 * Retrieves products filtered by category with pagination.
 *
 * Query parameters:
 *  - category_id / categoryId: Category ID (or 'all' / '' / 0 for all categories)
 *  - page: Page number (1-based, default 1)
 *  - limit: Items per page (default 20)
 *  - search: Search query string (name, SKU, barcode, brand, subtitle)
 *  - status: 'Active' or 'Inactive'
 *  - product_type: 'normal', 'modifier', or 'combo'
 */
async function getProductsByCategory(req, res) {
  try {
    const rawCategoryId = req.params.categoryId || req.query.category_id || req.query.categoryId;
    const businessId = req.query.business_id || req.headers['x-business-id'] || req.user?.business_id || req.body?.business_id;
    const {
      page = 1,
      limit = 20,
      search = '',
      status = '',
      product_type = '',
    } = req.query;

    const isAllCategories =
      !rawCategoryId ||
      rawCategoryId === 'all' ||
      rawCategoryId === 'All' ||
      rawCategoryId === '0' ||
      rawCategoryId === 0;

    let targetCategoryId = null;
    let selectedCategory = null;

    if (!isAllCategories) {
      const parsedId = parseInt(rawCategoryId, 10);
      if (isNaN(parsedId)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid category ID.',
        });
      }
      targetCategoryId = parsedId;

      // Verify category existence & metadata
      const [catRows] = await db.execute('SELECT * FROM categories WHERE id = ?', [targetCategoryId]);
      if (catRows.length === 0) {
        return res.status(404).json({
          success: false,
          message: 'Category not found.',
        });
      }
      selectedCategory = catRows[0];
    }

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);
    const offset = (pageNum - 1) * limitNum;

    let countSql = `SELECT COUNT(*) as total
                    FROM products p
                    LEFT JOIN categories c ON p.category_id = c.id`;

    let dataSql = `SELECT p.*, c.name AS category_name
                   FROM products p
                   LEFT JOIN categories c ON p.category_id = c.id`;

    const whereClauses = [];
    const queryParams = [];

    if (businessId && String(businessId).trim() !== '') {
      whereClauses.push('p.business_id = ?');
      queryParams.push(String(businessId).trim());
    }

    // Filter by category if a specific category was requested
    if (targetCategoryId !== null) {
      whereClauses.push('p.category_id = ?');
      queryParams.push(targetCategoryId);
    }

    if (search && String(search).trim() !== '') {
      const term = `%${String(search).trim()}%`;
      whereClauses.push(
        '(p.name LIKE ? OR p.sku LIKE ? OR p.brand LIKE ? OR p.subtitle LIKE ? OR p.barcode LIKE ?)'
      );
      queryParams.push(term, term, term, term, term);
    }

    if (status && (status === 'Active' || status === 'Inactive')) {
      whereClauses.push('p.status = ?');
      queryParams.push(status);
    }

    if (product_type && ['normal', 'modifier', 'combo'].includes(product_type)) {
      whereClauses.push('p.product_type = ?');
      queryParams.push(product_type);
    }

    if (whereClauses.length > 0) {
      const whereStr = ' WHERE ' + whereClauses.join(' AND ');
      countSql += whereStr;
      dataSql += whereStr;
    }

    dataSql += ` ORDER BY p.created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [countResult] = await db.execute(countSql, queryParams);
    const total = countResult[0]?.total || 0;

    const [rows] = await db.execute(dataSql, queryParams);
    const formattedProducts = await Promise.all(
      rows.map((row) => formatProduct(row, { skipModifierSets: true }))
    );
    await attachModifierSetsToFormattedProducts(db, businessId, formattedProducts);
    const totalPages = Math.ceil(total / limitNum) || 1;

    // Fetch all categories with product counts for client category pickers
    const categoryCountJoin = (businessId && String(businessId).trim() !== '')
      ? 'LEFT JOIN products p ON c.id = p.category_id AND p.business_id = ?'
      : 'LEFT JOIN products p ON c.id = p.category_id';
    const categoryCountParams = (businessId && String(businessId).trim() !== '')
      ? [String(businessId).trim()]
      : [];

    const [allCategoriesWithCounts] = await db.execute(`
      SELECT c.*, COUNT(p.id) AS product_count
      FROM categories c
      ${categoryCountJoin}
      GROUP BY c.id
      ORDER BY c.name ASC
    `, categoryCountParams);

    // Dynamic stats
    const bizWhere = (businessId && String(businessId).trim() !== '') ? ' WHERE business_id = ?' : '';
    const bizActiveWhere = (businessId && String(businessId).trim() !== '') ? " WHERE status = 'Active' AND business_id = ?" : " WHERE status = 'Active'";
    const bizParams = (businessId && String(businessId).trim() !== '') ? [String(businessId).trim()] : [];

    const [statTotalProds] = await db.execute(`SELECT COUNT(*) as cnt FROM products${bizWhere}`, bizParams);
    const [statCategories] = await db.execute('SELECT COUNT(*) as cnt FROM categories');
    const [statActiveItems] = await db.execute(`SELECT COUNT(*) as cnt FROM products${bizActiveWhere}`, bizParams);

    return res.status(200).json({
      success: true,
      ...(businessId ? { business_id: String(businessId).trim() } : {}),
      selected_category: selectedCategory,
      products: formattedProducts,
      pagination: {
        total,
        page: pageNum,
        limit: limitNum,
        totalPages,
      },
      categories: allCategoriesWithCounts,
      stats: {
        totalProducts: statTotalProds[0]?.cnt || 0,
        totalCategories: statCategories[0]?.cnt || 0,
        activeItems: statActiveItems[0]?.cnt || 0,
        categoryProducts: total,
      },
    });
  } catch (error) {
  console.error('getProductsByCategory error:', error);
  return res.status(500).json({
    success: false,
    message: 'Internal server error.',
  });
}
}

module.exports = {
  getProductsByCategory,
};
