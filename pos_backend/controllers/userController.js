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

const STATUSES = ['Active', 'Inactive'];

// Never selected with `SELECT *` — the password hash must not leave the server.
const PUBLIC_COLUMNS = `id, business_id, username, email, role, status,
                        sales_commission_percentage, created_at, updated_at`;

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
  return rows[0] || null;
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

    // Build WHERE clause — always scoped to this business
    const whereParts = ['business_id = ?'];
    const params = [req.user.business_id];

    if (searchTerm) {
      whereParts.push('(username LIKE ? OR email LIKE ?)');
      const wildcard = `%${searchTerm}%`;
      params.push(wildcard, wildcard);
    }

    const whereStr = 'WHERE ' + whereParts.join(' AND ');

    // Total count for pagination
    const [countResult] = await db.execute(
      `SELECT COUNT(*) AS total FROM users ${whereStr}`,
      params
    );
    const total = countResult[0].total;

    // Aggregate stats (across entire business, not just current page)
    const [statsRows] = await db.execute(
      `SELECT
         COUNT(*) AS total_all,
         SUM(status = 'Active') AS active_count,
         SUM(status = 'Inactive') AS inactive_count
       FROM users WHERE business_id = ?`,
      [req.user.business_id]
    );
    const stats = statsRows[0] || { total_all: 0, active_count: 0, inactive_count: 0 };

    // Paginated data
    const [users] = await db.execute(
      `SELECT ${PUBLIC_COLUMNS}
         FROM users
         ${whereStr}
         ORDER BY role = 'Admin' DESC, username ASC
         LIMIT ${limitNum} OFFSET ${offset}`,
      params
    );

    const totalPages = Math.ceil(total / limitNum) || 1;

    return res.status(200).json({
      success: true,
      users,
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
  try {
    const { business_id } = req.user;
    const { username, email, password, status, sales_commission_percentage } = req.body;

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

    const trimmedUsername = String(username).trim();
    const normalizedEmail = String(email).toLowerCase().trim();

    const conflict = await findConflict({
      username: trimmedUsername,
      email: normalizedEmail,
    });
    if (conflict) {
      return res.status(409).json({ success: false, message: conflict });
    }

    const hashedPassword = await bcrypt.hash(password, 10);

    // Portal users inherit the caller's business and are always Staff — the
    // role is never taken from the request, so this endpoint cannot be used to
    // mint a second Admin for the business.
    const [result] = await db.execute(
      `INSERT INTO users (business_id, username, email, password, role, status, sales_commission_percentage)
       VALUES (?, ?, ?, ?, 'Staff', ?, ?)`,
      [
        business_id,
        trimmedUsername,
        normalizedEmail,
        hashedPassword,
        status || 'Active',
        commissionRes.value,
      ]
    );

    const created = await findOwnUser(result.insertId, business_id);

    return res.status(201).json({
      success: true,
      message: 'User created successfully.',
      user: created,
    });
  } catch (error) {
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
  try {
    const { business_id } = req.user;
    const { id } = req.params;
    const { username, email, password, status, sales_commission_percentage } = req.body;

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
    const nextCommissionPct = commissionRes.provided
      ? commissionRes.value
      : (existing.sales_commission_percentage ?? null);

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

    if (wantsNewPassword) {
      const hashedPassword = await bcrypt.hash(password, 10);
      await db.execute(
        `UPDATE users SET username = ?, email = ?, password = ?, status = ?, sales_commission_percentage = ?
          WHERE id = ? AND business_id = ?`,
        [
          trimmedUsername,
          normalizedEmail,
          hashedPassword,
          status || existing.status,
          nextCommissionPct,
          id,
          business_id,
        ]
      );
    } else {
      await db.execute(
        `UPDATE users SET username = ?, email = ?, status = ?, sales_commission_percentage = ?
          WHERE id = ? AND business_id = ?`,
        [
          trimmedUsername,
          normalizedEmail,
          status || existing.status,
          nextCommissionPct,
          id,
          business_id,
        ]
      );
    }

    const updated = await findOwnUser(id, business_id);

    return res.status(200).json({
      success: true,
      message: 'User updated successfully.',
      user: updated,
    });
  } catch (error) {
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
