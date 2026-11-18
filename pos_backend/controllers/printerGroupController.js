const db = require('../config/db');

async function resolveBusinessId(req) {
  if (req.user && req.user.business_id) {
    return String(req.user.business_id).trim();
  }
  const fromParam =
    (req.query && req.query.business_id) ||
    (req.body && req.body.business_id) ||
    (req.headers && req.headers['x-business-id']);
  if (fromParam && String(fromParam).trim()) {
    return String(fromParam).trim();
  }
  const authHeader = (req.headers && req.headers.authorization) || '';
  if (authHeader.startsWith('Bearer ')) {
    try {
      const jwt = require('jsonwebtoken');
      const payload = jwt.verify(authHeader.split(' ')[1], process.env.JWT_SECRET);
      if (payload && payload.business_id) {
        return String(payload.business_id).trim();
      }
    } catch (_) {}
  }
  try {
    const [rows] = await db.execute(
      "SELECT business_id FROM users WHERE role = 'Admin' AND business_id IS NOT NULL AND business_id != '' LIMIT 1"
    );
    if (rows.length > 0 && rows[0].business_id) {
      return String(rows[0].business_id).trim();
    }
  } catch (_) {}
  return '100';
}

function parseIdArray(raw) {
  if (!raw) return [];
  if (Array.isArray(raw)) {
    return raw.map((x) => parseInt(x, 10)).filter((x) => !isNaN(x) && x > 0);
  }
  if (typeof raw === 'string') {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.map((x) => parseInt(x, 10)).filter((x) => !isNaN(x) && x > 0);
      }
    } catch (_) {
      // Comma-separated fallback
      return raw
        .split(',')
        .map((x) => parseInt(x.trim(), 10))
        .filter((x) => !isNaN(x) && x > 0);
    }
  }
  return [];
}

/**
 * GET /api/printer-groups
 * Returns all printer groups for the business, enriched with item counts and names.
 */
async function getPrinterGroups(req, res) {
  try {
    const businessId = await resolveBusinessId(req);

    let [rows] = await db.execute(
      `SELECT * FROM printer_groups WHERE business_id = ? ORDER BY id DESC`,
      [businessId]
    );
    // Fallback for groups created under default business_id '100' before x-business-id header was sent
    if (rows.length === 0 && businessId !== '100') {
      const [fallbackRows] = await db.execute(
        `SELECT * FROM printer_groups WHERE business_id = '100' ORDER BY id DESC`
      );
      rows = fallbackRows;
    }

    // Fetch all categories and products for name lookups
    const [allCategories] = await db.execute(
      'SELECT id, name FROM categories ORDER BY name ASC'
    );
    const categoryMap = new Map();
    allCategories.forEach((c) => categoryMap.set(c.id, c.name));

    const [allProducts] = await db.execute(
      'SELECT id, name FROM products ORDER BY name ASC'
    );
    const productMap = new Map();
    allProducts.forEach((p) => productMap.set(p.id, p.name));

    const printerGroups = rows.map((row) => {
      const categoryIds = parseIdArray(row.category_ids);
      const productIds = parseIdArray(row.product_ids);

      const categoryNames = categoryIds
        .map((id) => categoryMap.get(id))
        .filter(Boolean);
      const productNames = productIds
        .map((id) => productMap.get(id))
        .filter(Boolean);

      return {
        id: row.id,
        business_id: row.business_id,
        name: row.name,
        assignment_type: row.assignment_type || 'Category',
        category_ids: categoryIds,
        product_ids: productIds,
        category_names: categoryNames,
        product_names: productNames,
        category_count: categoryIds.length,
        product_count: productIds.length,
        description: row.description || null,
        created_at: row.created_at,
        updated_at: row.updated_at,
      };
    });

    return res.status(200).json({
      success: true,
      printer_groups: printerGroups,
      groups: printerGroups,
    });
  } catch (error) {
    console.error('getPrinterGroups error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve printer groups.',
      error: error.message,
    });
  }
}

/**
 * GET /api/printer-groups/:id
 */
async function getPrinterGroupById(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { id } = req.params;

    const [rows] = await db.execute(
      `SELECT * FROM printer_groups WHERE id = ? AND (business_id = ? OR business_id = '100')`,
      [id, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found.',
      });
    }

    const row = rows[0];
    const categoryIds = parseIdArray(row.category_ids);
    const productIds = parseIdArray(row.product_ids);

    return res.status(200).json({
      success: true,
      printer_group: {
        id: row.id,
        business_id: row.business_id,
        name: row.name,
        assignment_type: row.assignment_type || 'Category',
        category_ids: categoryIds,
        product_ids: productIds,
        description: row.description || null,
        created_at: row.created_at,
        updated_at: row.updated_at,
      },
    });
  } catch (error) {
    console.error('getPrinterGroupById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve printer group.',
      error: error.message,
    });
  }
}

/**
 * POST /api/printer-groups
 */
async function addPrinterGroup(req, res) {
  try {
    const businessId = await resolveBusinessId(req);

    const { name, assignment_type, category_ids, product_ids, description } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Printer group name is required.',
      });
    }

    const trimmedName = String(name).trim();
    const type = assignment_type === 'Product' ? 'Product' : 'Category';

    const cleanCategoryIds = type === 'Category' ? parseIdArray(category_ids) : [];
    const cleanProductIds = type === 'Product' ? parseIdArray(product_ids) : [];

    const [result] = await db.execute(
      `INSERT INTO printer_groups (business_id, name, assignment_type, category_ids, product_ids, description)
       VALUES (?, ?, ?, ?, ?, ?)`,
      [
        businessId,
        trimmedName,
        type,
        JSON.stringify(cleanCategoryIds),
        JSON.stringify(cleanProductIds),
        description ? String(description).trim() : null,
      ]
    );

    const newId = result.insertId;
    const [newRows] = await db.execute(
      `SELECT * FROM printer_groups WHERE id = ?`,
      [newId]
    );

    return res.status(201).json({
      success: true,
      message: 'Printer group created successfully.',
      printer_group: {
        id: newRows[0].id,
        business_id: newRows[0].business_id,
        name: newRows[0].name,
        assignment_type: newRows[0].assignment_type,
        category_ids: cleanCategoryIds,
        product_ids: cleanProductIds,
        description: newRows[0].description,
        created_at: newRows[0].created_at,
        updated_at: newRows[0].updated_at,
      },
    });
  } catch (error) {
    console.error('addPrinterGroup error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to create printer group.',
      error: error.message,
    });
  }
}

/**
 * PUT /api/printer-groups/:id
 */
async function updatePrinterGroup(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { id } = req.params;

    const { name, assignment_type, category_ids, product_ids, description } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Printer group name is required.',
      });
    }

    const [existing] = await db.execute(
      `SELECT * FROM printer_groups WHERE id = ? AND (business_id = ? OR business_id = '100')`,
      [id, businessId]
    );

    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found.',
      });
    }

    const trimmedName = String(name).trim();
    const type = assignment_type === 'Product' ? 'Product' : 'Category';

    const cleanCategoryIds = type === 'Category' ? parseIdArray(category_ids) : [];
    const cleanProductIds = type === 'Product' ? parseIdArray(product_ids) : [];

    await db.execute(
      `UPDATE printer_groups
       SET name = ?, assignment_type = ?, category_ids = ?, product_ids = ?, description = ?
       WHERE id = ? AND business_id = ?`,
      [
        trimmedName,
        type,
        JSON.stringify(cleanCategoryIds),
        JSON.stringify(cleanProductIds),
        description !== undefined ? (description ? String(description).trim() : null) : existing[0].description,
        id,
        existing[0].business_id,
      ]
    );

    const [updatedRows] = await db.execute(
      `SELECT * FROM printer_groups WHERE id = ?`,
      [id]
    );

    return res.status(200).json({
      success: true,
      message: 'Printer group updated successfully.',
      printer_group: {
        id: updatedRows[0].id,
        business_id: updatedRows[0].business_id,
        name: updatedRows[0].name,
        assignment_type: updatedRows[0].assignment_type,
        category_ids: cleanCategoryIds,
        product_ids: cleanProductIds,
        description: updatedRows[0].description,
        created_at: updatedRows[0].created_at,
        updated_at: updatedRows[0].updated_at,
      },
    });
  } catch (error) {
    console.error('updatePrinterGroup error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update printer group.',
      error: error.message,
    });
  }
}

/**
 * DELETE /api/printer-groups/:id
 */
async function deletePrinterGroup(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { id } = req.params;

    const [result] = await db.execute(
      `DELETE FROM printer_groups WHERE id = ? AND (business_id = ? OR business_id = '100')`,
      [id, businessId]
    );

    if (result.affectedRows === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Printer group deleted successfully.',
    });
  } catch (error) {
    console.error('deletePrinterGroup error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete printer group.',
      error: error.message,
    });
  }
}

module.exports = {
  getPrinterGroups,
  getPrinterGroupById,
  addPrinterGroup,
  updatePrinterGroup,
  deletePrinterGroup,
};
