const db = require('../config/db');

// ─────────────────────────────────────────
// ENSURE TABLES & COLUMNS EXIST
// ─────────────────────────────────────────
async function ensureTablesExist() {
  try {
    const [cols] = await db.execute("SHOW COLUMNS FROM products LIKE 'product_type'");
    if (cols.length === 0) {
      await db.execute("ALTER TABLE products ADD COLUMN product_type ENUM('normal', 'modifier', 'combo') NOT NULL DEFAULT 'normal'");
    }

    await db.execute(`
      CREATE TABLE IF NOT EXISTS product_modifiers (
        id INT AUTO_INCREMENT PRIMARY KEY,
        product_id INT NOT NULL,
        name VARCHAR(150) NOT NULL,
        price DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    `);

    await db.execute(`
      CREATE TABLE IF NOT EXISTS combo_items (
        id INT AUTO_INCREMENT PRIMARY KEY,
        combo_id INT NOT NULL,
        item_product_id INT NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (combo_id) REFERENCES products(id) ON DELETE CASCADE,
        FOREIGN KEY (item_product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    `);
  } catch (err) {
    console.error('Error ensuring product tables exist:', err);
  }
}
ensureTablesExist();

// ─────────────────────────────────────────
// HELPER FUNCTIONS FOR MODIFIERS & COMBOS
// ─────────────────────────────────────────
async function getModifiersForProduct(productId) {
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
}

async function getComboItemsForProduct(comboId) {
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
    const formatted = { ...item };
    formatted.price = parseFloat(formatted.price) || 0.0;
    formatted.product_type = formatted.product_type || 'normal';
    if (formatted.product_type === 'modifier') {
      formatted.modifiers = await getModifiersForProduct(formatted.id);
    } else {
      formatted.modifiers = [];
    }
    formattedItems.push(formatted);
  }
  return formattedItems;
}

/** The two availability values a product can hold. */
const STOCK_STATUSES = ['InStock', 'OutOfStock'];

/**
 * Normalise an incoming availability value.
 *
 * Anything unrecognised falls back to In Stock: a typo must not silently take
 * a dish off the menu, which is the failure that actually costs money.
 */
function normalizeStockStatus(value, fallback = 'InStock') {
  if (value === undefined || value === null) return fallback;
  return STOCK_STATUSES.includes(value) ? value : fallback;
}

async function formatProduct(p) {
  if (!p) return null;
  const product = { ...p };
  product.price = parseFloat(product.price) || 0.0;
  product.product_type = product.product_type || 'normal';
  // Rows written before this column existed read as null; the menu treats a
  // product as sellable unless it has been marked otherwise.
  product.stock_status = normalizeStockStatus(product.stock_status);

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

  return product;
}

// ─────────────────────────────────────────
// POST /api/products - Add Product
// ─────────────────────────────────────────
async function addProduct(req, res) {
  try {
    const {
      name,
      subtitle,
      category_id,
      sku,
      brand,
      price,
      stock = 0,
      status = 'Active',
      stock_status,
      image_url,
      product_type = 'normal',
      modifiers = [],
      combo_item_ids = [],
    } = req.body;

    // Validate required fields
    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Product name is required.',
      });
    }

    if (price === undefined || price === null || isNaN(parseFloat(price))) {
      return res.status(400).json({
        success: false,
        message: 'Valid price is required.',
      });
    }

    const validProductType = ['normal', 'modifier', 'combo'].includes(product_type)
      ? product_type
      : 'normal';

    const trimmedName = String(name).trim();
    const trimmedSubtitle = subtitle ? String(subtitle).trim() : null;
    const trimmedSku = sku ? String(sku).trim() : null;
    const trimmedBrand = brand ? String(brand).trim() : null;
    const trimmedImageUrl = image_url ? String(image_url).trim() : null;
    const productPrice = parseFloat(price);
    const productStock = parseInt(stock, 10) || 0;
    const productStatus = status === 'Inactive' ? 'Inactive' : 'Active';
    const catId = category_id ? parseInt(category_id, 10) : null;

    const [result] = await db.execute(
      `INSERT INTO products
        (name, subtitle, category_id, sku, brand, price, stock, status, stock_status, image_url, product_type)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        trimmedName,
        trimmedSubtitle,
        catId,
        trimmedSku,
        trimmedBrand,
        productPrice,
        productStock,
        productStatus,
        normalizeStockStatus(stock_status),
        trimmedImageUrl,
        validProductType,
      ]
    );

    const productId = result.insertId;

    // Handle Modifiers
    if (validProductType === 'modifier' && Array.isArray(modifiers) && modifiers.length > 0) {
      for (const mod of modifiers) {
        if (mod && mod.name && String(mod.name).trim() !== '') {
          const modName = String(mod.name).trim();
          const modPrice = parseFloat(mod.price) || 0.0;
          await db.execute(
            'INSERT INTO product_modifiers (product_id, name, price) VALUES (?, ?, ?)',
            [productId, modName, modPrice]
          );
        }
      }
    }

    // Handle Combo Items
    if (validProductType === 'combo' && Array.isArray(combo_item_ids) && combo_item_ids.length > 0) {
      for (const itemId of combo_item_ids) {
        const itemInt = parseInt(itemId, 10);
        if (!isNaN(itemInt)) {
          await db.execute(
            'INSERT INTO combo_items (combo_id, item_product_id) VALUES (?, ?)',
            [productId, itemInt]
          );
        }
      }
    }

    const [newProd] = await db.execute(
      `SELECT p.*, c.name AS category_name 
       FROM products p 
       LEFT JOIN categories c ON p.category_id = c.id 
       WHERE p.id = ?`,
      [productId]
    );

    const formattedProduct = await formatProduct(newProd[0]);

    return res.status(201).json({
      success: true,
      message: 'Product created successfully.',
      product: formattedProduct,
    });
  } catch (error) {
    console.error('addProduct error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// GET /api/products - Get Products
// ─────────────────────────────────────────
async function getProducts(req, res) {
  try {
    const { page = 1, limit = 40, search = '', status = '', category_id = '' } = req.query;

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 40);
    const offset = (pageNum - 1) * limitNum;

    let countSql = 'SELECT COUNT(*) as total FROM products p';
    let dataSql = `
      SELECT p.*, c.name AS category_name 
      FROM products p 
      LEFT JOIN categories c ON p.category_id = c.id
    `;

    const whereClauses = [];
    const queryParams = [];

    if (search && String(search).trim() !== '') {
      const term = `%${String(search).trim()}%`;
      whereClauses.push('(p.name LIKE ? OR p.sku LIKE ? OR p.brand LIKE ? OR p.subtitle LIKE ?)');
      queryParams.push(term, term, term, term);
    }

    if (status && (status === 'Active' || status === 'Inactive')) {
      whereClauses.push('p.status = ?');
      queryParams.push(status);
    }

    if (category_id && !isNaN(parseInt(category_id, 10))) {
      whereClauses.push('p.category_id = ?');
      queryParams.push(parseInt(category_id, 10));
    }

    if (whereClauses.length > 0) {
      const whereStr = ' WHERE ' + whereClauses.join(' AND ');
      countSql += whereStr;
      dataSql += whereStr;
    }

    dataSql += ` ORDER BY p.created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [countResult] = await db.execute(countSql, queryParams);
    const total = countResult[0].total;

    const [rows] = await db.execute(dataSql, queryParams);

    const formattedProducts = await Promise.all(rows.map((row) => formatProduct(row)));

    const totalPages = Math.ceil(total / limitNum) || 1;

    // Aggregate statistics for Dashboard cards
    const [statTotalProds] = await db.execute('SELECT COUNT(*) as cnt FROM products');
    const [statCategories] = await db.execute('SELECT COUNT(*) as cnt FROM categories');
    const [statActiveItems] = await db.execute("SELECT COUNT(*) as cnt FROM products WHERE status = 'Active'");
    const [statLowStock] = await db.execute('SELECT COUNT(*) as cnt FROM products WHERE stock < 10');

    return res.status(200).json({
      success: true,
      products: formattedProducts,
      pagination: {
        total,
        page: pageNum,
        limit: limitNum,
        totalPages,
      },
      stats: {
        totalProducts: statTotalProds[0].cnt,
        totalCategories: statCategories[0].cnt,
        activeItems: statActiveItems[0].cnt,
        lowStock: statLowStock[0].cnt,
      },
    });
  } catch (error) {
    console.error('getProducts error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// GET /api/products/:id - Get Product by ID
// ─────────────────────────────────────────
async function getProductById(req, res) {
  try {
    const { id } = req.params;
    const [rows] = await db.execute(
      `SELECT p.*, c.name AS category_name 
       FROM products p 
       LEFT JOIN categories c ON p.category_id = c.id 
       WHERE p.id = ?`,
      [id]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Product not found.',
      });
    }

    const formattedProduct = await formatProduct(rows[0]);

    return res.status(200).json({
      success: true,
      product: formattedProduct,
    });
  } catch (error) {
    console.error('getProductById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// PUT /api/products/:id - Update Product
// ─────────────────────────────────────────
async function updateProduct(req, res) {
  try {
    const { id } = req.params;
    const {
      name,
      subtitle,
      category_id,
      sku,
      brand,
      price,
      stock,
      status,
      stock_status,
      image_url,
      product_type = 'normal',
      modifiers = [],
      combo_item_ids = [],
    } = req.body;

    const [existing] = await db.execute(
      'SELECT id, stock_status FROM products WHERE id = ?',
      [id]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Product not found.',
      });
    }

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Product name is required.',
      });
    }

    if (price === undefined || price === null || isNaN(parseFloat(price))) {
      return res.status(400).json({
        success: false,
        message: 'Valid price is required.',
      });
    }

    const validProductType = ['normal', 'modifier', 'combo'].includes(product_type)
      ? product_type
      : 'normal';

    const trimmedName = String(name).trim();
    const trimmedSubtitle = subtitle ? String(subtitle).trim() : null;
    const trimmedSku = sku ? String(sku).trim() : null;
    const trimmedBrand = brand ? String(brand).trim() : null;
    const trimmedImageUrl = image_url ? String(image_url).trim() : null;
    const productPrice = parseFloat(price);
    const productStock = stock !== undefined ? parseInt(stock, 10) : 0;
    const productStatus = status === 'Inactive' ? 'Inactive' : 'Active';
    const catId = category_id ? parseInt(category_id, 10) : null;

    // Availability is left alone when the edit form does not send it. The
    // product drawer has no availability control — it is toggled from the
    // Inventory list — so defaulting here would quietly put a sold-out dish
    // back on the menu every time someone corrected its price.
    const productStockStatus = normalizeStockStatus(
      stock_status,
      normalizeStockStatus(existing[0].stock_status)
    );

    await db.execute(
      `UPDATE products
       SET name = ?, subtitle = ?, category_id = ?, sku = ?, brand = ?, price = ?, stock = ?, status = ?, stock_status = ?, image_url = ?, product_type = ?
       WHERE id = ?`,
      [
        trimmedName,
        trimmedSubtitle,
        catId,
        trimmedSku,
        trimmedBrand,
        productPrice,
        productStock,
        productStatus,
        productStockStatus,
        trimmedImageUrl,
        validProductType,
        id,
      ]
    );

    // Update Modifiers
    await db.execute('DELETE FROM product_modifiers WHERE product_id = ?', [id]);
    if (validProductType === 'modifier' && Array.isArray(modifiers) && modifiers.length > 0) {
      for (const mod of modifiers) {
        if (mod && mod.name && String(mod.name).trim() !== '') {
          const modName = String(mod.name).trim();
          const modPrice = parseFloat(mod.price) || 0.0;
          await db.execute(
            'INSERT INTO product_modifiers (product_id, name, price) VALUES (?, ?, ?)',
            [id, modName, modPrice]
          );
        }
      }
    }

    // Update Combo Items
    await db.execute('DELETE FROM combo_items WHERE combo_id = ?', [id]);
    if (validProductType === 'combo' && Array.isArray(combo_item_ids) && combo_item_ids.length > 0) {
      for (const itemId of combo_item_ids) {
        const itemInt = parseInt(itemId, 10);
        if (!isNaN(itemInt)) {
          await db.execute(
            'INSERT INTO combo_items (combo_id, item_product_id) VALUES (?, ?)',
            [id, itemInt]
          );
        }
      }
    }

    const [updated] = await db.execute(
      `SELECT p.*, c.name AS category_name 
       FROM products p 
       LEFT JOIN categories c ON p.category_id = c.id 
       WHERE p.id = ?`,
      [id]
    );

    const formattedProduct = await formatProduct(updated[0]);

    return res.status(200).json({
      success: true,
      message: 'Product updated successfully.',
      product: formattedProduct,
    });
  } catch (error) {
    console.error('updateProduct error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// DELETE /api/products/:id - Delete Product
// ─────────────────────────────────────────
async function deleteProduct(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM products WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Product not found.',
      });
    }

    await db.execute('DELETE FROM products WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Product deleted successfully.',
    });
  } catch (error) {
    console.error('deleteProduct error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// PATCH /api/products/:id/stock-status - Toggle availability
// ─────────────────────────────────────────
/**
 * Flips a single product between In Stock and Out of Stock.
 *
 * Separate from updateProduct because the Inventory list toggles this inline,
 * and routing that through the full update would require the caller to resend
 * the whole product — turning a one-tap action into a read-modify-write that
 * can clobber a concurrent edit.
 */
async function updateStockStatus(req, res) {
  try {
    const { id } = req.params;
    const { stock_status } = req.body;

    if (!STOCK_STATUSES.includes(stock_status)) {
      return res.status(400).json({
        success: false,
        message: `stock_status must be one of: ${STOCK_STATUSES.join(', ')}.`,
      });
    }

    const [existing] = await db.execute(
      'SELECT id FROM products WHERE id = ?',
      [id]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Product not found.',
      });
    }

    await db.execute('UPDATE products SET stock_status = ? WHERE id = ?', [
      stock_status,
      id,
    ]);

    const [rows] = await db.execute(
      `SELECT p.*, c.name AS category_name
         FROM products p
         LEFT JOIN categories c ON p.category_id = c.id
        WHERE p.id = ?`,
      [id]
    );

    return res.status(200).json({
      success: true,
      message: stock_status === 'OutOfStock'
        ? 'Product marked out of stock.'
        : 'Product marked in stock.',
      product: await formatProduct(rows[0]),
    });
  } catch (error) {
    console.error('updateStockStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  addProduct,
  getProducts,
  getProductById,
  updateProduct,
  updateStockStatus,
  deleteProduct,
};
