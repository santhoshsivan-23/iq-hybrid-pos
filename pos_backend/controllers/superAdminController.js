const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('../config/db');
const { JWT_SECRET } = require('../middleware/superAdminMiddleware');
const { toDateString, isExpired } = require('../utils/license');
const { deactivateSalesCommissionConfig } = require('../services/commissionService');

const SECRET_REGISTRATION_KEY = '9025420000';

/**
 * POST /api/superadmin/register
 * Registers a new Super Admin account after validating the secret master key.
 */
async function registerSuperAdmin(req, res) {
  try {
    const { secret_key, username, password } = req.body;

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

    // 3. Password validation
    const cleanPassword = String(password || '');
    if (!cleanPassword || cleanPassword.length < 6) {
      return res.status(400).json({
        success: false,
        message: 'Password must be at least 6 characters long.',
      });
    }

    // 4. Duplicate username check
    const [existing] = await db.query(
      'SELECT id FROM admins WHERE LOWER(username) = LOWER(?) LIMIT 1',
      [cleanUsername]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Username is already taken. Please choose a different username.',
      });
    }

    // 5. Password hashing with bcrypt
    const saltRounds = 10;
    const password_hash = await bcrypt.hash(cleanPassword, saltRounds);

    // 6. Insert into admins table
    const [result] = await db.execute(
      `INSERT INTO admins (username, password_hash, role, status)
       VALUES (?, ?, 'superadmin', 'active')`,
      [cleanUsername, password_hash]
    );

    return res.status(201).json({
      success: true,
      message: 'Super Admin registered successfully! You can now log in.',
      admin_id: result.insertId,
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
    const { username, password } = req.body;

    const cleanUsername = String(username || '').trim();
    const cleanPassword = String(password || '');

    if (!cleanUsername || !cleanPassword) {
      return res.status(400).json({
        success: false,
        message: 'Username and password are required.',
      });
    }

    // 1. Fetch admin by username
    const [rows] = await db.query(
      `SELECT id, username, password_hash, role, status
       FROM admins
       WHERE LOWER(username) = LOWER(?)
       LIMIT 1`,
      [cleanUsername]
    );

    if (rows.length === 0) {
      return res.status(401).json({
        success: false,
        message: 'Invalid username or password.',
      });
    }

    const admin = rows[0];

    // 2. Status verification
    if (admin.status !== 'active') {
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
    let summaryRows;
    try {
      [summaryRows] = await db.query(`
        SELECT
          COUNT(*) AS total_businesses,
          COUNT(CASE WHEN LOWER(status) = 'active' THEN 1 END) AS active_businesses,
          COUNT(CASE WHEN LOWER(status) != 'active' OR status IS NULL THEN 1 END) AS inactive_businesses,
          COUNT(CASE WHEN created_at >= DATE_SUB(NOW(), INTERVAL 30 DAY) THEN 1 END) AS recent_businesses
        FROM businesses
      `);
    } catch (_) {
      [summaryRows] = await db.query(`
        SELECT
          COUNT(*) AS total_businesses,
          COUNT(*) AS active_businesses,
          0 AS inactive_businesses,
          COUNT(CASE WHEN created_at >= DATE_SUB(NOW(), INTERVAL 30 DAY) THEN 1 END) AS recent_businesses
        FROM users
        WHERE role = 'Admin' OR company_name IS NOT NULL
      `);
    }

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
 * Helper to ensure required columns exist in users table dynamically on demand.
 */
async function ensureRequiredColumns() {
  try {
    const { ensureColumn } = require('../config/ensureSchema');
    await ensureColumn('users', 'module_smart_ordering', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_sales_commission', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'renewal_date', 'DATE NULL');
  } catch (_) { }
}

/**
 * GET /api/superadmin/businesses
 * Returns full dynamic list of registered businesses with contact, industry,
 * status, terminal count, staff count, and creation date.
 */
async function getBusinesses(req, res) {
  try {
    const businessesQuery = `
      SELECT
        b.id,
        b.business_id,
        COALESCE(NULLIF(b.company_name, ''), b.owner_name, b.business_id) AS business_name,
        COALESCE(NULLIF(b.industry, ''), 'Hospitality') AS business_type,
        COALESCE(NULLIF(b.owner_name, ''), u.username, 'Owner') AS owner_name,
        COALESCE(u.username, b.owner_name, '') AS username,
        b.email,
        b.phone,
        COALESCE(b.status, 'Active') AS status,
        b.created_at,
        b.expiration_date,
        b.renewal_date,
        b.renewal_status,
        COALESCE(b.module_dine_in, 0) AS module_dine_in,
        COALESCE(b.module_quick_sale, 1) AS module_quick_sale,
        COALESCE(b.module_analytics_dashboard, 0) AS module_analytics_dashboard,
        COALESCE(b.module_printers, 0) AS module_printers,
        COALESCE(b.module_barcode, 0) AS module_barcode,
        COALESCE(b.module_email_configuration, 0) AS module_email_configuration,
        COALESCE(b.module_stock_management, 0) AS module_stock_management,
        COALESCE(b.module_smart_ordering, 0) AS module_smart_ordering,
        COALESCE(b.module_sales_commission, 0) AS module_sales_commission,
        COUNT(DISTINCT t.id) AS total_terminals,
        COUNT(DISTINCT s.id) AS total_staff,
        COUNT(DISTINCT o.id) AS total_orders
      FROM businesses b
      LEFT JOIN users u ON u.business_id = b.business_id AND u.role = 'Admin'
      LEFT JOIN terminals t ON t.business_id = b.business_id
      LEFT JOIN users s ON s.business_id = b.business_id AND s.role != 'Admin'
      LEFT JOIN orders o ON o.business_id = b.business_id
      GROUP BY b.id
      ORDER BY b.created_at DESC
    `;

    const userFallbackQuery = `
      SELECT
        u.id,
        u.business_id,
        COALESCE(NULLIF(u.company_name, ''), u.username) AS business_name,
        COALESCE(NULLIF(u.industry, ''), 'Hospitality') AS business_type,
        COALESCE(NULLIF(u.owner_name, ''), u.username) AS owner_name,
        u.username,
        u.email,
        u.phone,
        'Active' AS status,
        u.created_at,
        u.expiration_date,
        u.renewal_date,
        u.renewal_status,
        COALESCE(u.module_dine_in, 0) AS module_dine_in,
        COALESCE(u.module_quick_sale, 1) AS module_quick_sale,
        COALESCE(u.module_analytics_dashboard, 0) AS module_analytics_dashboard,
        COALESCE(u.module_printers, 0) AS module_printers,
        COALESCE(u.module_barcode, 0) AS module_barcode,
        COALESCE(u.module_email_configuration, 0) AS module_email_configuration,
        COALESCE(u.module_stock_management, 0) AS module_stock_management,
        COALESCE(u.module_smart_ordering, 0) AS module_smart_ordering,
        COALESCE(u.module_sales_commission, 0) AS module_sales_commission,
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

    let businesses;
    try {
      [businesses] = await db.query(businessesQuery);
    } catch (_) {
      try {
        [businesses] = await db.query(userFallbackQuery);
      } catch (dbErr) {
        if (dbErr && dbErr.code === 'ER_BAD_FIELD_ERROR') {
          try {
            await ensureRequiredColumns();
            [businesses] = await db.query(userFallbackQuery);
          } catch (_) {
            [businesses] = await db.query(userFallbackQuery);
            businesses.forEach((b) => {
              b.module_smart_ordering = 0;
              b.module_sales_commission = 0;
              b.renewal_date = null;
            });
          }
        } else {
          throw dbErr;
        }
      }
    }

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
        expiration_date: toDateString(b.expiration_date),
        renewal_date: toDateString(b.renewal_date),
        renewal_status: b.renewal_status,
        total_terminals: parseInt(b.total_terminals, 10) || 0,
        terminal_count: parseInt(b.total_terminals, 10) || 0,
        total_staff: parseInt(b.total_staff, 10) || 0,
        total_orders: parseInt(b.total_orders, 10) || 0,
        order_count: parseInt(b.total_orders, 10) || 0,
        module_dine_in: Boolean(b.module_dine_in),
        module_quick_sale: true, // Always enabled
        module_analytics_dashboard: Boolean(b.module_analytics_dashboard),
        module_printers: Boolean(b.module_printers),
        module_barcode: Boolean(b.module_barcode),
        module_email_configuration: Boolean(b.module_email_configuration),
        module_stock_management: Boolean(b.module_stock_management),
        module_smart_ordering: Boolean(b.module_smart_ordering),
        module_sales_commission: Boolean(b.module_sales_commission),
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
 * GET /api/superadmin/businesses/:id
 * Returns single business profile details, contact info, status,
 * counts, and the 7 module permission flags.
 */
async function getBusinessById(req, res) {
  try {
    const { id } = req.params;
    const businessQuery = `
      SELECT
        b.id,
        b.business_id,
        COALESCE(NULLIF(b.company_name, ''), b.owner_name, b.business_id) AS business_name,
        COALESCE(NULLIF(b.industry, ''), 'Hospitality') AS business_type,
        COALESCE(NULLIF(b.owner_name, ''), u.username, 'Owner') AS owner_name,
        COALESCE(u.username, b.owner_name, '') AS username,
        b.email,
        b.phone,
        COALESCE(b.status, 'Active') AS status,
        b.created_at,
        b.expiration_date,
        b.renewal_date,
        b.renewal_status,
        COALESCE(b.module_dine_in, 0) AS module_dine_in,
        COALESCE(b.module_quick_sale, 1) AS module_quick_sale,
        COALESCE(b.module_analytics_dashboard, 0) AS module_analytics_dashboard,
        COALESCE(b.module_printers, 0) AS module_printers,
        COALESCE(b.module_barcode, 0) AS module_barcode,
        COALESCE(b.module_email_configuration, 0) AS module_email_configuration,
        COALESCE(b.module_stock_management, 0) AS module_stock_management,
        COALESCE(b.module_smart_ordering, 0) AS module_smart_ordering,
        COALESCE(b.module_sales_commission, 0) AS module_sales_commission,
        COUNT(DISTINCT t.id) AS total_terminals,
        COUNT(DISTINCT s.id) AS total_staff,
        COUNT(DISTINCT o.id) AS total_orders
      FROM businesses b
      LEFT JOIN users u ON u.business_id = b.business_id AND u.role = 'Admin'
      LEFT JOIN terminals t ON t.business_id = b.business_id
      LEFT JOIN users s ON s.business_id = b.business_id AND s.role != 'Admin'
      LEFT JOIN orders o ON o.business_id = b.business_id
      WHERE b.id = ? OR b.business_id = ?
      GROUP BY b.id
      LIMIT 1
    `;

    const userFallbackQuery = `
      SELECT
        u.id,
        u.business_id,
        COALESCE(NULLIF(u.company_name, ''), u.username) AS business_name,
        COALESCE(NULLIF(u.industry, ''), 'Hospitality') AS business_type,
        COALESCE(NULLIF(u.owner_name, ''), u.username) AS owner_name,
        u.username,
        u.email,
        u.phone,
        'Active' AS status,
        u.created_at,
        u.expiration_date,
        u.renewal_date,
        u.renewal_status,
        COALESCE(u.module_dine_in, 0) AS module_dine_in,
        COALESCE(u.module_quick_sale, 1) AS module_quick_sale,
        COALESCE(u.module_analytics_dashboard, 0) AS module_analytics_dashboard,
        COALESCE(u.module_printers, 0) AS module_printers,
        COALESCE(u.module_barcode, 0) AS module_barcode,
        COALESCE(u.module_email_configuration, 0) AS module_email_configuration,
        COALESCE(u.module_stock_management, 0) AS module_stock_management,
        COALESCE(u.module_smart_ordering, 0) AS module_smart_ordering,
        COALESCE(u.module_sales_commission, 0) AS module_sales_commission,
        COUNT(DISTINCT t.id) AS total_terminals,
        COUNT(DISTINCT s.id) AS total_staff,
        COUNT(DISTINCT o.id) AS total_orders
      FROM users u
      LEFT JOIN terminals t ON t.business_id = u.business_id
      LEFT JOIN users s ON s.business_id = u.business_id AND s.role != 'Admin'
      LEFT JOIN orders o ON o.business_id = u.business_id
      WHERE u.id = ? OR u.business_id = ?
      GROUP BY u.id
      LIMIT 1
    `;

    let rows;
    try {
      [rows] = await db.query(businessQuery, [id, id]);
    } catch (_) {
      try {
        [rows] = await db.query(userFallbackQuery, [id, id]);
      } catch (dbErr) {
        if (dbErr && dbErr.code === 'ER_BAD_FIELD_ERROR') {
          try {
            await ensureRequiredColumns();
            [rows] = await db.query(userFallbackQuery, [id, id]);
          } catch (_) {
            [rows] = await db.query(userFallbackQuery, [id, id]);
            if (rows.length > 0) {
              rows[0].module_smart_ordering = 0;
              rows[0].module_sales_commission = 0;
              rows[0].renewal_date = null;
            }
          }
        } else {
          throw dbErr;
        }
      }
    }

    if (!rows || rows.length === 0) {
      try {
        [rows] = await db.query(userFallbackQuery, [id, id]);
      } catch (_) {}
    }

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    const b = rows[0];

    return res.status(200).json({
      success: true,
      business: {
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
        expiration_date: toDateString(b.expiration_date),
        renewal_date: toDateString(b.renewal_date),
        renewal_status: b.renewal_status,
        total_terminals: parseInt(b.total_terminals, 10) || 0,
        terminal_count: parseInt(b.total_terminals, 10) || 0,
        total_staff: parseInt(b.total_staff, 10) || 0,
        total_orders: parseInt(b.total_orders, 10) || 0,
        order_count: parseInt(b.total_orders, 10) || 0,
        module_dine_in: Boolean(b.module_dine_in),
        module_quick_sale: true, // Always enabled and locked
        module_analytics_dashboard: Boolean(b.module_analytics_dashboard),
        module_printers: Boolean(b.module_printers),
        module_barcode: Boolean(b.module_barcode),
        module_email_configuration: Boolean(b.module_email_configuration),
        module_stock_management: Boolean(b.module_stock_management),
        module_smart_ordering: Boolean(b.module_smart_ordering),
        module_sales_commission: Boolean(b.module_sales_commission),
      },
    });
  } catch (error) {
    console.error('Super Admin getBusinessById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch business details from database.',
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

    let affected = 0;
    try {
      const [bResult] = await db.execute(
        'UPDATE businesses SET status = ? WHERE id = ? OR business_id = ?',
        [status, id, id]
      );
      affected += bResult.affectedRows;
      if (affected === 0) {
        const [uLookup] = await db.execute(
          'SELECT business_id FROM users WHERE id = ? OR business_id = ? LIMIT 1',
          [id, id]
        );
        if (uLookup.length > 0 && uLookup[0].business_id) {
          const [bByBiz] = await db.execute(
            'UPDATE businesses SET status = ? WHERE business_id = ?',
            [status, uLookup[0].business_id]
          );
          affected += bByBiz.affectedRows;
        }
      }
    } catch (_) {}

    if (affected === 0) {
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

/**
 * PATCH /api/superadmin/businesses/:id/modules
 * Updates the 7 module permission configuration for a business.
 */
async function updateBusinessModules(req, res) {
  try {
    const { id } = req.params;
    const {
      module_dine_in,
      module_quick_sale,
      module_analytics_dashboard,
      module_printers,
      module_barcode,
      module_email_configuration,
      module_stock_management,
      module_smart_ordering,
      module_sales_commission,
    } = req.body;

    // Quick Sale must ALWAYS remain enabled (1) by default
    const dineIn = module_dine_in === true || module_dine_in === 1 || module_dine_in === '1' ? 1 : 0;
    const quickSale = 1; // Always enabled and locked
    const analytics = module_analytics_dashboard === true || module_analytics_dashboard === 1 || module_analytics_dashboard === '1' ? 1 : 0;
    const printers = module_printers === true || module_printers === 1 || module_printers === '1' ? 1 : 0;
    const barcode = module_barcode === true || module_barcode === 1 || module_barcode === '1' ? 1 : 0;
    const emailConfig = module_email_configuration === true || module_email_configuration === 1 || module_email_configuration === '1' ? 1 : 0;
    const stock = module_stock_management === true || module_stock_management === 1 || module_stock_management === '1' ? 1 : 0;
    const smartOrdering = module_smart_ordering === true || module_smart_ordering === 1 || module_smart_ordering === '1' ? 1 : 0;
    const salesCommission = module_sales_commission === true || module_sales_commission === 1 || module_sales_commission === '1' ? 1 : 0;

    // Support lookup by integer users.id or char(3) users.business_id
    let business = null;
    try {
      const [bRows] = await db.execute(
        'SELECT id, business_id FROM businesses WHERE id = ? OR business_id = ? LIMIT 1',
        [id, id]
      );
      if (bRows.length > 0) business = bRows[0];
    } catch (_) {}

    if (!business) {
      const [uRows] = await db.execute(
        'SELECT id, business_id FROM users WHERE id = ? OR business_id = ? LIMIT 1',
        [id, id]
      );
      if (uRows.length > 0) business = uRows[0];
    }

    if (!business) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    // 1. Update businesses table
    try {
      await db.execute(
        `UPDATE businesses
         SET module_dine_in = ?,
             module_quick_sale = ?,
             module_analytics_dashboard = ?,
             module_printers = ?,
             module_barcode = ?,
             module_email_configuration = ?,
             module_stock_management = ?,
             module_smart_ordering = ?,
             module_sales_commission = ?
         WHERE business_id = ? OR id = ?`,
        [dineIn, quickSale, analytics, printers, barcode, emailConfig, stock, smartOrdering, salesCommission, business.business_id, business.id]
      );
    } catch (_) {}

    // 2. Also update users table for backward compatibility
    try {
      await db.execute(
        `UPDATE users
         SET module_dine_in = ?,
             module_quick_sale = ?,
             module_analytics_dashboard = ?,
             module_printers = ?,
             module_barcode = ?,
             module_email_configuration = ?,
             module_stock_management = ?,
             module_smart_ordering = ?,
             module_sales_commission = ?
         WHERE business_id = ? OR id = ?`,
        [dineIn, quickSale, analytics, printers, barcode, emailConfig, stock, smartOrdering, salesCommission, business.business_id, business.id]
      );
    } catch (upErr) {
      if (upErr && upErr.code === 'ER_BAD_FIELD_ERROR') {
        await ensureRequiredColumns();
        try {
          await db.execute(
            `UPDATE users
             SET module_dine_in = ?,
                 module_quick_sale = ?,
                 module_analytics_dashboard = ?,
                 module_printers = ?,
                 module_barcode = ?,
                 module_email_configuration = ?,
                 module_stock_management = ?,
                 module_smart_ordering = ?,
                 module_sales_commission = ?
             WHERE business_id = ? OR id = ?`,
            [dineIn, quickSale, analytics, printers, barcode, emailConfig, stock, smartOrdering, salesCommission, business.business_id, business.id]
          );
        } catch (_) {
          await db.execute(
            `UPDATE users
             SET module_dine_in = ?,
                 module_quick_sale = ?,
                 module_analytics_dashboard = ?,
                 module_printers = ?,
                 module_barcode = ?,
                 module_email_configuration = ?,
                 module_stock_management = ?
             WHERE business_id = ? OR id = ?`,
            [dineIn, quickSale, analytics, printers, barcode, emailConfig, stock, business.business_id, business.id]
          );
        }
      }
    }

    // When Super Admin turns OFF the Sales Commission Module, immediately turn OFF
    // "Enable Business Sales Commission" in Customer Admin config as well.
    if (salesCommission === 0 && business.business_id) {
      await deactivateSalesCommissionConfig(db, business.business_id);
    }

    return res.status(200).json({
      success: true,
      message: 'Business module configuration updated successfully.',
      business_id: business.business_id,
      modules: {
        module_dine_in: Boolean(dineIn),
        module_quick_sale: true,
        module_analytics_dashboard: Boolean(analytics),
        module_printers: Boolean(printers),
        module_barcode: Boolean(barcode),
        module_email_configuration: Boolean(emailConfig),
        module_stock_management: Boolean(stock),
        module_smart_ordering: Boolean(smartOrdering),
        module_sales_commission: Boolean(salesCommission),
      },
    });
  } catch (error) {
    console.error('Super Admin updateBusinessModules error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update business module configuration.',
    });
  }
}

/**
 * PATCH /api/superadmin/businesses/:id/renewal
 * Updates the license renewal date and expiration date using the business_id.
 */
async function updateBusinessRenewal(req, res) {
  try {
    const { id } = req.params;
    const { renewal_date, expiration_date } = req.body;
    const dateInput = expiration_date || renewal_date;

    if (!dateInput) {
      return res.status(400).json({
        success: false,
        message: 'Expiration date or renewal date is required.',
      });
    }

    const formattedDate = toDateString(dateInput);
    if (!formattedDate) {
      return res.status(400).json({
        success: false,
        message: 'Invalid date format. Expected YYYY-MM-DD.',
      });
    }

    const formattedExp = expiration_date ? toDateString(expiration_date) : formattedDate;
    const formattedRenewal = renewal_date ? toDateString(renewal_date) : formattedDate;

    // Look up business by id or business_id
    let businessId = null;
    try {
      const [bRows] = await db.query(
        'SELECT id, business_id FROM businesses WHERE id = ? OR business_id = ? LIMIT 1',
        [id, id]
      );
      if (bRows.length > 0) businessId = bRows[0].business_id;
    } catch (_) {}

    if (!businessId) {
      const [uRows] = await db.query(
        'SELECT id, business_id FROM users WHERE id = ? OR business_id = ? LIMIT 1',
        [id, id]
      );
      if (uRows.length > 0) businessId = uRows[0].business_id;
    }

    if (!businessId) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    const renewalStatus = isExpired(formattedExp) ? 'None' : 'Approved';

    // 1. Update businesses table
    try {
      await db.execute(
        `UPDATE businesses
         SET renewal_date = ?, expiration_date = ?, renewal_status = ?
         WHERE business_id = ?`,
        [formattedRenewal, formattedExp, renewalStatus, businessId]
      );
    } catch (_) {}

    // 2. Also update users table for backward compatibility
    try {
      await db.execute(
        `UPDATE users
         SET renewal_date = ?, expiration_date = ?, renewal_status = ?
         WHERE business_id = ?`,
        [formattedRenewal, formattedExp, renewalStatus, businessId]
      );
    } catch (upErr) {
      if (upErr && upErr.code === 'ER_BAD_FIELD_ERROR') {
        await ensureRequiredColumns();
        try {
          await db.execute(
            `UPDATE users
             SET renewal_date = ?, expiration_date = ?, renewal_status = ?
             WHERE business_id = ?`,
            [formattedRenewal, formattedExp, renewalStatus, businessId]
          );
        } catch (_) {
          await db.execute(
            `UPDATE users
             SET expiration_date = ?, renewal_status = ?
             WHERE business_id = ?`,
            [formattedExp, renewalStatus, businessId]
          );
        }
      }
    }

    return res.status(200).json({
      success: true,
      message: 'License dates updated successfully.',
      business_id: businessId,
      renewal_date: formattedRenewal,
      expiration_date: formattedExp,
      renewal_status: renewalStatus,
    });
  } catch (error) {
    console.error('Super Admin updateBusinessRenewal error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update license renewal date.',
    });
  }
}

module.exports = {
    registerSuperAdmin,
    loginSuperAdmin,
    getDashboardOverview,
    getBusinesses,
    getBusinessById,
    updateBusinessStatus,
    updateBusinessModules,
    updateBusinessRenewal,
  };
