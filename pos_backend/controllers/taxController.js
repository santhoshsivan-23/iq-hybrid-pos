const db = require('../config/db');
const {
  ACTIVE_TAX_GROUP_KEY,
  roundPct,
  fetchTaxesForBusiness,
  fetchTaxGroupsForBusiness,
  getBusinessTaxConfig,
  setBusinessActiveTaxGroup,
} = require('../utils/taxHelper');
const {
  resolveWriteLocationIds,
  syncEntityLocations,
  getDefaultLocationForBusiness,
} = require('../utils/locationValidator');

function getReadLocationFilter(req) {
  return {
    locationId: req.locationScope === 'all' ? null : (req.locationId || null),
    allowedLocationIds: req.locationScope === 'all' ? (req.locationIds || []) : null,
  };
}

async function resolveSettingReadLocId(req, businessId) {
  if (req.locationScope === 'single' && req.locationId) return Number(req.locationId);
  const def = await getDefaultLocationForBusiness(businessId, db);
  return def ? Number(def.id) : null;
}

async function authorizeTaxEntityAccess(junctionTable, fkCol, entityId, req) {
  if (!req || !req.locationScope) return true;
  const [rows] = await db.execute(
    `SELECT location_id FROM ${junctionTable} WHERE ${fkCol} = ?`,
    [entityId]
  );
  if (rows.length === 0) return true;
  const entityLocIds = rows.map((r) => Number(r.location_id));
  if (req.locationScope === 'all') {
    return Array.isArray(req.locationIds) && entityLocIds.some((id) => req.locationIds.includes(id));
  }
  return entityLocIds.includes(Number(req.locationId));
}

function getBusinessId(req) {
  return String(
    req.businessId ||
      req.user?.business_id ||
      req.headers['x-business-id'] ||
      req.query?.business_id ||
      req.body?.business_id ||
      ''
  ).trim();
}

function parsePercentage(raw) {
  if (raw === undefined || raw === null || String(raw).trim() === '') return null;
  const num = Number(raw);
  if (!Number.isFinite(num) || num < 0 || num > 100) return null;
  return roundPct(num);
}

/**
 * GET /api/taxes
 * Returns all individual taxes, tax groups, and fallback tax_percentage for the business.
 */
async function getTaxesAndGroups(req, res) {
  try {
    const businessId = getBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    const activeOnly = String(req.query.active_only || '').toLowerCase() === 'true';
    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const settingLocId = await resolveSettingReadLocId(req, businessId);

    const [bizTaxCfg, taxes, taxGroups] = await Promise.all([
      getBusinessTaxConfig(db, businessId, { locationId: settingLocId }),
      fetchTaxesForBusiness(db, businessId, { activeOnly, locationId, allowedLocationIds }),
      fetchTaxGroupsForBusiness(db, businessId, { activeOnly, locationId, allowedLocationIds }),
    ]);

    return res.status(200).json({
      success: true,
      business_id: businessId,
      location_id: settingLocId,
      default_tax_percentage: bizTaxCfg.fallbackTaxPercentage,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
      taxes,
      tax_groups: taxGroups,
    });
  } catch (error) {
    console.error('getTaxesAndGroups error:', error);
    return res.status(500).json({ success: false, message: 'Failed to load taxes and tax groups.' });
  }
}

/**
 * POST /api/taxes
 * Creates a new individual tax for the business.
 */
async function createTax(req, res) {
  try {
    const businessId = getBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }

    const name = String(req.body?.name || '').trim();
    const percentage = parsePercentage(req.body?.percentage);
    const status = req.body?.status === 'Inactive' ? 'Inactive' : 'Active';

    if (!name) {
      return res.status(400).json({ success: false, message: 'Tax name is required.' });
    }
    if (name.length > 100) {
      return res.status(400).json({ success: false, message: 'Tax name must be 100 characters or fewer.' });
    }
    if (percentage === null) {
      return res.status(400).json({ success: false, message: 'Tax percentage must be a valid number between 0 and 100.' });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
    }
    const writeLocationIds = locCheck.locationIds;

    const [dup] = await db.execute(
      'SELECT id FROM taxes WHERE business_id = ? AND LOWER(TRIM(name)) = LOWER(?) LIMIT 1',
      [businessId, name]
    );
    if (dup.length > 0) {
      return res.status(409).json({ success: false, message: `A tax named "${name}" already exists.` });
    }

    const [result] = await db.execute(
      'INSERT INTO taxes (business_id, name, percentage, status) VALUES (?, ?, ?, ?)',
      [businessId, name, percentage, status]
    );
    await syncEntityLocations(db, 'tax_locations', 'tax_id', businessId, result.insertId, writeLocationIds);

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const [taxes, taxGroups] = await Promise.all([
      fetchTaxesForBusiness(db, businessId, { locationId, allowedLocationIds }),
      fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds }),
    ]);
    const allTaxes = await fetchTaxesForBusiness(db, businessId, {});
    const created = allTaxes.find((t) => t.id === Number(result.insertId)) || null;

    return res.status(201).json({
      success: true,
      message: 'Tax created successfully.',
      tax: created,
      taxes,
      tax_groups: taxGroups,
    });
  } catch (error) {
    console.error('createTax error:', error);
    return res.status(500).json({ success: false, message: 'Failed to create tax.' });
  }
}

/**
 * PUT /api/taxes/:id
 * Updates an individual tax and flags products in any tax group using it for delta sync.
 */
async function updateTax(req, res) {
  try {
    const businessId = getBusinessId(req);
    const taxId = parseInt(req.params.id, 10);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    if (!Number.isFinite(taxId) || taxId <= 0) {
      return res.status(400).json({ success: false, message: 'Invalid tax ID.' });
    }

    const [existingRows] = await db.execute(
      'SELECT * FROM taxes WHERE id = ? AND business_id = ? LIMIT 1',
      [taxId, businessId]
    );
    if (existingRows.length === 0) {
      return res.status(404).json({ success: false, message: 'Tax not found.' });
    }
    if (!(await authorizeTaxEntityAccess('tax_locations', 'tax_id', taxId, req))) {
      return res.status(403).json({ success: false, message: 'You do not have access to this tax for the current location.' });
    }
    const existing = existingRows[0];

    let nextLocationIds = null;
    if (req.body?.location_ids !== undefined || req.body?.location_id !== undefined) {
      const locCheck = await resolveWriteLocationIds(req, { multi: true });
      if (!locCheck.valid) {
        return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
      }
      nextLocationIds = locCheck.locationIds;
    }

    const name = req.body?.name !== undefined ? String(req.body.name || '').trim() : String(existing.name || '').trim();
    const percentage =
      req.body?.percentage !== undefined ? parsePercentage(req.body.percentage) : roundPct(existing.percentage);
    const status =
      req.body?.status !== undefined
        ? req.body.status === 'Inactive'
          ? 'Inactive'
          : 'Active'
        : existing.status || 'Active';

    if (!name) {
      return res.status(400).json({ success: false, message: 'Tax name is required.' });
    }
    if (name.length > 100) {
      return res.status(400).json({ success: false, message: 'Tax name must be 100 characters or fewer.' });
    }
    if (percentage === null) {
      return res.status(400).json({ success: false, message: 'Tax percentage must be a valid number between 0 and 100.' });
    }

    const [dup] = await db.execute(
      'SELECT id FROM taxes WHERE business_id = ? AND LOWER(TRIM(name)) = LOWER(?) AND id != ? LIMIT 1',
      [businessId, name, taxId]
    );
    if (dup.length > 0) {
      return res.status(409).json({ success: false, message: `Another tax named "${name}" already exists.` });
    }

    await db.execute(
      'UPDATE taxes SET name = ?, percentage = ?, status = ? WHERE id = ? AND business_id = ?',
      [name, percentage, status, taxId, businessId]
    );
    if (nextLocationIds) {
      await syncEntityLocations(db, 'tax_locations', 'tax_id', businessId, taxId, nextLocationIds);
    }

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const settingLocId = await resolveSettingReadLocId(req, businessId);
    const [taxes, taxGroups, bizTaxCfg] = await Promise.all([
      fetchTaxesForBusiness(db, businessId, { locationId, allowedLocationIds }),
      fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds }),
      getBusinessTaxConfig(db, businessId, { locationId: settingLocId }),
    ]);
    const allTaxes = await fetchTaxesForBusiness(db, businessId, {});
    const updated = allTaxes.find((t) => t.id === taxId) || null;

    return res.status(200).json({
      success: true,
      message: 'Tax updated successfully.',
      tax: updated,
      taxes,
      tax_groups: taxGroups,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
    });
  } catch (error) {
    console.error('updateTax error:', error);
    return res.status(500).json({ success: false, message: 'Failed to update tax.' });
  }
}

/**
 * DELETE /api/taxes/:id
 * Deletes an individual tax (cascades out of tax groups; historical orders keep snapshots).
 */
async function deleteTax(req, res) {
  try {
    const businessId = getBusinessId(req);
    const taxId = parseInt(req.params.id, 10);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    if (!Number.isFinite(taxId) || taxId <= 0) {
      return res.status(400).json({ success: false, message: 'Invalid tax ID.' });
    }

    const [existingRows] = await db.execute(
      'SELECT id FROM taxes WHERE id = ? AND business_id = ? LIMIT 1',
      [taxId, businessId]
    );
    if (existingRows.length === 0) {
      return res.status(404).json({ success: false, message: 'Tax not found.' });
    }
    if (!(await authorizeTaxEntityAccess('tax_locations', 'tax_id', taxId, req))) {
      return res.status(403).json({ success: false, message: 'You do not have access to this tax for the current location.' });
    }

    await db.execute('DELETE FROM tax_locations WHERE tax_id = ?', [taxId]);
    await db.execute('DELETE FROM taxes WHERE id = ? AND business_id = ?', [taxId, businessId]);

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const settingLocId = await resolveSettingReadLocId(req, businessId);
    const [taxes, taxGroups, bizTaxCfg] = await Promise.all([
      fetchTaxesForBusiness(db, businessId, { locationId, allowedLocationIds }),
      fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds }),
      getBusinessTaxConfig(db, businessId, { locationId: settingLocId }),
    ]);

    return res.status(200).json({
      success: true,
      message: 'Tax deleted successfully.',
      taxes,
      tax_groups: taxGroups,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
    });
  } catch (error) {
    console.error('deleteTax error:', error);
    return res.status(500).json({ success: false, message: 'Failed to delete tax.' });
  }
}

/**
 * GET /api/taxes/groups
 */
async function getTaxGroups(req, res) {
  try {
    const businessId = getBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    const activeOnly = String(req.query.active_only || '').toLowerCase() === 'true';
    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const taxGroups = await fetchTaxGroupsForBusiness(db, businessId, {
      activeOnly,
      locationId,
      allowedLocationIds,
    });
    return res.status(200).json({
      success: true,
      business_id: businessId,
      tax_groups: taxGroups,
    });
  } catch (error) {
    console.error('getTaxGroups error:', error);
    return res.status(500).json({ success: false, message: 'Failed to load tax groups.' });
  }
}

function normalizeTaxIds(rawTaxIds) {
  if (!Array.isArray(rawTaxIds)) return [];
  const seen = new Set();
  const out = [];
  for (const item of rawTaxIds) {
    const id = parseInt(item, 10);
    if (Number.isFinite(id) && id > 0 && !seen.has(id)) {
      seen.add(id);
      out.push(id);
    }
  }
  return out;
}

async function verifyOwnedTaxIds(runner, businessId, taxIds) {
  if (taxIds.length === 0) return { ok: false, message: 'Please select at least one tax for the group.' };
  const ph = taxIds.map(() => '?').join(',');
  const [rows] = await runner.execute(
    `SELECT id FROM taxes WHERE business_id = ? AND id IN (${ph})`,
    [businessId, ...taxIds]
  );
  const ownedSet = new Set(rows.map((r) => Number(r.id)));
  const missing = taxIds.filter((id) => !ownedSet.has(id));
  if (missing.length > 0) {
    return { ok: false, message: 'One or more selected taxes do not belong to this business.' };
  }
  return { ok: true };
}

/**
 * POST /api/taxes/groups
 */
async function createTaxGroup(req, res) {
  const businessId = getBusinessId(req);
  if (!businessId) {
    return res.status(400).json({ success: false, message: 'Business ID is required.' });
  }

  const name = String(req.body?.name || '').trim();
  const description = req.body?.description != null ? String(req.body.description).trim() || null : null;
  const status = req.body?.status === 'Inactive' ? 'Inactive' : 'Active';
  const taxIds = normalizeTaxIds(req.body?.tax_ids);

  if (!name) {
    return res.status(400).json({ success: false, message: 'Tax group name is required.' });
  }
  if (name.length > 120) {
    return res.status(400).json({ success: false, message: 'Tax group name must be 120 characters or fewer.' });
  }

  const ownedCheck = await verifyOwnedTaxIds(db, businessId, taxIds);
  if (!ownedCheck.ok) {
    return res.status(400).json({ success: false, message: ownedCheck.message });
  }

  const locCheck = await resolveWriteLocationIds(req, { multi: true });
  if (!locCheck.valid) {
    return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
  }
  const writeLocationIds = locCheck.locationIds;

  const [dup] = await db.execute(
    'SELECT id FROM tax_groups WHERE business_id = ? AND LOWER(TRIM(name)) = LOWER(?) LIMIT 1',
    [businessId, name]
  );
  if (dup.length > 0) {
    return res.status(409).json({ success: false, message: `A tax group named "${name}" already exists.` });
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [insertRes] = await conn.execute(
      'INSERT INTO tax_groups (business_id, name, description, status) VALUES (?, ?, ?, ?)',
      [businessId, name, description, status]
    );
    const groupId = Number(insertRes.insertId);
    await syncEntityLocations(conn, 'tax_group_locations', 'tax_group_id', businessId, groupId, writeLocationIds);

    for (let i = 0; i < taxIds.length; i++) {
      await conn.execute(
        'INSERT INTO tax_group_taxes (tax_group_id, tax_id, display_order) VALUES (?, ?, ?)',
        [groupId, taxIds[i], i]
      );
    }

    await conn.commit();

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const taxGroups = await fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds });
    const allGroups = await fetchTaxGroupsForBusiness(db, businessId, {});
    const created = allGroups.find((g) => g.id === groupId) || null;

    return res.status(201).json({
      success: true,
      message: 'Tax group created successfully.',
      tax_group: created,
      tax_groups: taxGroups,
    });
  } catch (error) {
    await conn.rollback();
    console.error('createTaxGroup error:', error);
    return res.status(500).json({ success: false, message: 'Failed to create tax group.' });
  } finally {
    conn.release();
  }
}

/**
 * PUT /api/taxes/groups/:id
 */
async function updateTaxGroup(req, res) {
  const businessId = getBusinessId(req);
  const groupId = parseInt(req.params.id, 10);
  if (!businessId) {
    return res.status(400).json({ success: false, message: 'Business ID is required.' });
  }
  if (!Number.isFinite(groupId) || groupId <= 0) {
    return res.status(400).json({ success: false, message: 'Invalid tax group ID.' });
  }

  const [existingRows] = await db.execute(
    'SELECT * FROM tax_groups WHERE id = ? AND business_id = ? LIMIT 1',
    [groupId, businessId]
  );
  if (existingRows.length === 0) {
    return res.status(404).json({ success: false, message: 'Tax group not found.' });
  }
  if (!(await authorizeTaxEntityAccess('tax_group_locations', 'tax_group_id', groupId, req))) {
    return res.status(403).json({ success: false, message: 'You do not have access to this tax group for the current location.' });
  }
  const existing = existingRows[0];

  let nextLocationIds = null;
  if (req.body?.location_ids !== undefined || req.body?.location_id !== undefined) {
    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
    }
    nextLocationIds = locCheck.locationIds;
  }

  const name = req.body?.name !== undefined ? String(req.body.name || '').trim() : String(existing.name || '').trim();
  const description =
    req.body?.description !== undefined
      ? String(req.body.description || '').trim() || null
      : existing.description;
  const status =
    req.body?.status !== undefined
      ? req.body.status === 'Inactive'
        ? 'Inactive'
        : 'Active'
      : existing.status || 'Active';

  if (!name) {
    return res.status(400).json({ success: false, message: 'Tax group name is required.' });
  }
  if (name.length > 120) {
    return res.status(400).json({ success: false, message: 'Tax group name must be 120 characters or fewer.' });
  }

  const [dup] = await db.execute(
    'SELECT id FROM tax_groups WHERE business_id = ? AND LOWER(TRIM(name)) = LOWER(?) AND id != ? LIMIT 1',
    [businessId, name, groupId]
  );
  if (dup.length > 0) {
    return res.status(409).json({ success: false, message: `Another tax group named "${name}" already exists.` });
  }

  const hasTaxIdsField = req.body?.tax_ids !== undefined;
  const taxIds = hasTaxIdsField ? normalizeTaxIds(req.body.tax_ids) : null;
  if (hasTaxIdsField) {
    const ownedCheck = await verifyOwnedTaxIds(db, businessId, taxIds);
    if (!ownedCheck.ok) {
      return res.status(400).json({ success: false, message: ownedCheck.message });
    }
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    await conn.execute(
      'UPDATE tax_groups SET name = ?, description = ?, status = ? WHERE id = ? AND business_id = ?',
      [name, description, status, groupId, businessId]
    );
    if (nextLocationIds) {
      await syncEntityLocations(conn, 'tax_group_locations', 'tax_group_id', businessId, groupId, nextLocationIds);
    }

    if (hasTaxIdsField) {
      await conn.execute('DELETE FROM tax_group_taxes WHERE tax_group_id = ?', [groupId]);
      for (let i = 0; i < taxIds.length; i++) {
        await conn.execute(
          'INSERT INTO tax_group_taxes (tax_group_id, tax_id, display_order) VALUES (?, ?, ?)',
          [groupId, taxIds[i], i]
        );
      }
    }

    await conn.commit();

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const settingLocId = await resolveSettingReadLocId(req, businessId);
    const [taxGroups, bizTaxCfg] = await Promise.all([
      fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds }),
      getBusinessTaxConfig(db, businessId, { locationId: settingLocId }),
    ]);
    const allGroups = await fetchTaxGroupsForBusiness(db, businessId, {});
    const updated = allGroups.find((g) => g.id === groupId) || null;

    return res.status(200).json({
      success: true,
      message: 'Tax group updated successfully.',
      tax_group: updated,
      tax_groups: taxGroups,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
    });
  } catch (error) {
    await conn.rollback();
    console.error('updateTaxGroup error:', error);
    return res.status(500).json({ success: false, message: 'Failed to update tax group.' });
  } finally {
    conn.release();
  }
}

/**
 * DELETE /api/taxes/groups/:id
 */
async function deleteTaxGroup(req, res) {
  try {
    const businessId = getBusinessId(req);
    const groupId = parseInt(req.params.id, 10);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    if (!Number.isFinite(groupId) || groupId <= 0) {
      return res.status(400).json({ success: false, message: 'Invalid tax group ID.' });
    }

    const [existingRows] = await db.execute(
      'SELECT id FROM tax_groups WHERE id = ? AND business_id = ? LIMIT 1',
      [groupId, businessId]
    );
    if (existingRows.length === 0) {
      return res.status(404).json({ success: false, message: 'Tax group not found.' });
    }
    if (!(await authorizeTaxEntityAccess('tax_group_locations', 'tax_group_id', groupId, req))) {
      return res.status(403).json({ success: false, message: 'You do not have access to this tax group for the current location.' });
    }

    await db.execute('DELETE FROM tax_group_locations WHERE tax_group_id = ?', [groupId]);
    await db.execute('DELETE FROM tax_groups WHERE id = ? AND business_id = ?', [groupId, businessId]);

    // Clear active_tax_group_id if it pointed to this deleted group
    await db.execute(
      `UPDATE settings SET setting_value = '' WHERE business_id = ? AND setting_key = ? AND setting_value = ?`,
      [businessId, ACTIVE_TAX_GROUP_KEY, String(groupId)]
    );

    const { locationId, allowedLocationIds } = getReadLocationFilter(req);
    const settingLocId = await resolveSettingReadLocId(req, businessId);
    const [taxGroups, bizTaxCfg] = await Promise.all([
      fetchTaxGroupsForBusiness(db, businessId, { locationId, allowedLocationIds }),
      getBusinessTaxConfig(db, businessId, { locationId: settingLocId }),
    ]);
    return res.status(200).json({
      success: true,
      message: 'Tax group deleted successfully.',
      tax_groups: taxGroups,
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
    });
  } catch (error) {
    console.error('deleteTaxGroup error:', error);
    return res.status(500).json({ success: false, message: 'Failed to delete tax group.' });
  }
}

/**
 * PUT /api/taxes/active-group
 * Sets (or clears) the business-level active Tax Group used across POS & Smart Ordering carts.
 */
async function setActiveTaxGroup(req, res) {
  try {
    const businessId = getBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    const locCheck = await resolveWriteLocationIds(req, { multi: false, requireActive: false });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({ success: false, message: locCheck.message });
    }
    const targetLocationId = locCheck.locationIds[0];
    const rawGroupId = req.body?.tax_group_id ?? req.body?.active_tax_group_id ?? null;
    await setBusinessActiveTaxGroup(db, businessId, rawGroupId, targetLocationId);

    const [bizTaxCfg, taxes, taxGroups] = await Promise.all([
      getBusinessTaxConfig(db, businessId, { locationId: targetLocationId }),
      fetchTaxesForBusiness(db, businessId, { locationId: targetLocationId }),
      fetchTaxGroupsForBusiness(db, businessId, { locationId: targetLocationId }),
    ]);

    return res.status(200).json({
      success: true,
      location_id: targetLocationId,
      message: bizTaxCfg.activeTaxGroup
        ? `Active Tax Group set to "${bizTaxCfg.activeTaxGroup.name}".`
        : 'Default single tax rate activated.',
      active_tax_group_id: bizTaxCfg.activeTaxGroupId,
      active_tax_group: bizTaxCfg.activeTaxGroup,
      default_tax_percentage: bizTaxCfg.fallbackTaxPercentage,
      taxes,
      tax_groups: taxGroups,
    });
  } catch (error) {
    if (error.status) {
      return res.status(error.status).json({ success: false, message: error.message });
    }
    console.error('setActiveTaxGroup error:', error);
    return res.status(500).json({ success: false, message: 'Failed to update active tax group.' });
  }
}

module.exports = {
  getTaxesAndGroups,
  createTax,
  updateTax,
  deleteTax,
  getTaxGroups,
  createTaxGroup,
  updateTaxGroup,
  deleteTaxGroup,
  setActiveTaxGroup,
};
