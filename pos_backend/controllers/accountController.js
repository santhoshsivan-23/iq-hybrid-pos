const bcrypt = require('bcryptjs');
const db = require('../config/db');
const {
  isValidEmail,
  isValidPhone,
  passwordPolicyError,
} = require('../utils/validators');

// ─────────────────────────────────────────
// The only columns ever sent back to a client. `password` is deliberately
// absent — no code path in this controller selects or returns it.
// ─────────────────────────────────────────
const ACCOUNT_COLUMNS = `
  id, business_id, company_name, username, email, phone, industry, role, created_at
`;

// The only columns a user may change. Anything else in the request body —
// role, business_id, id, password — is ignored rather than rejected, so an
// unmodified round-trip of a GET response still saves cleanly.
const EDITABLE_FIELDS = [
  'company_name',
  'username',
  'email',
  'phone',
  'industry',
];

async function findAccountById(id) {
  const [rows] = await db.execute(
    `SELECT ${ACCOUNT_COLUMNS} FROM users WHERE id = ?`,
    [id]
  );
  return rows[0] || null;
}

// ─────────────────────────────────────────
// GET /api/account
// ─────────────────────────────────────────
async function getAccount(req, res) {
  try {
    const account = await findAccountById(req.user.id);

    if (!account) {
      return res.status(404).json({
        success: false,
        message: 'Account not found.',
      });
    }

    return res.status(200).json({ success: true, user: account });
  } catch (error) {
    console.error('Get account error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error. Please try again.',
    });
  }
}

// ─────────────────────────────────────────
// PUT /api/account
// ─────────────────────────────────────────
async function updateAccount(req, res) {
  try {
    const userId = req.user.id;

    const companyName = String(req.body.company_name).trim();
    const username = String(req.body.username).trim();
    const email = String(req.body.email).toLowerCase().trim();
    const phone = String(req.body.phone).trim();
    const industry = String(req.body.industry).trim();

    // 1. Format checks
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        message: 'Please enter a valid email address.',
      });
    }
    if (!isValidPhone(phone)) {
      return res.status(400).json({
        success: false,
        message: 'Please enter a valid phone number.',
      });
    }
    if (username.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username must be at least 3 characters long.',
      });
    }

    // 2. Uniqueness, scoped to *other* users — re-saving your own unchanged
    // username or email must not collide with yourself.
    const [conflicts] = await db.execute(
      `SELECT username, email, phone FROM users
        WHERE id <> ? AND (username = ? OR email = ? OR phone = ?)`,
      [userId, username, email, phone]
    );

    if (conflicts.length > 0) {
      let message = 'Those details are already in use.';
      if (conflicts.some((c) => c.username === username)) {
        message = 'Username is already taken.';
      } else if (conflicts.some((c) => c.email === email)) {
        message = 'Email address is already registered.';
      } else if (conflicts.some((c) => c.phone === phone)) {
        message = 'Phone number is already registered.';
      }
      return res.status(409).json({ success: false, message });
    }

    // 3. Write — the column list is fixed here, not derived from the body.
    await db.execute(
      `UPDATE users
          SET company_name = ?, username = ?, email = ?, phone = ?, industry = ?
        WHERE id = ?`,
      [companyName, username, email, phone, industry, userId]
    );

    const account = await findAccountById(userId);

    return res.status(200).json({
      success: true,
      message: 'Account details updated successfully.',
      user: account,
    });
  } catch (error) {
    console.error('Update account error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error. Please try again.',
    });
  }
}

// ─────────────────────────────────────────
// PUT /api/account/password
// ─────────────────────────────────────────
async function changePassword(req, res) {
  try {
    const userId = req.user.id;
    const { current_password, new_password, confirm_password } = req.body;

    // 1. Confirmation match
    if (new_password !== confirm_password) {
      return res.status(400).json({
        success: false,
        message: 'New password and confirmation do not match.',
      });
    }

    // 2. Password policy
    const policyError = passwordPolicyError(new_password);
    if (policyError) {
      return res.status(400).json({ success: false, message: policyError });
    }

    // 3. Verify the current password before allowing any change. This is the
    // only place the stored hash is read, and it never leaves the function.
    const [rows] = await db.execute(
      'SELECT password FROM users WHERE id = ?',
      [userId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Account not found.',
      });
    }

    const currentMatches = await bcrypt.compare(
      String(current_password),
      rows[0].password
    );

    if (!currentMatches) {
      return res.status(401).json({
        success: false,
        message: 'Current password is incorrect.',
      });
    }

    if (String(current_password) === String(new_password)) {
      return res.status(400).json({
        success: false,
        message: 'New password must be different from your current password.',
      });
    }

    // 4. Store the new password hashed, never in plain text.
    const hashed = await bcrypt.hash(String(new_password), 10);
    await db.execute('UPDATE users SET password = ? WHERE id = ?', [
      hashed,
      userId,
    ]);

    return res.status(200).json({
      success: true,
      message: 'Password changed successfully.',
    });
  } catch (error) {
    console.error('Change password error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error. Please try again.',
    });
  }
}

module.exports = { getAccount, updateAccount, changePassword, EDITABLE_FIELDS };
