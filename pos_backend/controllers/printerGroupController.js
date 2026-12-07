const db = require('../config/db');
const {
  resolveWriteLocationIds,
  buildJunctionLocationFilterSql,
  hydrateLocationsMap,
  syncEntityLocations,
  getEntityLocationIds,
} = require('../utils/locationValidator');

function resolveBusinessId(req) {
  if (req.businessId && String(req.businessId).trim()) {
    return String(req.businessId).trim();
  }
  if (req.query && req.query.business_id && String(req.query.business_id).trim()) {
    return String(req.query.business_id).trim();
  }
  if (req.headers && req.headers['x-business-id'] && String(req.headers['x-business-id']).trim()) {
    return String(req.headers['x-business-id']).trim();
  }
  if (req.user && req.user.business_id && String(req.user.business_id).trim()) {
    return String(req.user.business_id).trim();
  }
  if (req.body && req.body.business_id && String(req.body.business_id).trim()) {
    return String(req.body.business_id).trim();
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
  return null;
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

async function authorizePrinterGroup(groupId, businessId, req) {
  const [rows] = await db.execute(
    'SELECT * FROM printer_groups WHERE id = ? AND business_id = ?',
    [groupId, businessId]
  );
  if (rows.length === 0) return { found: false, authorized: false, row: null };
  const row = rows[0];
  if (!req || !req.locationScope) return { found: true, authorized: true, row };

  const assignedIds = await getEntityLocationIds(
    db,
    'printer_group_locations',
    'printer_group_id',
    row.id
  );
  if (assignedIds.length === 0) {
    return { found: true, authorized: req.user?.role !== 'Staff', row };
  }
  if (req.locationScope === 'all') {
    const allowed = Array.isArray(req.allowedLocationIds) ? req.allowedLocationIds : [];
    return { found: true, authorized: assignedIds.some((lid) => allowed.includes(lid)), row };
  }
  return { found: true, authorized: assignedIds.includes(Number(req.locationId)), row };
}

/**
 * GET /api/printer-groups
 * Returns all printer groups for the business, enriched with item counts and names.
 */
async function getPrinterGroups(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to fetch printer groups.',
      });
    }

    const locFilter = req.locationScope
      ? buildJunctionLocationFilterSql('printer_group_locations', 'printer_group_id', 'pg', req)
      : { clause: '1 = 1', params: [] };

    let [rows] = await db.execute(
      `SELECT pg.*
         FROM printer_groups pg
        WHERE pg.business_id = ?
          AND ${locFilter.clause}
        ORDER BY pg.id DESC`,
      [businessId, ...locFilter.params]
    );

    const locMap = await hydrateLocationsMap(
      'printer_group_locations',
      'printer_group_id',
      rows.map((r) => r.id),
      db
    );

    // Fetch all categories and products for name lookups
    const [allCategories] = await db.execute(
      'SELECT id, name FROM categories WHERE business_id = ? ORDER BY name ASC',
      [businessId]
    );
    const categoryMap = new Map();
    allCategories.forEach((c) => categoryMap.set(c.id, c.name));

    const [allProducts] = await db.execute(
      'SELECT id, name FROM products WHERE business_id = ? ORDER BY name ASC',
      [businessId]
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
      const locs = locMap.get(Number(row.id)) || [];

      return {
        id: row.id,
        business_id: row.business_id,
        location_id: locs[0]?.id || null,
        location_ids: locs.map((l) => l.id),
        locations: locs,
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
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required.',
      });
    }
    const { id } = req.params;

    const access = await authorizePrinterGroup(id, businessId, req);
    if (!access.found) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found.',
      });
    }
    if (!access.authorized) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: Printer group is not assigned to the selected location.',
      });
    }

    const row = access.row;
    const locMap = await hydrateLocationsMap('printer_group_locations', 'printer_group_id', [row.id], db);
    const locs = locMap.get(Number(row.id)) || [];
    const categoryIds = parseIdArray(row.category_ids);
    const productIds = parseIdArray(row.product_ids);

    return res.status(200).json({
      success: true,
      printer_group: {
        id: row.id,
        business_id: row.business_id,
        location_id: locs[0]?.id || null,
        location_ids: locs.map((l) => l.id),
        locations: locs,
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
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required.',
      });
    }

    const { name, assignment_type, category_ids, product_ids, description } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Printer group name is required.',
      });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const writeLocationIds = locCheck.locationIds;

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
    await syncEntityLocations(db, 'printer_group_locations', 'printer_group_id', businessId, newId, writeLocationIds);

    const [[newRows], locMap] = await Promise.all([
      db.execute(`SELECT * FROM printer_groups WHERE id = ? AND business_id = ?`, [newId, businessId]),
      hydrateLocationsMap('printer_group_locations', 'printer_group_id', [newId], db),
    ]);
    const locs = locMap.get(Number(newId)) || [];

    return res.status(201).json({
      success: true,
      message: 'Printer group created successfully.',
      printer_group: {
        id: newRows[0].id,
        business_id: newRows[0].business_id,
        location_id: locs[0]?.id || writeLocationIds[0],
        location_ids: locs.map((l) => l.id),
        locations: locs,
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
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required.',
      });
    }
    const { id } = req.params;

    const { name, assignment_type, category_ids, product_ids, description } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Printer group name is required.',
      });
    }

    const access = await authorizePrinterGroup(id, businessId, req);
    if (!access.found) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found or belongs to another business.',
      });
    }
    if (!access.authorized) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: Printer group is not assigned to the selected location.',
      });
    }
    const existingRow = access.row;

    let nextLocationIds = null;
    if (req.body.location_ids !== undefined || req.body.location_id !== undefined || req.body.locationId !== undefined) {
      const locCheck = await resolveWriteLocationIds(req, { multi: true });
      if (!locCheck.valid) {
        return res.status(locCheck.statusCode || 400).json({
          success: false,
          message: locCheck.message,
        });
      }
      nextLocationIds = locCheck.locationIds;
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
        description !== undefined ? (description ? String(description).trim() : null) : existingRow.description,
        id,
        businessId,
      ]
    );

    if (nextLocationIds) {
      await syncEntityLocations(db, 'printer_group_locations', 'printer_group_id', businessId, id, nextLocationIds);
    }

    const [[updatedRows], locMap] = await Promise.all([
      db.execute(`SELECT * FROM printer_groups WHERE id = ? AND business_id = ?`, [id, businessId]),
      hydrateLocationsMap('printer_group_locations', 'printer_group_id', [id], db),
    ]);
    const locs = locMap.get(Number(id)) || [];

    return res.status(200).json({
      success: true,
      message: 'Printer group updated successfully.',
      printer_group: {
        id: updatedRows[0].id,
        business_id: updatedRows[0].business_id,
        location_id: locs[0]?.id || null,
        location_ids: locs.map((l) => l.id),
        locations: locs,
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
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required.',
      });
    }
    const { id } = req.params;

    const access = await authorizePrinterGroup(id, businessId, req);
    if (!access.found) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found or belongs to another business.',
      });
    }
    if (!access.authorized) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: Printer group is not assigned to the selected location.',
      });
    }

    await db.execute(
      'DELETE FROM printer_group_locations WHERE printer_group_id = ? AND business_id = ?',
      [id, businessId]
    );

    const [result] = await db.execute(
      `DELETE FROM printer_groups WHERE id = ? AND business_id = ?`,
      [id, businessId]
    );

    if (result.affectedRows === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer group not found or belongs to another business.',
      });
    }

    // Remove the deleted group reference from any printers configured with it.
    try {
      const deletedId = parseInt(id, 10);
      const [printers] = await db.execute(
        `SELECT id, printer_group_id, printer_group_ids FROM printers WHERE business_id = ?`,
        [businessId]
      );
      for (const p of printers) {
        let gIds = parseIdArray(p.printer_group_ids);
        if (gIds.length === 0 && p.printer_group_id != null) {
          gIds = parseIdArray([p.printer_group_id]);
        }
        if (gIds.includes(deletedId)) {
          const nextIds = gIds.filter((gid) => gid !== deletedId);
          await db.execute(
            `UPDATE printers SET printer_group_id = ?, printer_group_ids = ? WHERE id = ? AND business_id = ?`,
            [nextIds[0] || null, nextIds.length > 0 ? JSON.stringify(nextIds) : null, p.id, businessId]
          );
        }
      }
    } catch (_) {
      // Non-fatal if column isn't present in older mocks.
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
