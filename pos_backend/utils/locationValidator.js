const db = require('../config/db');

const LOCATION_SELECT_FIELDS = `
  id, business_id, location_code, name, email, phone, address,
  addr_line1, addr_line2, city, state, postal_code, country,
  timezone, is_default, status, created_at, updated_at
`;

const LOCATION_SELECT_FIELDS_L = `
  l.id, l.business_id, l.location_code, l.name, l.email, l.phone, l.address,
  l.addr_line1, l.addr_line2, l.city, l.state, l.postal_code, l.country,
  l.timezone, l.is_default, l.status, l.created_at, l.updated_at
`;

/**
 * Extract raw location identifier from headers, query, or body.
 */
function extractRawLocationId(req) {
  const candidates = [
    req.headers?.['x-location-id'],
    req.headers?.['location-id'],
    req.query?.location_id,
    req.query?.locationId,
    req.body?.location_id,
    req.body?.locationId,
  ];
  for (const candidate of candidates) {
    if (candidate !== undefined && candidate !== null) {
      const trimmed = String(candidate).trim();
      if (trimmed !== '') return trimmed;
    }
  }
  return null;
}

function isAllLocationsToken(raw) {
  return String(raw || '').trim().toLowerCase() === 'all';
}

/**
 * Parse single or multi-value `location_ids` payloads into unique positive integer IDs.
 */
function parseLocationIds(raw) {
  if (raw === undefined || raw === null || raw === '') return [];
  let arr = [];
  if (Array.isArray(raw)) {
    arr = raw;
  } else if (typeof raw === 'string') {
    const trimmed = raw.trim();
    if (!trimmed) return [];
    if (trimmed.startsWith('[')) {
      try {
        const parsed = JSON.parse(trimmed);
        arr = Array.isArray(parsed) ? parsed : [];
      } catch (_) {
        arr = trimmed.split(',');
      }
    } else {
      arr = trimmed.split(',');
    }
  } else {
    arr = [raw];
  }

  const seen = new Set();
  const clean = [];
  for (const item of arr) {
    const num = parseInt(item, 10);
    if (Number.isFinite(num) && num > 0 && !seen.has(num)) {
      seen.add(num);
      clean.push(num);
    }
  }
  return clean;
}

/**
 * Fetch (or lazily ensure) the default location for `businessId`.
 */
async function getDefaultLocationForBusiness(businessId, runner = db) {
  const bizId = String(businessId || '').trim();
  if (!bizId) return null;

  const [rows] = await runner.execute(
    `SELECT ${LOCATION_SELECT_FIELDS}
       FROM locations
      WHERE business_id = ?
      ORDER BY is_default DESC, CASE WHEN status = 'Active' THEN 0 ELSE 1 END, id ASC
      LIMIT 1`,
    [bizId]
  );
  if (rows.length > 0) return rows[0];

  // Auto-seed default Main Location if a valid business (in businesses or users) lacks one
  let [bizRows] = await runner.execute(
    'SELECT business_id, email, phone, address, addr_line1, addr_line2, status FROM businesses WHERE business_id = ? LIMIT 1',
    [bizId]
  );
  if (bizRows.length === 0) {
    [bizRows] = await runner.execute(
      `SELECT business_id, email, phone, NULL AS address, NULL AS addr_line1, NULL AS addr_line2, status
         FROM users
        WHERE business_id = ?
        ORDER BY CASE WHEN role = 'Admin' THEN 0 ELSE 1 END, id ASC
        LIMIT 1`,
      [bizId]
    );
  }
  if (bizRows.length === 0) return null;

  const b = bizRows[0];
  const locStatus = String(b.status || 'Active') === 'Inactive' ? 'Inactive' : 'Active';
  try {
    const [ins] = await runner.execute(
      `INSERT INTO locations
         (business_id, location_code, name, email, phone, address, addr_line1, addr_line2, is_default, status)
       VALUES (?, 'MAIN', 'Main Location', ?, ?, ?, ?, ?, 1, ?)`,
      [bizId, b.email || null, b.phone || null, b.address || null, b.addr_line1 || null, b.addr_line2 || null, locStatus]
    );
    const newId = ins.insertId;
    await runner.execute('UPDATE businesses SET default_location_id = ? WHERE business_id = ?', [newId, bizId]);
    const { seedDefaultSettingsForLocation } = require('../config/ensureSchema');
    await seedDefaultSettingsForLocation(bizId, newId, runner);
    const [created] = await runner.execute(`SELECT ${LOCATION_SELECT_FIELDS} FROM locations WHERE id = ? LIMIT 1`, [newId]);
    return created[0] || null;
  } catch (_) {
    // Handle concurrent creation race cleanly
    const [retry] = await runner.execute(
      `SELECT ${LOCATION_SELECT_FIELDS}
         FROM locations
        WHERE business_id = ?
        ORDER BY is_default DESC, id ASC LIMIT 1`,
      [bizId]
    );
    return retry[0] || null;
  }
}

/**
 * Resolve all locations a user (or anonymous/POS/Smart Ordering request) may access.
 * - Admin / SuperAdmin / anonymous public caller: all locations for `businessId`
 * - Staff: strictly locations mapped in `user_locations`
 */
async function getAuthorizedLocationsForUser(
  businessId,
  user = null,
  runner = db,
  { includeInactive = false } = {}
) {
  const bizId = String(businessId || '').trim();
  if (!bizId) return [];

  const statusFilter = includeInactive ? '' : " AND l.status = 'Active'";
  const role = user && user.role ? String(user.role).trim() : null;

  if (role === 'Staff' && user.id) {
    const [mappedRows] = await runner.execute(
      `SELECT ${LOCATION_SELECT_FIELDS_L}
         FROM locations l
         INNER JOIN user_locations ul ON ul.location_id = l.id
        WHERE ul.user_id = ?
          AND l.business_id = ?${statusFilter}
        ORDER BY l.is_default DESC, l.name ASC`,
      [user.id, bizId]
    );
    return mappedRows;
  }

  let [allRows] = await runner.execute(
    `SELECT ${LOCATION_SELECT_FIELDS_L}
       FROM locations l
      WHERE l.business_id = ?${statusFilter}
      ORDER BY l.is_default DESC, l.name ASC`,
    [bizId]
  );

  // Lazily bootstrap default location if none exists yet (unless inactive filter removed all)
  if (allRows.length === 0) {
    const def = await getDefaultLocationForBusiness(bizId, runner);
    if (def && (includeInactive || def.status === 'Active')) {
      allRows = [def];
    }
  }
  return allRows;
}

/**
 * Derive location_id from operational context (terminal_id, table_id, floor_id, cash_shift_id, order_id)
 * when legacy POS or Smart Ordering callers omit `location_id`.
 */
async function resolveLocationIdFromContext(businessId, req, runner = db) {
  const bizId = String(businessId || '').trim();
  if (!bizId) return null;

  const rawTerm = req.headers?.['x-terminal-id'] ?? req.query?.terminal_id ?? req.body?.terminal_id;
  const termId = parseInt(rawTerm, 10);
  if (Number.isFinite(termId) && termId > 0) {
    const [rows] = await runner.execute(
      'SELECT location_id FROM terminals WHERE id = ? AND business_id = ? LIMIT 1',
      [termId, bizId]
    );
    if (rows[0]?.location_id) return Number(rows[0].location_id);
  }

  const rawTable = req.params?.tableId ?? req.query?.table_id ?? req.body?.table_id;
  const tableId = parseInt(rawTable, 10);
  if (Number.isFinite(tableId) && tableId > 0) {
    const [rows] = await runner.execute(
      'SELECT location_id FROM tables WHERE id = ? AND business_id = ? LIMIT 1',
      [tableId, bizId]
    );
    if (rows[0]?.location_id) return Number(rows[0].location_id);
  }

  const rawFloor = req.params?.floorId ?? req.query?.floor_id ?? req.body?.floor_id;
  const floorId = parseInt(rawFloor, 10);
  if (Number.isFinite(floorId) && floorId > 0) {
    const [rows] = await runner.execute(
      'SELECT location_id FROM floors WHERE id = ? AND business_id = ? LIMIT 1',
      [floorId, bizId]
    );
    if (rows[0]?.location_id) return Number(rows[0].location_id);
  }

  const rawShift = req.query?.shift_id ?? req.query?.cash_shift_id ?? req.body?.shift_id ?? req.body?.cash_shift_id;
  const shiftId = parseInt(rawShift, 10);
  if (Number.isFinite(shiftId) && shiftId > 0) {
    const [rows] = await runner.execute(
      'SELECT location_id FROM cash_shifts WHERE id = ? AND business_id = ? LIMIT 1',
      [shiftId, bizId]
    );
    if (rows[0]?.location_id) return Number(rows[0].location_id);
  }

  const defLoc = await getDefaultLocationForBusiness(bizId, runner);
  return defLoc ? Number(defLoc.id) : null;
}

/**
 * Validate a single or array of location IDs against `businessId` (and optionally Staff access & Active status).
 */
async function validateLocationIdsForBusiness(
  businessId,
  rawLocationIds,
  { runner = db, requireActive = false, user = null } = {}
) {
  const bizId = String(businessId || '').trim();
  const ids = parseLocationIds(rawLocationIds);
  if (ids.length === 0) {
    return { valid: false, statusCode: 400, message: 'At least one valid location_id is required.', locationIds: [] };
  }

  const placeholders = ids.map(() => '?').join(',');
  const [rows] = await runner.execute(
    `SELECT ${LOCATION_SELECT_FIELDS}
       FROM locations
      WHERE business_id = ? AND id IN (${placeholders})`,
    [bizId, ...ids]
  );

  if (rows.length !== ids.length) {
    const found = new Set(rows.map((r) => Number(r.id)));
    const missing = ids.filter((id) => !found.has(id));
    return {
      valid: false,
      statusCode: 404,
      message: `Location(s) [${missing.join(', ')}] do not exist for this business.`,
      locationIds: [],
    };
  }

  if (requireActive) {
    const inactive = rows.filter((r) => r.status !== 'Active');
    if (inactive.length > 0) {
      return {
        valid: false,
        statusCode: 400,
        message: `Location "${inactive[0].name}" is currently Inactive.`,
        locationIds: [],
      };
    }
  }

  if (user && String(user.role || '').trim() === 'Staff') {
    const allowed = await getAuthorizedLocationsForUser(bizId, user, runner, { includeInactive: !requireActive });
    const allowedSet = new Set(allowed.map((l) => Number(l.id)));
    const forbidden = ids.filter((id) => !allowedSet.has(id));
    if (forbidden.length > 0) {
      return {
        valid: false,
        statusCode: 403,
        message: 'Forbidden: You are not authorized to access one or more selected locations.',
        locationIds: [],
      };
    }
  }

  // Preserve requested ordering
  const byId = new Map(rows.map((r) => [Number(r.id), r]));
  return {
    valid: true,
    locationIds: ids,
    locations: ids.map((id) => byId.get(id)).filter(Boolean),
  };
}

/**
 * Helper for controllers to obtain concrete target locationIds for writes:
 * Uses `req.body.location_ids` if provided, else `req.body.location_id`, else `req.locationId`,
 * else default location when legacy callers omit it. Rejects `'all'` on single-location endpoints.
 */
async function resolveWriteLocationIds(req, { multi = false, requireActive = true } = {}) {
  const bizId = String(
    req?.businessId ||
    req?.user?.business_id ||
    req?.body?.business_id ||
    req?.body?.businessId ||
    req?.query?.business_id ||
    req?.query?.businessId ||
    ''
  ).trim();
  const bodyIds = parseLocationIds(req.body?.location_ids);
  if (multi && bodyIds.length > 0) {
    return validateLocationIdsForBusiness(bizId, bodyIds, { requireActive, user: req.user });
  }

  const explicitSingle = req.body?.location_id ?? req.body?.locationId ?? req.locationId;
  if (explicitSingle !== undefined && explicitSingle !== null && String(explicitSingle).trim() !== '' && !isAllLocationsToken(explicitSingle)) {
    const parsed = parseInt(explicitSingle, 10);
    if (!Number.isFinite(parsed) || parsed <= 0) {
      return { valid: false, statusCode: 400, message: 'Invalid location_id.', locationIds: [] };
    }
    return validateLocationIdsForBusiness(bizId, [parsed], { requireActive, user: req.user });
  }

  if (req.locationScope === 'all') {
    if (multi && Array.isArray(req.allowedLocationIds) && req.allowedLocationIds.length > 0) {
      return {
        valid: true,
        locationIds: req.allowedLocationIds,
        locations: req.authorizedLocations || [],
      };
    }
    return {
      valid: false,
      statusCode: 400,
      message: 'Please select a specific location before performing this operation.',
      locationIds: [],
    };
  }

  const def = await getDefaultLocationForBusiness(bizId);
  if (!def) {
    return { valid: false, statusCode: 400, message: 'No active location configured for this business.', locationIds: [] };
  }
  return validateLocationIdsForBusiness(bizId, [def.id], { requireActive, user: req.user });
}

/**
 * Helper to build a safe parameterized SQL predicate for single OR authorized-multi location reads.
 * Returns `{ clause, params }` matching `${columnSql} = ?` or `${columnSql} IN (...)`.
 */
function buildLocationFilterSql(columnSql, req) {
  if (!req || (!req.locationScope && req.locationId === undefined && req.allowedLocationIds === undefined)) {
    return { clause: '1 = 1', params: [] };
  }
  if (req.locationId && Number.isFinite(Number(req.locationId))) {
    return { clause: `${columnSql} = ?`, params: [Number(req.locationId)] };
  }
  const allowed = Array.isArray(req.allowedLocationIds) ? req.allowedLocationIds.filter((n) => Number.isFinite(Number(n))) : [];
  if (allowed.length === 1) {
    return { clause: `${columnSql} = ?`, params: [allowed[0]] };
  }
  if (allowed.length > 1) {
    return {
      clause: `${columnSql} IN (${allowed.map(() => '?').join(',')})`,
      params: [...allowed],
    };
  }
  return { clause: '1 = 0', params: [] };
}

function buildOptionalLocationFilterSql(columnSql, { locationId = null, allowedLocationIds = null } = {}) {
  if (locationId !== undefined && locationId !== null && Number.isFinite(Number(locationId)) && Number(locationId) > 0) {
    return { clause: ` AND ${columnSql} = ?`, params: [Number(locationId)] };
  }
  if (Array.isArray(allowedLocationIds)) {
    const allowed = allowedLocationIds.map((n) => Number(n)).filter((n) => Number.isFinite(n) && n > 0);
    if (allowed.length === 0) return { clause: ' AND 1 = 0', params: [] };
    if (allowed.length === 1) return { clause: ` AND ${columnSql} = ?`, params: [allowed[0]] };
    return { clause: ` AND ${columnSql} IN (${allowed.map(() => '?').join(',')})`, params: allowed };
  }
  return { clause: '', params: [] };
}

/**
 * Helper for junction table EXISTS filtering (multi-location assignable entities).
 */
function buildJunctionLocationFilterSql(junctionTable, fkColumn, parentAlias, req) {
  const locClause = buildLocationFilterSql(`loc_map.location_id`, req);
  if (locClause.clause === '1 = 0') {
    return { clause: '1 = 0', params: [] };
  }
  return {
    clause: `EXISTS (
      SELECT 1 FROM \`${junctionTable}\` loc_map
       WHERE loc_map.\`${fkColumn}\` = ${parentAlias}.id
         AND ${locClause.clause}
    )`,
    params: locClause.params,
  };
}

/**
 * Batch-load `{ entityId -> [{ id, name, location_code, status }] }` from a junction table.
 */
async function hydrateLocationsMap(junctionTable, fkColumn, entityIds = [], runner = db) {
  const ids = [...new Set((entityIds || []).map((x) => parseInt(x, 10)).filter((x) => Number.isFinite(x) && x > 0))];
  const map = new Map();
  if (ids.length === 0) return map;

  const placeholders = ids.map(() => '?').join(',');
  const [rows] = await runner.execute(
    `SELECT m.\`${fkColumn}\` AS entity_id,
            l.id, l.name, l.location_code, l.is_default, l.status
       FROM \`${junctionTable}\` m
       INNER JOIN locations l ON l.id = m.location_id
      WHERE m.\`${fkColumn}\` IN (${placeholders})
      ORDER BY l.is_default DESC, l.name ASC`,
    ids
  );

  for (const r of rows) {
    const eid = Number(r.entity_id);
    if (!map.has(eid)) map.set(eid, []);
    map.get(eid).push({
      id: Number(r.id),
      name: r.name,
      location_code: r.location_code,
      is_default: Boolean(r.is_default),
      status: r.status,
    });
  }
  return map;
}

/**
 * Replace all location assignments for a multi-location entity inside an active DB connection/runner.
 */
async function syncEntityLocations(runner, junctionTable, fkColumn, businessId, entityId, locationIds = []) {
  const cleanIds = parseLocationIds(locationIds);
  const eid = parseInt(entityId, 10);
  const bizId = String(businessId || '').trim();
  if (!bizId || !Number.isFinite(eid) || eid <= 0) return [];

  await runner.execute(
    `DELETE FROM \`${junctionTable}\` WHERE \`${fkColumn}\` = ? AND business_id = ?`,
    [eid, bizId]
  );

  for (const locId of cleanIds) {
    await runner.execute(
      `INSERT IGNORE INTO \`${junctionTable}\` (business_id, \`${fkColumn}\`, location_id)
       VALUES (?, ?, ?)`,
      [bizId, eid, locId]
    );
  }
  return cleanIds;
}

/**
 * Resolve concrete location IDs assigned to a single entity.
 */
async function getEntityLocationIds(runner, junctionTable, fkColumn, entityId) {
  const eid = parseInt(entityId, 10);
  if (!Number.isFinite(eid) || eid <= 0) return [];
  const [rows] = await runner.execute(
    `SELECT location_id FROM \`${junctionTable}\` WHERE \`${fkColumn}\` = ? ORDER BY location_id ASC`,
    [eid]
  );
  return rows.map((r) => Number(r.location_id)).filter((n) => Number.isFinite(n) && n > 0);
}

module.exports = {
  LOCATION_SELECT_FIELDS,
  extractRawLocationId,
  isAllLocationsToken,
  parseLocationIds,
  getDefaultLocationForBusiness,
  getAuthorizedLocationsForUser,
  resolveLocationIdFromContext,
  validateLocationIdsForBusiness,
  resolveWriteLocationIds,
  buildLocationFilterSql,
  buildOptionalLocationFilterSql,
  buildJunctionLocationFilterSql,
  hydrateLocationsMap,
  syncEntityLocations,
  getEntityLocationIds,
};
