const db = require('../config/db');
const {
  resolveWriteLocationIds,
  buildJunctionLocationFilterSql,
  hydrateLocationsMap,
  syncEntityLocations,
} = require('../utils/locationValidator');

async function formatCategoriesWithLocations(rows) {
  if (!rows || rows.length === 0) return [];
  const locMap = await hydrateLocationsMap('category_locations', 'category_id', rows.map((r) => r.id));
  return rows.map((r) => {
    const locs = locMap.get(Number(r.id)) || [];
    return {
      ...r,
      location_id: locs[0]?.id || null,
      location_ids: locs.map((l) => l.id),
      locations: locs,
    };
  });
}

// ─────────────────────────────────────────
// POST /api/categories - Add Category
// ─────────────────────────────────────────
async function addCategory(req, res) {
  let conn;
  try {
    const businessId = req.businessId;
    const { name, description, status } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Category name is required.',
      });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: true, requireActive: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const assignedLocationIds = locCheck.locationIds;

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

    conn = await db.getConnection();
    await conn.beginTransaction();

    const [result] = await conn.execute(
      'INSERT INTO categories (name, description, status, business_id) VALUES (?, ?, ?, ?)',
      [trimmedName, description ? String(description).trim() : null, categoryStatus, businessId]
    );

    await syncEntityLocations(conn, 'category_locations', 'category_id', businessId, result.insertId, assignedLocationIds);
    await conn.commit();

    const [newCat] = await db.execute(
      'SELECT * FROM categories WHERE id = ? AND business_id = ?',
      [result.insertId, businessId]
    );
    const [formatted] = await formatCategoriesWithLocations(newCat);

    return res.status(201).json({
      success: true,
      message: 'Category created successfully.',
      category: formatted,
    });
  } catch (error) {
    if (conn) await conn.rollback().catch(() => {});
    console.error('addCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  } finally {
    if (conn) conn.release();
  }
}

// ─────────────────────────────────────────
// GET /api/categories - Get Categories
// ─────────────────────────────────────────
async function getCategories(req, res) {
  try {
    const businessId = req.businessId;
    const { page = 1, limit = 20, search = '', all = 'false', status = '' } = req.query;
    const locFilter = buildJunctionLocationFilterSql('category_locations', 'category_id', 'c', req);

    // If all=true, return all active/total categories for dropdown pickers for this business/location
    if (all === 'true') {
      let allSql = `SELECT c.* FROM categories c WHERE c.business_id = ? AND ${locFilter.clause}`;
      const allParams = [businessId, ...locFilter.params];
      if (status) {
        allSql += ' AND c.status = ?';
        allParams.push(status);
      }
      allSql += ' ORDER BY c.name ASC';
      const [allRows] = await db.execute(allSql, allParams);
      const formattedAll = await formatCategoriesWithLocations(allRows);
      return res.status(200).json({
        success: true,
        business_id: businessId,
        location_id: req.locationId,
        categories: formattedAll,
      });
    }

    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);
    const offset = (pageNum - 1) * limitNum;

    let countSql = `SELECT COUNT(*) as total FROM categories c WHERE c.business_id = ? AND ${locFilter.clause}`;
    let dataSql = `SELECT c.* FROM categories c WHERE c.business_id = ? AND ${locFilter.clause}`;
    const queryParams = [businessId, ...locFilter.params];

    if (status) {
      countSql += ' AND c.status = ?';
      dataSql += ' AND c.status = ?';
      queryParams.push(status);
    }

    if (search && String(search).trim() !== '') {
      const term = `%${String(search).trim()}%`;
      countSql += ' AND (c.name LIKE ? OR c.description LIKE ?)';
      dataSql += ' AND (c.name LIKE ? OR c.description LIKE ?)';
      queryParams.push(term, term);
    }

    dataSql += ` ORDER BY c.created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [countResult] = await db.execute(countSql, queryParams);
    const total = countResult[0].total;

    const [rows] = await db.execute(dataSql, queryParams);
    const formattedRows = await formatCategoriesWithLocations(rows);
    const totalPages = Math.ceil(total / limitNum) || 1;

    return res.status(200).json({
      success: true,
      business_id: businessId,
      location_id: req.locationId,
      categories: formattedRows,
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
    const locFilter = buildJunctionLocationFilterSql('category_locations', 'category_id', 'c', req);
    const [rows] = await db.execute(
      `SELECT c.* FROM categories c WHERE c.id = ? AND c.business_id = ? AND ${locFilter.clause}`,
      [id, businessId, ...locFilter.params]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found.',
      });
    }

    const [formatted] = await formatCategoriesWithLocations(rows);
    return res.status(200).json({
      success: true,
      category: formatted,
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
  let conn;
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

    // Check if category exists for this business & authorized location scope
    const locAccessFilter = buildJunctionLocationFilterSql('category_locations', 'category_id', 'c', req);
    const [existing] = await db.execute(
      `SELECT c.id FROM categories c WHERE c.id = ? AND c.business_id = ?`,
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found for this business.',
      });
    }

    if (req.user && req.user.role === 'Staff') {
      const [authHit] = await db.execute(
        `SELECT c.id FROM categories c WHERE c.id = ? AND ${locAccessFilter.clause}`,
        [id, ...locAccessFilter.params]
      );
      if (authHit.length === 0) {
        return res.status(403).json({ success: false, message: 'Forbidden: Category outside your authorized locations.' });
      }
    }

    let nextLocationIds = null;
    if (req.body.location_ids !== undefined || req.body.location_id !== undefined) {
      const locCheck = await resolveWriteLocationIds(req, { multi: true, requireActive: false });
      if (!locCheck.valid) {
        return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
      }
      nextLocationIds = locCheck.locationIds;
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

    conn = await db.getConnection();
    await conn.beginTransaction();

    await conn.execute(
      `UPDATE categories
          SET name = ?, description = ?, status = ?
        WHERE id = ? AND business_id = ?`,
      [
        trimmedName,
        description ? String(description).trim() : null,
        categoryStatus,
        id,
        businessId,
      ]
    );

    if (nextLocationIds) {
      await syncEntityLocations(conn, 'category_locations', 'category_id', businessId, id, nextLocationIds);
    }

    await conn.commit();

    const [updated] = await db.execute(
      'SELECT * FROM categories WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    const [formatted] = await formatCategoriesWithLocations(updated);

    return res.status(200).json({
      success: true,
      message: 'Category updated successfully.',
      category: formatted,
    });
  } catch (error) {
    if (conn) await conn.rollback().catch(() => {});
    console.error('updateCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  } finally {
    if (conn) conn.release();
  }
}

// ─────────────────────────────────────────
// DELETE /api/categories/:id - Delete Category
// ─────────────────────────────────────────
async function deleteCategory(req, res) {
  let conn;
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

    if (req.user && req.user.role === 'Staff') {
      const locAccessFilter = buildJunctionLocationFilterSql('category_locations', 'category_id', 'c', req);
      const [authHit] = await db.execute(
        `SELECT c.id FROM categories c WHERE c.id = ? AND ${locAccessFilter.clause}`,
        [id, ...locAccessFilter.params]
      );
      if (authHit.length === 0) {
        return res.status(403).json({ success: false, message: 'Forbidden: Category outside your authorized locations.' });
      }
    }

    conn = await db.getConnection();
    await conn.beginTransaction();
    await conn.execute('DELETE FROM category_locations WHERE category_id = ? AND business_id = ?', [id, businessId]);
    await conn.execute('DELETE FROM categories WHERE id = ? AND business_id = ?', [id, businessId]);
    await conn.commit();

    return res.status(200).json({
      success: true,
      message: 'Category deleted successfully.',
    });
  } catch (error) {
    if (conn) await conn.rollback().catch(() => {});
    console.error('deleteCategory error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  } finally {
    if (conn) conn.release();
  }
}

module.exports = {
  addCategory,
  getCategories,
  getCategoryById,
  updateCategory,
  deleteCategory,
};
