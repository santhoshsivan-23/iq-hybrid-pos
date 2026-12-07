/**
 * POS user management for the Terminal Management Portal.
 *
 * These are the accounts that sign in to the Desktop POS and the Mobile POS.
 * They are stored in the same `users` table as the business owner created at
 * registration, sharing that owner's business_id, and are always role 'Staff'.
 *
 * The owner's own Admin row is listed for context but is not editable here —
 * it is the account that grants access to this page, so letting the page
 * delete or deactivate it is how a business locks itself out. The owner edits
 * that record through the Account screen instead.
 */

const bcrypt = require('bcryptjs');
const db = require('../config/db');
const { isValidEmail, passwordPolicyError } = require('../utils/validators');
const {
  resolveWriteLocationIds,
  buildJunctionLocationFilterSql,
  hydrateLocationsMap,
  syncEntityLocations,
  getEntityLocationIds,
} = require('../utils/locationValidator');

const STATUSES = ['Active', 'Inactive'];
const COMMISSION_MODES = ['none', 'user', 'business', 'both'];

// Never selected with `SELECT *` — the password hash must not leave the server.
const PUBLIC_COLUMNS = `id, business_id, username, email, role, status,
                        sales_commission_percentage, commission_mode, created_at, updated_at`;

/**
 * Validates an optional, nullable sales commission percentage (0–100).
 * Empty strings or null normalize cleanly to SQL NULL.
 */
function parseCommissionPercentage(raw) {
  if (raw === undefined) {
    return { ok: true, provided: false, value: null };
  }
  if (raw === null || String(raw).trim() === '') {
    return { ok: true, provided: true, value: null };
  }
  const num = Number(raw);
  if (!Number.isFinite(num) || num < 0 || num > 100) {
    return {
      ok: false,
      message: 'Sales commission percentage must be a number between 0 and 100.',
    };
  }
  return {
    ok: true,
    provided: true,
    value: Math.round(num * 100) / 100,
  };
}

function parseCommissionGroupIds(raw) {
  if (raw === undefined) {
    return { provided: false, ids: [] };
  }
  if (raw === null) {
    return { provided: true, ids: [] };
  }
  if (!Array.isArray(raw)) {
    return { ok: false, message: 'commission_group_ids must be an array.' };
  }
  const seen = new Set();
  const ids = [];
  for (const item of raw) {
    const id = parseInt(item, 10);
    if (!Number.isFinite(id) || id <= 0) {
      return { ok: false, message: 'commission_group_ids must contain valid numeric IDs.' };
    }
    if (!seen.has(id)) {
      seen.add(id);
      ids.push(id);
    }
  }
  return { ok: true, provided: true, ids };
}

function parseCommissionMode(raw, { isCreate, existingMode = null, commissionPct = null, hasGroups = false }) {
  if (raw === undefined || raw === null || String(raw).trim() === '') {
    if (isCreate) {
      return {
        ok: true,
        value: (commissionPct !== null || hasGroups) ? 'user' : 'business',
      };
    }
    return {
      ok: true,
      value: existingMode && COMMISSION_MODES.includes(existingMode) ? existingMode : 'none',
    };
  }
  const normalized = String(raw).trim().toLowerCase();
  if (!COMMISSION_MODES.includes(normalized)) {
    return {
      ok: false,
      message: 'commission_mode must be none, user, business, or both.',
    };
  }
  return { ok: true, value: normalized };
}

async function verifyOwnedCommissionGroups(conn, businessId, groupIds) {
  if (!groupIds || groupIds.length === 0) return { ok: true };
  const ph = groupIds.map(() => '?').join(', ');
  const [rows] = await conn.execute(
    `SELECT id FROM commission_groups
      WHERE business_id = ? AND is_deleted = 0 AND id IN (${ph})`,
    [businessId, ...groupIds]
  );
  if (rows.length !== groupIds.length) {
    return {
      ok: false,
      message: 'One or more selected commission groups do not belong to this business or were deleted.',
    };
  }
  return { ok: true };
}

async function hydrateUsersCommissionGroups(usersList, businessId) {
  if (!Array.isArray(usersList) || usersList.length === 0) return usersList;
  const byUser = new Map();
  const userIds = usersList.map((u) => Number(u.id)).filter((id) => Number.isFinite(id) && id > 0);
  if (userIds.length > 0) {
    try {
      const ph = userIds.map(() => '?').join(', ');
      const [rows] = await db.execute(
        `SELECT ucg.user_id, cg.id, cg.name, cg.target_type, cg.commission_type,
                cg.minimum_units, cg.minimum_order_amount, cg.commission_value, cg.status
           FROM user_commission_groups ucg
           INNER JOIN commission_groups cg ON cg.id = ucg.commission_group_id
          WHERE ucg.business_id = ?
            AND cg.business_id = ?
            AND cg.is_deleted = 0
            AND ucg.user_id IN (${ph})
          ORDER BY cg.name ASC`,
        [businessId, businessId, ...userIds]
      );
      for (const r of rows) {
        const uid = Number(r.user_id);
        if (!byUser.has(uid)) byUser.set(uid, []);
        byUser.get(uid).push({
          id: Number(r.id),
          name: r.name,
          target_type: r.target_type,
          commission_type: r.commission_type,
          minimum_units: Number(r.minimum_units || 0),
          minimum_amount: Math.round((Number(r.minimum_order_amount) || 0) * 100) / 100,
          commission_value: Math.round((Number(r.commission_value) || 0) * 100) / 100,
          status: r.status,
        });
      }
    } catch (err) {
      if (err && err.code !== 'ER_NO_SUCH_TABLE') throw err;
    }
  }
  const locMap = await hydrateLocationsMap('user_locations', 'user_id', userIds, db);
  return usersList.map((u) => {
    const groups = byUser.get(Number(u.id)) || [];
    const locs = locMap.get(Number(u.id)) || [];
    return {
      ...u,
      location_id: locs[0]?.id || null,
      location_ids: locs.map((l) => l.id),
      locations: locs,
      commission_mode:
        u.commission_mode || (u.sales_commission_percentage != null ? 'user' : 'none'),
      commission_group_ids: groups.map((g) => g.id),
      commission_groups: groups,
    };
  });
}

async function authorizeTargetUserLocation(existingUser, req) {
  if (!req || !req.locationScope) return true;
  if (existingUser.role === 'Admin') return true;
  const assignedLocs = await getEntityLocationIds(
    db,
    'user_locations',
    'user_id',
    existingUser.id
  );
  if (assignedLocs.length === 0) return true;
  if (req.locationScope === 'all') {
    const allowed = Array.isArray(req.allowedLocationIds) ? req.allowedLocationIds : [];
    return assignedLocs.some((lid) => allowed.includes(lid));
  }
  return assignedLocs.includes(Number(req.locationId));
}

/**
 * username and email are unique across the whole table, not per business, so
 * these checks deliberately do not filter by business_id: a collision with
 * another business's user would still break login, which resolves an
 * identifier to exactly one row.
 */
async function findConflict({ username, email, excludeId = null }) {
  const params = [username, email.toLowerCase()];
  let sql = 'SELECT id, username, email FROM users WHERE (username = ? OR email = ?)';

  if (excludeId !== null) {
    sql += ' AND id != ?';
    params.push(excludeId);
  }

  const [rows] = await db.execute(sql, params);
  if (rows.length === 0) return null;

  return rows[0].username === username
    ? 'Username is already taken.'
    : 'Email address is already registered.';
}

/** Load a user that belongs to the caller's business, or null. */
async function findOwnUser(id, businessId) {
  const [rows] = await db.execute(
    `SELECT ${PUBLIC_COLUMNS} FROM users WHERE id = ? AND business_id = ?`,
    [id, businessId]
  );
  if (!rows[0]) return null;
  const hydrated = await hydrateUsersCommissionGroups(rows, businessId);
  return hydrated[0];
}

// ─────────────────────────────────────────
// GET /api/users
// ─────────────────────────────────────────
async function getUsers(req, res) {
  try {
    const { page = 1, limit = 20, search = '' } = req.query;
    const pageNum = Math.max(1, parseInt(page, 10) || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 20);
    const offset = (pageNum - 1) * limitNum;
    const searchTerm = String(search).trim();

    const businessId = req.businessId || req.user.business_id;

    // Build WHERE clause — scoped to business and selected location(s)
    const whereParts = ['u.business_id = ?'];
    const params = [businessId];

    const statsWhereParts = ['u.business_id = ?'];
    const statsParams = [businessId];

    if (req.locationScope) {
      const jf = buildJunctionLocationFilterSql('user_locations', 'user_id', 'u', req);
      const locClause = `(u.role = 'Admin' OR ${jf.clause})`;
      whereParts.push(locClause);
      params.push(...jf.params);
      statsWhereParts.push(locClause);
      statsParams.push(...jf.params);
    }

    if (searchTerm) {
      whereParts.push('(u.username LIKE ? OR u.email LIKE ?)');
      const wildcard = `%${searchTerm}%`;
      params.push(wildcard, wildcard);
    }

    const whereStr = 'WHERE ' + whereParts.join(' AND ');
    const statsWhereStr = 'WHERE ' + statsWhereParts.join(' AND ');

    // Total count for pagination
    const [countResult] = await db.execute(
      `SELECT COUNT(*) AS total FROM users u ${whereStr}`,
      params
    );
    const total = countResult[0].total;

    // Aggregate stats (across authorized scope, not just current page)
    const [statsRows] = await db.execute(
      `SELECT
         COUNT(*) AS total_all,
         SUM(u.status = 'Active') AS active_count,
         SUM(u.status = 'Inactive') AS inactive_count
       FROM users u ${statsWhereStr}`,
      statsParams
    );
    const stats = statsRows[0] || { total_all: 0, active_count: 0, inactive_count: 0 };

    // Paginated data
    const [users] = await db.execute(
      `SELECT ${PUBLIC_COLUMNS}
         FROM users u
         ${whereStr}
         ORDER BY u.role = 'Admin' DESC, u.username ASC
         LIMIT ${limitNum} OFFSET ${offset}`,
      params
    );

    const hydratedUsers = await hydrateUsersCommissionGroups(users, businessId);
    const totalPages = Math.ceil(total / limitNum) || 1;

    return res.status(200).json({
      success: true,
      users: hydratedUsers,
      pagination: { total, page: pageNum, limit: limitNum, totalPages },
      stats: {
        total: Number(stats.total_all),
        active: Number(stats.active_count),
        inactive: Number(stats.inactive_count),
      },
    });
  } catch (error) {
    console.error('getUsers error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}


// ─────────────────────────────────────────
// POST /api/users
// ─────────────────────────────────────────
async function addUser(req, res) {
  let conn;
  try {
    const { business_id } = req.user;
    const {
      username,
      email,
      password,
      status,
      sales_commission_percentage,
      commission_mode,
      commission_group_ids,
    } = req.body;

    if (!username || String(username).trim() === '') {
      return res.status(400).json({ success: false, message: 'Username is required.' });
    }
    if (!email || String(email).trim() === '') {
      return res.status(400).json({ success: false, message: 'Email address is required.' });
    }
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        message: 'Please enter a valid email address.',
      });
    }
    if (!password) {
      return res.status(400).json({ success: false, message: 'Password is required.' });
    }

    const policyError = passwordPolicyError(password);
    if (policyError) {
      return res.status(400).json({ success: false, message: policyError });
    }
    if (status !== undefined && !STATUSES.includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Status must be either Active or Inactive.',
      });
    }

    const commissionRes = parseCommissionPercentage(sales_commission_percentage);
    if (!commissionRes.ok) {
      return res.status(400).json({
        success: false,
        message: commissionRes.message,
      });
    }

    const groupRes = parseCommissionGroupIds(commission_group_ids);
    if (groupRes.ok === false) {
      return res.status(400).json({ success: false, message: groupRes.message });
    }

    const modeRes = parseCommissionMode(commission_mode, {
      isCreate: true,
      commissionPct: commissionRes.value,
      hasGroups: groupRes.ids.length > 0,
    });
    if (!modeRes.ok) {
      return res.status(400).json({ success: false, message: modeRes.message });
    }

    const nextMode = modeRes.value;
    const allowsUserRules = nextMode === 'user' || nextMode === 'both';
    const nextCommissionPct = allowsUserRules ? commissionRes.value : null;
    const nextGroupIds = allowsUserRules ? groupRes.ids : [];

    const trimmedUsername = String(username).trim();
    const normalizedEmail = String(email).toLowerCase().trim();

    const conflict = await findConflict({
      username: trimmedUsername,
      email: normalizedEmail,
    });
    if (conflict) {
      return res.status(409).json({ success: false, message: conflict });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const writeLocationIds = locCheck.locationIds;

    const hashedPassword = await bcrypt.hash(password, 10);

    conn = await db.getConnection();
    await conn.beginTransaction();

    if (nextGroupIds.length > 0) {
      const grpCheck = await verifyOwnedCommissionGroups(conn, business_id, nextGroupIds);
      if (!grpCheck.ok) {
        await conn.rollback();
        conn.release();
        return res.status(400).json({ success: false, message: grpCheck.message });
      }
    }

    // Portal users inherit the caller's business and are always Staff — the
    // role is never taken from the request, so this endpoint cannot be used to
    // mint a second Admin for the business.
    const [result] = await conn.execute(
      `INSERT INTO users (business_id, username, email, password, role, status, sales_commission_percentage, commission_mode)
       VALUES (?, ?, ?, ?, 'Staff', ?, ?, ?)`,
      [
        business_id,
        trimmedUsername,
        normalizedEmail,
        hashedPassword,
        status || 'Active',
        nextCommissionPct,
        nextMode,
      ]
    );

    await syncEntityLocations(conn, 'user_locations', 'user_id', business_id, result.insertId, writeLocationIds);

    for (const gid of nextGroupIds) {
      await conn.execute(
        `INSERT INTO user_commission_groups (business_id, user_id, commission_group_id)
         VALUES (?, ?, ?)`,
        [business_id, result.insertId, gid]
      );
    }

    await conn.commit();
    conn.release();
    conn = null;

    const created = await findOwnUser(result.insertId, business_id);

    return res.status(201).json({
      success: true,
      message: 'User created successfully.',
      user: created,
    });
  } catch (error) {
    if (conn) {
      try { await conn.rollback(); } catch (_) {}
      conn.release();
    }
    if (error.code === 'ER_DUP_ENTRY') {
      return res.status(409).json({
        success: false,
        message: 'That username or email address is already in use.',
      });
    }
    console.error('addUser error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

// ─────────────────────────────────────────
// PUT /api/users/:id
// ─────────────────────────────────────────
async function updateUser(req, res) {
  let conn;
  try {
    const { business_id } = req.user;
    const { id } = req.params;
    const {
      username,
      email,
      password,
      status,
      sales_commission_percentage,
      commission_mode,
      commission_group_ids,
    } = req.body;

    const existing = await findOwnUser(id, business_id);
    if (!existing) {
      return res.status(404).json({ success: false, message: 'User not found.' });
    }
    if (existing.role === 'Admin') {
      return res.status(403).json({
        success: false,
        message: 'The administrator account cannot be edited here. Use the Account screen.',
      });
    }
    if (!(await authorizeTargetUserLocation(existing, req))) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: User is not assigned to the selected location.',
      });
    }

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

    if (!username || String(username).trim() === '') {
      return res.status(400).json({ success: false, message: 'Username is required.' });
    }
    if (!email || String(email).trim() === '') {
      return res.status(400).json({ success: false, message: 'Email address is required.' });
    }
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        message: 'Please enter a valid email address.',
      });
    }
    if (status !== undefined && !STATUSES.includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Status must be either Active or Inactive.',
      });
    }

    const commissionRes = parseCommissionPercentage(sales_commission_percentage);
    if (!commissionRes.ok) {
      return res.status(400).json({
        success: false,
        message: commissionRes.message,
      });
    }

    const groupRes = parseCommissionGroupIds(commission_group_ids);
    if (groupRes.ok === false) {
      return res.status(400).json({ success: false, message: groupRes.message });
    }

    const candidatePct = commissionRes.provided
      ? commissionRes.value
      : (existing.sales_commission_percentage ?? null);

    const modeRes = parseCommissionMode(commission_mode, {
      isCreate: false,
      existingMode: existing.commission_mode,
      commissionPct: candidatePct,
      hasGroups: groupRes.provided ? groupRes.ids.length > 0 : (existing.commission_group_ids || []).length > 0,
    });
    if (!modeRes.ok) {
      return res.status(400).json({ success: false, message: modeRes.message });
    }

    const nextMode = modeRes.value;
    const allowsUserRules = nextMode === 'user' || nextMode === 'both';
    const nextCommissionPct = allowsUserRules ? candidatePct : null;

    // A blank password field on the edit form means "leave it alone", so only
    // a non-empty value is treated as a change and put through the policy.
    const wantsNewPassword = password !== undefined && String(password).trim() !== '';
    if (wantsNewPassword) {
      const policyError = passwordPolicyError(password);
      if (policyError) {
        return res.status(400).json({ success: false, message: policyError });
      }
    }

    const trimmedUsername = String(username).trim();
    const normalizedEmail = String(email).toLowerCase().trim();

    const conflict = await findConflict({
      username: trimmedUsername,
      email: normalizedEmail,
      excludeId: Number(id),
    });
    if (conflict) {
      return res.status(409).json({ success: false, message: conflict });
    }

    conn = await db.getConnection();
    await conn.beginTransaction();

    if (allowsUserRules && groupRes.provided && groupRes.ids.length > 0) {
      const grpCheck = await verifyOwnedCommissionGroups(conn, business_id, groupRes.ids);
      if (!grpCheck.ok) {
        await conn.rollback();
        conn.release();
        return res.status(400).json({ success: false, message: grpCheck.message });
      }
    }

    if (wantsNewPassword) {
      const hashedPassword = await bcrypt.hash(password, 10);
      await conn.execute(
        `UPDATE users SET username = ?, email = ?, password = ?, status = ?, sales_commission_percentage = ?, commission_mode = ?
          WHERE id = ? AND business_id = ?`,
        [
          trimmedUsername,
          normalizedEmail,
          hashedPassword,
          status || existing.status,
          nextCommissionPct,
          nextMode,
          id,
          business_id,
        ]
      );
    } else {
      await conn.execute(
        `UPDATE users SET username = ?, email = ?, status = ?, sales_commission_percentage = ?, commission_mode = ?
          WHERE id = ? AND business_id = ?`,
        [
          trimmedUsername,
          normalizedEmail,
          status || existing.status,
          nextCommissionPct,
          nextMode,
          id,
          business_id,
        ]
      );
    }

    if (nextLocationIds) {
      await syncEntityLocations(conn, 'user_locations', 'user_id', business_id, id, nextLocationIds);
    }

    if (!allowsUserRules || groupRes.provided) {
      await conn.execute(
        `DELETE FROM user_commission_groups WHERE business_id = ? AND user_id = ?`,
        [business_id, id]
      );
      if (allowsUserRules && groupRes.ids.length > 0) {
        for (const gid of groupRes.ids) {
          await conn.execute(
            `INSERT INTO user_commission_groups (business_id, user_id, commission_group_id)
             VALUES (?, ?, ?)`,
            [business_id, id, gid]
          );
        }
      }
    }

    await conn.commit();
    conn.release();
    conn = null;

    const updated = await findOwnUser(id, business_id);

    return res.status(200).json({
      success: true,
      message: 'User updated successfully.',
      user: updated,
    });
  } catch (error) {
    if (conn) {
      try { await conn.rollback(); } catch (_) {}
      conn.release();
    }
    if (error.code === 'ER_DUP_ENTRY') {
      return res.status(409).json({
        success: false,
        message: 'That username or email address is already in use.',
      });
    }
    console.error('updateUser error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

// ─────────────────────────────────────────
// PATCH /api/users/:id/status
// ─────────────────────────────────────────
async function updateUserStatus(req, res) {
  try {
    const { business_id, id: callerId } = req.user;
    const { id } = req.params;
    const { status } = req.body;

    if (!STATUSES.includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Status must be either Active or Inactive.',
      });
    }

    const existing = await findOwnUser(id, business_id);
    if (!existing) {
      return res.status(404).json({ success: false, message: 'User not found.' });
    }
    if (Number(id) === Number(callerId)) {
      return res.status(400).json({
        success: false,
        message: 'You cannot change the status of your own account.',
      });
    }
    if (existing.role === 'Admin') {
      return res.status(403).json({
        success: false,
        message: 'The administrator account cannot be deactivated.',
      });
    }
    if (!(await authorizeTargetUserLocation(existing, req))) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: User is not assigned to the selected location.',
      });
    }

    await db.execute('UPDATE users SET status = ? WHERE id = ? AND business_id = ?', [
      status,
      id,
      business_id,
    ]);

    const updated = await findOwnUser(id, business_id);

    return res.status(200).json({
      success: true,
      message: `User ${status === 'Active' ? 'activated' : 'deactivated'} successfully.`,
      user: updated,
    });
  } catch (error) {
    console.error('updateUserStatus error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

// ─────────────────────────────────────────
// DELETE /api/users/:id
// ─────────────────────────────────────────
async function deleteUser(req, res) {
  try {
    const { business_id, id: callerId } = req.user;
    const { id } = req.params;

    const existing = await findOwnUser(id, business_id);
    if (!existing) {
      return res.status(404).json({ success: false, message: 'User not found.' });
    }
    if (Number(id) === Number(callerId)) {
      return res.status(400).json({
        success: false,
        message: 'You cannot delete your own account.',
      });
    }
    if (existing.role === 'Admin') {
      return res.status(403).json({
        success: false,
        message: 'The administrator account cannot be deleted.',
      });
    }
    if (!(await authorizeTargetUserLocation(existing, req))) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: User is not assigned to the selected location.',
      });
    }

    await db.execute('DELETE FROM user_locations WHERE user_id = ? AND business_id = ?', [
      id,
      business_id,
    ]);
    await db.execute('DELETE FROM user_commission_groups WHERE user_id = ? AND business_id = ?', [
      id,
      business_id,
    ]);
    await db.execute('DELETE FROM users WHERE id = ? AND business_id = ?', [
      id,
      business_id,
    ]);

    return res.status(200).json({
      success: true,
      message: 'User deleted successfully.',
    });
  } catch (error) {
    console.error('deleteUser error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

module.exports = {
  getUsers,
  addUser,
  updateUser,
  updateUserStatus,
  deleteUser,
};
