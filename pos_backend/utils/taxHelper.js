const db = require('../config/db');

const ACTIVE_TAX_GROUP_KEY = 'active_tax_group_id';

function round2(value) {
  const num = Number(value) || 0;
  return Math.round((num + Number.EPSILON) * 100) / 100;
}

function roundPct(value) {
  const num = Number(value) || 0;
  return Math.round((num + Number.EPSILON) * 10000) / 10000;
}

function parseJsonField(raw, fallback = null) {
  if (raw === undefined || raw === null || raw === '') return fallback;
  if (typeof raw === 'object') return raw;
  if (typeof raw === 'string') {
    try {
      return JSON.parse(raw);
    } catch (_) {
      return fallback;
    }
  }
  return fallback;
}

function normalizeTaxRow(row) {
  if (!row) return null;
  return {
    id: Number(row.id),
    tax_id: Number(row.id),
    business_id: row.business_id != null ? String(row.business_id) : null,
    name: String(row.name || '').trim(),
    percentage: roundPct(row.percentage),
    status: row.status || 'Active',
    created_at: row.created_at || null,
    updated_at: row.updated_at || null,
  };
}

/**
 * Queries all (or active) individual taxes for a business.
 */
async function fetchTaxesForBusiness(runner = db, businessId, { activeOnly = false } = {}) {
  const bId = String(businessId || '').trim();
  if (!bId) return [];
  const statusClause = activeOnly ? " AND status = 'Active'" : '';
  const [rows] = await runner.execute(
    `SELECT id, business_id, name, percentage, status, created_at, updated_at
     FROM taxes
     WHERE business_id = ?${statusClause}
     ORDER BY id ASC`,
    [bId]
  );
  return rows.map(normalizeTaxRow);
}

/**
 * Queries tax groups with their ordered individual taxes for a business.
 */
async function fetchTaxGroupsForBusiness(runner = db, businessId, { activeOnly = false } = {}) {
  const bId = String(businessId || '').trim();
  if (!bId) return [];
  const statusClause = activeOnly ? " AND status = 'Active'" : '';
  const [groupRows] = await runner.execute(
    `SELECT id, business_id, name, description, status, created_at, updated_at
     FROM tax_groups
     WHERE business_id = ?${statusClause}
     ORDER BY id ASC`,
    [bId]
  );
  if (groupRows.length === 0) return [];

  const groupIds = groupRows.map((g) => Number(g.id));
  const placeholders = groupIds.map(() => '?').join(',');
  const taxStatusClause = activeOnly ? " AND t.status = 'Active'" : '';
  const [itemRows] = await runner.execute(
    `SELECT tgt.tax_group_id, tgt.display_order,
            t.id, t.business_id, t.name, t.percentage, t.status
     FROM tax_group_taxes tgt
     JOIN taxes t ON t.id = tgt.tax_id
     WHERE tgt.tax_group_id IN (${placeholders})
       AND t.business_id = ?${taxStatusClause}
     ORDER BY tgt.tax_group_id ASC, tgt.display_order ASC, tgt.id ASC`,
    [...groupIds, bId]
  );

  const itemsByGroup = new Map();
  for (const r of itemRows) {
    const gid = Number(r.tax_group_id);
    if (!itemsByGroup.has(gid)) itemsByGroup.set(gid, []);
    itemsByGroup.get(gid).push({
      id: Number(r.id),
      tax_id: Number(r.id),
      name: String(r.name || '').trim(),
      percentage: roundPct(r.percentage),
      status: r.status || 'Active',
      display_order: Number(r.display_order || 0),
    });
  }

  return groupRows.map((g) => {
    const taxes = itemsByGroup.get(Number(g.id)) || [];
    const totalPercentage = roundPct(
      taxes.reduce((sum, t) => sum + (Number(t.percentage) || 0), 0)
    );
    return {
      id: Number(g.id),
      business_id: String(g.business_id),
      name: String(g.name || '').trim(),
      description: g.description != null ? String(g.description) : null,
      status: g.status || 'Active',
      total_percentage: totalPercentage,
      tax_ids: taxes.map((t) => t.id),
      taxes,
      created_at: g.created_at || null,
      updated_at: g.updated_at || null,
    };
  });
}

/**
 * Fetches default tax percentage configured in settings for the business.
 */
async function getBusinessDefaultTaxPercentage(runner = db, businessId) {
  const bId = String(businessId || '').trim();
  if (!bId) return 5.0;
  try {
    const [rows] = await runner.execute(
      `SELECT setting_value FROM settings WHERE business_id = ? AND setting_key = 'tax_percentage' LIMIT 1`,
      [bId]
    );
    if (rows.length > 0) {
      const parsed = parseFloat(rows[0].setting_value);
      if (Number.isFinite(parsed) && parsed >= 0) return parsed;
    }
  } catch (_) {
    // fallback below
  }
  return 5.0;
}

/**
 * Validates that a candidate tax_group_id belongs to businessId (or returns null).
 */
async function resolveValidTaxGroupId(runner = db, businessId, rawTaxGroupId) {
  if (rawTaxGroupId === undefined || rawTaxGroupId === null || String(rawTaxGroupId).trim() === '') {
    return null;
  }
  const gid = parseInt(rawTaxGroupId, 10);
  if (!Number.isFinite(gid) || gid <= 0) {
    const err = new Error('Invalid tax_group_id.');
    err.status = 400;
    throw err;
  }
  const [rows] = await runner.execute(
    'SELECT id FROM tax_groups WHERE id = ? AND business_id = ? LIMIT 1',
    [gid, String(businessId).trim()]
  );
  if (rows.length === 0) {
    const err = new Error('Selected Tax Group does not exist for this business.');
    err.status = 400;
    throw err;
  }
  return gid;
}

/**
 * Reads the business-level Tax Configuration (active cart Tax Group + fallback rate).
 * When `overrideTaxGroupId` is provided:
 *   - explicit null/''/0 selects fallback mode (no Tax Group)
 *   - positive integer resolves that group (falling back gracefully if not found/inactive unless strict)
 */
async function getBusinessTaxConfig(runner = db, businessId, { overrideTaxGroupId = undefined } = {}) {
  const bId = String(businessId || '').trim();
  if (!bId) {
    return {
      fallbackTaxPercentage: 5.0,
      activeTaxGroupId: null,
      activeTaxGroup: null,
      effectiveTaxPercentage: 5.0,
    };
  }

  let fallbackTaxPercentage = 5.0;
  let storedGroupId = null;

  try {
    const [rows] = await runner.execute(
      `SELECT setting_key, setting_value
       FROM settings
       WHERE business_id = ? AND setting_key IN ('tax_percentage', ?)`,
      [bId, ACTIVE_TAX_GROUP_KEY]
    );
    for (const r of rows) {
      if (r.setting_key === 'tax_percentage') {
        const parsed = parseFloat(r.setting_value);
        if (Number.isFinite(parsed) && parsed >= 0) fallbackTaxPercentage = parsed;
      } else if (r.setting_key === ACTIVE_TAX_GROUP_KEY) {
        const gid = parseInt(r.setting_value, 10);
        if (Number.isFinite(gid) && gid > 0) storedGroupId = gid;
      }
    }
  } catch (_) {}

  let targetGroupId = storedGroupId;
  if (overrideTaxGroupId !== undefined) {
    if (overrideTaxGroupId === null || String(overrideTaxGroupId).trim() === '' || Number(overrideTaxGroupId) === 0) {
      targetGroupId = null;
    } else {
      const parsedOverride = parseInt(overrideTaxGroupId, 10);
      if (Number.isFinite(parsedOverride) && parsedOverride > 0) {
        targetGroupId = parsedOverride;
      }
    }
  }

  let activeTaxGroup = null;
  if (targetGroupId) {
    const activeGroups = await fetchTaxGroupsForBusiness(runner, bId, { activeOnly: true });
    const found = activeGroups.find((g) => g.id === targetGroupId) || null;
    if (found && Array.isArray(found.taxes) && found.taxes.length > 0) {
      activeTaxGroup = found;
    } else if (overrideTaxGroupId !== undefined && storedGroupId) {
      const fallbackFound = activeGroups.find((g) => g.id === storedGroupId) || null;
      if (fallbackFound && Array.isArray(fallbackFound.taxes) && fallbackFound.taxes.length > 0) {
        activeTaxGroup = fallbackFound;
      }
    }
  }

  const effectiveTaxPercentage = activeTaxGroup
    ? roundPct(activeTaxGroup.total_percentage)
    : roundPct(fallbackTaxPercentage);

  return {
    fallbackTaxPercentage: roundPct(fallbackTaxPercentage),
    activeTaxGroupId: activeTaxGroup ? activeTaxGroup.id : null,
    activeTaxGroup,
    effectiveTaxPercentage,
  };
}

/**
 * Saves or clears the business-level active Tax Group in `settings`.
 */
async function setBusinessActiveTaxGroup(runner = db, businessId, rawTaxGroupId) {
  const bId = String(businessId || '').trim();
  if (!bId) {
    const err = new Error('Business ID is required.');
    err.status = 400;
    throw err;
  }
  const resolvedId = await resolveValidTaxGroupId(runner, bId, rawTaxGroupId);
  const valStr = resolvedId ? String(resolvedId) : '';
  await runner.execute(
    `INSERT INTO settings (setting_key, setting_value, business_id)
     VALUES (?, ?, ?)
     ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)`,
    [ACTIVE_TAX_GROUP_KEY, valStr, bId]
  );
  return resolvedId;
}

module.exports = {
  ACTIVE_TAX_GROUP_KEY,
  round2,
  roundPct,
  parseJsonField,
  normalizeTaxRow,
  fetchTaxesForBusiness,
  fetchTaxGroupsForBusiness,
  getBusinessDefaultTaxPercentage,
  resolveValidTaxGroupId,
  getBusinessTaxConfig,
  setBusinessActiveTaxGroup,
};
