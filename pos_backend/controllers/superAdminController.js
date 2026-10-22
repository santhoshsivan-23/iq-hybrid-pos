const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('../config/db');
const { JWT_SECRET } = require('../middleware/superAdminMiddleware');

const SECRET_REGISTRATION_KEY = '9025420000';

/**
 * POST /api/superadmin/register
 * Registers a new Super Admin account after validating the secret master key.
 */
async function registerSuperAdmin(req, res) {
  try {
    const { secret_key, username, email, password } = req.body;

    // 1. Strict secret key validation
    if (!secret_key || String(secret_key).trim() !== SECRET_REGISTRATION_KEY) {
      return res.status(403).json({
        success: false,
        message: 'Invalid secret registration key. Access denied.',
      });
    }

    // 2. Username validation
    const cleanUsername = String(username || '').trim();
    if (!cleanUsername || cleanUsername.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username must be at least 3 characters long.',
      });
    }

    // 3. Email validation (if provided)
    const cleanEmail = email ? String(email).trim().toLowerCase() : null;
    if (cleanEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
      return res.status(400).json({
        success: false,
        message: 'Please provide a valid email address.',
      });
    }

    // 4. Password validation
    const cleanPassword = String(password || '');
    if (!cleanPassword || cleanPassword.length < 6) {
      return res.status(400).json({
        success: false,
        message: 'Password must be at least 6 characters long.',
      });
    }

    // 5. Duplicate username/email check
    const [existing] = await db.query(
      `SELECT id FROM admins WHERE LOWER(username) = LOWER(?) OR (email IS NOT NULL AND LOWER(email) = LOWER(?)) LIMIT 1`,
      [cleanUsername, cleanEmail || '']
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Username or email is already taken. Please choose a different one.',
      });
    }

    // 6. Password hashing with bcrypt
    const saltRounds = 10;
    const password_hash = await bcrypt.hash(cleanPassword, saltRounds);

    // 7. Insert into admins table
    let insertId;
    try {
      const [result] = await db.execute(
        `INSERT INTO admins (username, email, password_hash, role, status)
         VALUES (?, ?, ?, 'superadmin', 'Active')`,
        [cleanUsername, cleanEmail, password_hash]
      );
      insertId = result.insertId;
    } catch (_) {
      // Fallback if email column does not exist yet
      const [result] = await db.execute(
        `INSERT INTO admins (username, password_hash, role, status)
         VALUES (?, ?, 'superadmin', 'Active')`,
        [cleanUsername, password_hash]
      );
      insertId = result.insertId;
    }

    return res.status(201).json({
      success: true,
      message: 'Super Admin registered successfully! You can now log in.',
      admin_id: insertId,
      admin: {
        id: insertId,
        username: cleanUsername,
        email: cleanEmail,
        role: 'superadmin',
      },
    });
  } catch (error) {
    console.error('Super Admin registration error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error during Super Admin registration.',
    });
  }
}

/**
 * POST /api/superadmin/login
 * Validates Super Admin credentials and issues a signed JWT token.
 */
async function loginSuperAdmin(req, res) {
  try {
    const { username, password, master_key } = req.body;

    // Master Key direct authentication option
    if (master_key && String(master_key).trim() === SECRET_REGISTRATION_KEY) {
      const token = jwt.sign(
        {
          id: 'master_superadmin',
          username: username ? String(username).trim() : 'SuperAdmin',
          role: 'superadmin',
        },
        JWT_SECRET,
        { expiresIn: '24h' }
      );
      return res.status(200).json({
        success: true,
        message: 'Master Key authentication successful.',
        token,
        admin: {
          id: 'master_superadmin',
          username: username ? String(username).trim() : 'SuperAdmin',
          role: 'superadmin',
        },
      });
    }

    const cleanIdentifier = String(username || '').trim();
    const cleanPassword = String(password || '');

    if (!cleanIdentifier || !cleanPassword) {
      return res.status(400).json({
        success: false,
        message: 'Username/Email and password are required.',
      });
    }

    // 1. Fetch admin by username OR email
    let rows = [];
    try {
      const [resRows] = await db.query(
        `SELECT id, username, email, password_hash, role, status
         FROM admins
         WHERE LOWER(username) = LOWER(?) OR (email IS NOT NULL AND LOWER(email) = LOWER(?))
         LIMIT 1`,
        [cleanIdentifier, cleanIdentifier]
      );
      rows = resRows;
    } catch (_) {
      // Fallback if email column not present
      const [resRows] = await db.query(
        `SELECT id, username, password_hash, role, status
         FROM admins
         WHERE LOWER(username) = LOWER(?)
         LIMIT 1`,
        [cleanIdentifier]
      );
      rows = resRows;
    }

    if (rows.length === 0) {
      return res.status(401).json({
        success: false,
        message: 'Invalid username or password.',
      });
    }

    const admin = rows[0];

    // 2. Status verification
    if (admin.status && admin.status.toLowerCase() !== 'active') {
      return res.status(403).json({
        success: false,
        message: 'This Super Admin account is deactivated. Access denied.',
      });
    }

    // 3. Password verification
    const isMatch = await bcrypt.compare(cleanPassword, admin.password_hash);
    if (!isMatch) {
      return res.status(401).json({
        success: false,
        message: 'Invalid username or password.',
      });
    }

    // 4. Generate JWT
    const token = jwt.sign(
      {
        id: admin.id,
        username: admin.username,
        role: admin.role || 'superadmin',
      },
      JWT_SECRET,
      { expiresIn: '24h' }
    );

    return res.status(200).json({
      success: true,
      message: 'Login successful.',
      token,
      admin: {
        id: admin.id,
        username: admin.username,
        email: admin.email || null,
        role: admin.role,
      },
    });
  } catch (error) {
    console.error('Super Admin login error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error during login.',
    });
  }
}

/**
 * GET /api/superadmin/overview
 * Returns KPI aggregates across all businesses in the platform.
 */
async function getDashboardOverview(req, res) {
  try {
    const [summaryRows] = await db.query(`
      SELECT
        COUNT(*) AS total_businesses,
        COUNT(CASE WHEN LOWER(status) = 'active' THEN 1 END) AS active_businesses,
        COUNT(CASE WHEN LOWER(status) != 'active' OR status IS NULL THEN 1 END) AS inactive_businesses,
        COUNT(CASE WHEN created_at >= DATE_SUB(NOW(), INTERVAL 30 DAY) THEN 1 END) AS recent_businesses
      FROM users
      WHERE role = 'Admin' OR company_name IS NOT NULL
    `);

    const summary = summaryRows[0] || {};

    const [terminalCount] = await db.query('SELECT COUNT(*) AS total_terminals FROM terminals');
    const [orderCount] = await db.query('SELECT COUNT(*) AS total_orders, COALESCE(SUM(grand_total), 0) AS total_revenue FROM orders');

    return res.status(200).json({
      success: true,
      overview: {
        total_businesses: parseInt(summary.total_businesses, 10) || 0,
        active_businesses: parseInt(summary.active_businesses, 10) || 0,
        inactive_businesses: parseInt(summary.inactive_businesses, 10) || 0,
        recent_businesses: parseInt(summary.recent_businesses, 10) || 0,
        total_terminals: parseInt(terminalCount[0]?.total_terminals, 10) || 0,
        total_orders: parseInt(orderCount[0]?.total_orders, 10) || 0,
        total_revenue: parseFloat(orderCount[0]?.total_revenue) || 0,
      },
    });
  } catch (error) {
    console.error('Super Admin getDashboardOverview error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to load dashboard overview metrics.',
    });
  }
}

/**
 * GET /api/superadmin/businesses
 * Returns full dynamic list of registered businesses with contact, industry,
 * status, terminal count, staff count, and creation date.
 */
async function getBusinesses(req, res) {
  try {
    const query = `
      SELECT
        u.id,
        u.business_id,
        COALESCE(NULLIF(u.company_name, ''), u.username) AS business_name,
        COALESCE(NULLIF(u.industry, ''), 'Hospitality') AS business_type,
        COALESCE(NULLIF(u.owner_name, ''), u.username) AS owner_name,
        u.username,
        u.email,
        u.phone,
        COALESCE(u.status, 'Active') AS status,
        u.created_at,
        u.expiration_date,
        u.renewal_status,
        COUNT(DISTINCT t.id) AS total_terminals,
        COUNT(DISTINCT s.id) AS total_staff,
        COUNT(DISTINCT o.id) AS total_orders
      FROM users u
      LEFT JOIN terminals t ON t.business_id = u.business_id
      LEFT JOIN users s ON s.business_id = u.business_id AND s.role != 'Admin'
      LEFT JOIN orders o ON o.business_id = u.business_id
      WHERE u.role = 'Admin' OR u.company_name IS NOT NULL
      GROUP BY u.id
      ORDER BY u.created_at DESC
    `;

    const [businesses] = await db.query(query);

    return res.status(200).json({
      success: true,
      count: businesses.length,
      businesses: businesses.map((b) => ({
        id: b.id,
        business_id: b.business_id,
        business_name: b.business_name,
        company_name: b.business_name,
        business_type: b.business_type,
        industry: b.business_type,
        owner_name: b.owner_name,
        username: b.username,
        email: b.email,
        phone: b.phone,
        status: b.status,
        created_at: b.created_at,
        expiration_date: b.expiration_date,
        renewal_status: b.renewal_status,
        total_terminals: parseInt(b.total_terminals, 10) || 0,
        terminal_count: parseInt(b.total_terminals, 10) || 0,
        total_staff: parseInt(b.total_staff, 10) || 0,
        total_orders: parseInt(b.total_orders, 10) || 0,
        order_count: parseInt(b.total_orders, 10) || 0,
      })),

    });
  } catch (error) {
    console.error('Super Admin getBusinesses error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch registered businesses from database.',
    });
  }
}

/**
 * PATCH /api/superadmin/businesses/:id/status
 * Updates the active/inactive status of a business.
 */
async function updateBusinessStatus(req, res) {
  try {
    const { id } = req.params;
    const { status } = req.body;

    if (!status || !['Active', 'Inactive'].includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Status must be "Active" or "Inactive".',
      });
    }

    const [result] = await db.execute(
      'UPDATE users SET status = ? WHERE id = ?',
      [status, id]
    );

    if (result.affectedRows === 0) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    return res.status(200).json({
      success: true,
      message: `Business status updated to ${status}.`,
    });
  } catch (error) {
    console.error('Super Admin updateBusinessStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update business status.',
    });
  }
}

module.exports = {
  registerSuperAdmin,
  loginSuperAdmin,
  getDashboardOverview,
  getBusinesses,
  updateBusinessStatus,
};
