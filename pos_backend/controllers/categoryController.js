const db = require('../config/db');
const { resolveBusinessIdFromReq, validateBusinessId } = require('../utils/businessValidator');

// ─────────────────────────────────────────
// POST /api/categories - Add Category
// ─────────────────────────────────────────
async function addCategory(req, res) {
  try {
    const { name, description, status } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Category name is required.',
      });
    }

    const trimmedName = String(name).trim();
    const categoryStatus = status === 'Inactive' ? 'Inactive' : 'Active';

    // Check duplicate name
    const [existing] = await db.execute(
      'SELECT id FROM categories WHERE LOWER(name) = LOWER(?)',
      [trimmedName]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Category name already exists.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO categories (name, description, status) VALUES (?, ?, ?)',
      [trimmedName, description ? String(description).trim() : null, categoryStatus]
    );

    const [newCat] = await db.execute(
      'SELECT * FROM categories WHERE id = ?',
      [result.insertId]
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
// GET /api/categories - Get Categories (Paginated 40/page, Latest First)
// ─────────────────────────────────────────
async function getCategories(req, res) {
  try {
    const { page = 1, limit = 20, search = '', all = 'false', status = '' } = req.query;

    const rawBiz = resolveBusinessIdFromReq(req);
    let bizId = null;
    if (rawBiz) {
      const bizValidation = await validateBusinessId(rawBiz);
      if (!bizValidation.valid) {
        return res.status(400).json({
          success: false,
          message: bizValidation.message,
        });
      }
      bizId = String(bizValidation.businessId).trim();
    }

    // If business_id is provided, scope categories exclusively to active products of that business
    if (bizId) {
      const [scopedRows] = await db.execute(
        `SELECT DISTINCT c.*
           FROM categories c
           JOIN products p ON p.category_id = c.id
          WHERE p.business_id = ?
            AND p.status = 'Active'
            ${status === 'Active' ? "AND c.status = 'Active'" : ''}
          ORDER BY c.name ASC`,
        [bizId]
      );
      return res.status(200).json({
        success: true,
        business_id: bizId,
        categories: scopedRows,
      });
    }

    // If all=true, return all active/total categories for dropdown pickers
    if (all === 'true') {
      const [allRows] = await db.execute(
        'SELECT * FROM categories ORDER BY name ASC'
      );
      return res.status(200).json({
        success: true,
        categories: allRows,
      });
    }

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);

    const offset = (pageNum - 1) * limitNum;

    let countSql = 'SELECT COUNT(*) as total FROM categories';
    let dataSql = 'SELECT * FROM categories';
    const queryParams = [];

    if (search && String(search).trim() !== '') {
      const term = `%${String(search).trim()}%`;
      countSql += ' WHERE name LIKE ? OR description LIKE ?';
      dataSql += ' WHERE name LIKE ? OR description LIKE ?';
      queryParams.push(term, term);
    }

    dataSql += ` ORDER BY created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [countResult] = await db.execute(countSql, queryParams);
    const total = countResult[0].total;

    const [rows] = await db.execute(dataSql, queryParams);

    const totalPages = Math.ceil(total / limitNum) || 1;

    return res.status(200).json({
      success: true,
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
    const { id } = req.params;
    const [rows] = await db.execute('SELECT * FROM categories WHERE id = ?', [id]);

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

    // Check if category exists
    const [existing] = await db.execute('SELECT id FROM categories WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found.',
      });
    }

    // Check duplicate name on other category
    const [duplicate] = await db.execute(
      'SELECT id FROM categories WHERE LOWER(name) = LOWER(?) AND id != ?',
      [trimmedName, id]
    );

    if (duplicate.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Category name already exists.',
      });
    }

    await db.execute(
      'UPDATE categories SET name = ?, description = ?, status = ? WHERE id = ?',
      [trimmedName, description ? String(description).trim() : null, categoryStatus, id]
    );

    const [updated] = await db.execute('SELECT * FROM categories WHERE id = ?', [id]);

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
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM categories WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found.',
      });
    }

    await db.execute('DELETE FROM categories WHERE id = ?', [id]);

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
