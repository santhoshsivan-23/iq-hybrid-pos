const db = require('../config/db');

// ─────────────────────────────────────────
// POST /api/categories - Add Category
// ─────────────────────────────────────────
async function addCategory(req, res) {
  try {
    const businessId = req.businessId;
    const { name, description, status } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Category name is required.',
      });
    }

    const trimmedName = String(name).trim();
    const categoryStatus = status === 'Inactive' ? 'Inactive' : 'Active';

    // Check duplicate name within this business
    const [existing] = await db.execute(
      'SELECT id FROM categories WHERE LOWER(name) = LOWER(?) AND business_id = ?',
      [trimmedName, businessId]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Category name already exists for this business.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO categories (name, description, status, business_id) VALUES (?, ?, ?, ?)',
      [trimmedName, description ? String(description).trim() : null, categoryStatus, businessId]
    );

    const [newCat] = await db.execute(
      'SELECT * FROM categories WHERE id = ? AND business_id = ?',
      [result.insertId, businessId]
    );

    return res.status(201).json({
      success: true,
      message: 'Category created successfully.',
      category: newCat[0],
    });
  } catch (error) {
    console.error('addCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// GET /api/categories - Get Categories
// ─────────────────────────────────────────
async function getCategories(req, res) {
  try {
    const businessId = req.businessId;
    const { page = 1, limit = 20, search = '', all = 'false', status = '' } = req.query;

    // If all=true, return all active/total categories for dropdown pickers for this business
    if (all === 'true') {
      let allSql = 'SELECT * FROM categories WHERE business_id = ?';
      const allParams = [businessId];
      if (status) {
        allSql += ' AND status = ?';
        allParams.push(status);
      }
      allSql += ' ORDER BY name ASC';
      const [allRows] = await db.execute(allSql, allParams);
      return res.status(200).json({
        success: true,
        business_id: businessId,
        categories: allRows,
      });
    }

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);
    const offset = (pageNum - 1) * limitNum;

    let countSql = 'SELECT COUNT(*) as total FROM categories WHERE business_id = ?';
    let dataSql = 'SELECT * FROM categories WHERE business_id = ?';
    const queryParams = [businessId];

    if (status) {
      countSql += ' AND status = ?';
      dataSql += ' AND status = ?';
      queryParams.push(status);
    }

    if (search && String(search).trim() !== '') {
      const term = `%${String(search).trim()}%`;
      countSql += ' AND (name LIKE ? OR description LIKE ?)';
      dataSql += ' AND (name LIKE ? OR description LIKE ?)';
      queryParams.push(term, term);
    }

    dataSql += ` ORDER BY created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [countResult] = await db.execute(countSql, queryParams);
    const total = countResult[0].total;

    const [rows] = await db.execute(dataSql, queryParams);
    const totalPages = Math.ceil(total / limitNum) || 1;

    return res.status(200).json({
      success: true,
      business_id: businessId,
      categories: rows,
      pagination: {
        total,
        page: pageNum,
        limit: limitNum,
        totalPages,
      },
    });
  } catch (error) {
    console.error('getCategories error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// GET /api/categories/:id - Get Category by ID
// ─────────────────────────────────────────
async function getCategoryById(req, res) {
  try {
    const businessId = req.businessId;
    const { id } = req.params;
    const [rows] = await db.execute(
      'SELECT * FROM categories WHERE id = ? AND business_id = ?',
      [id, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found.',
      });
    }

    return res.status(200).json({
      success: true,
      category: rows[0],
    });
  } catch (error) {
    console.error('getCategoryById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// PUT /api/categories/:id - Update Category
// ─────────────────────────────────────────
async function updateCategory(req, res) {
  try {
    const businessId = req.businessId;
    const { id } = req.params;
    const { name, description, status } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Category name is required.',
      });
    }

    const trimmedName = String(name).trim();
    const categoryStatus = status === 'Inactive' ? 'Inactive' : 'Active';

    // Check if category exists for this business
    const [existing] = await db.execute(
      'SELECT id FROM categories WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found for this business.',
      });
    }

    // Check duplicate name within this business
    const [duplicate] = await db.execute(
      'SELECT id FROM categories WHERE LOWER(name) = LOWER(?) AND id != ? AND business_id = ?',
      [trimmedName, id, businessId]
    );

    if (duplicate.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Category name already exists for this business.',
      });
    }

    await db.execute(
      'UPDATE categories SET name = ?, description = ?, status = ? WHERE id = ? AND business_id = ?',
      [trimmedName, description ? String(description).trim() : null, categoryStatus, id, businessId]
    );

    const [updated] = await db.execute(
      'SELECT * FROM categories WHERE id = ? AND business_id = ?',
      [id, businessId]
    );

    return res.status(200).json({
      success: true,
      message: 'Category updated successfully.',
      category: updated[0],
    });
  } catch (error) {
    console.error('updateCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// ─────────────────────────────────────────
// DELETE /api/categories/:id - Delete Category
// ─────────────────────────────────────────
async function deleteCategory(req, res) {
  try {
    const businessId = req.businessId;
    const { id } = req.params;

    const [existing] = await db.execute(
      'SELECT id FROM categories WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found for this business.',
      });
    }

    await db.execute('DELETE FROM categories WHERE id = ? AND business_id = ?', [id, businessId]);

    return res.status(200).json({
      success: true,
      message: 'Category deleted successfully.',
    });
  } catch (error) {
    console.error('deleteCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  addCategory,
  getCategories,
  getCategoryById,
  updateCategory,
  deleteCategory,
};
