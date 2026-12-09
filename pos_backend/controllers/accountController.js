const bcrypt = require('bcryptjs');
const db = require('../config/db');
const {
  isValidEmail,
  isValidPhone,
  passwordPolicyError,
} = require('../utils/validators');
const { toDateString, isExpired, daysRemaining } = require('../utils/license');
const { passwordFingerprint } = require('./authController');
const { deactivateSalesCommissionConfig } = require('../services/commissionService');
const {
  resolveWriteLocationIds,
  getDefaultLocationForBusiness,
} = require('../utils/locationValidator');

async function resolveAccountLocationId(req, businessId) {
  if (req?.locationScope === 'single' && req.locationId) {
    return Number(req.locationId);
  }
  const defLoc = await getDefaultLocationForBusiness(businessId, db);
  return defLoc ? Number(defLoc.id) : null;
}

// ─────────────────────────────────────────
// The only columns ever sent back to a client. `password` is deliberately
// absent — no code path in this controller selects or returns it.
// ─────────────────────────────────────────
const ACCOUNT_COLUMNS = `
  id, business_id, company_name, username, email, phone, industry, role, created_at,
  COALESCE(address, '') AS address,
  COALESCE(addr_line1, '') AS addr_line1,
  COALESCE(addr_line2, '') AS addr_line2,
  COALESCE(logo_path, '') AS logo_path,
  COALESCE(module_dine_in, 0) AS module_dine_in,
  COALESCE(module_quick_sale, 1) AS module_quick_sale,
  COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
  COALESCE(module_printers, 0) AS module_printers,
  COALESCE(module_barcode, 0) AS module_barcode,
  COALESCE(module_email_configuration, 0) AS module_email_configuration,
  COALESCE(module_stock_management, 0) AS module_stock_management,
  COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
  COALESCE(module_sales_commission, 0) AS module_sales_commission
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

async function ensureRequiredColumns() {
  try {
    const { ensureColumn } = require('../config/ensureSchema');
    await ensureColumn('users', 'address', 'VARCHAR(255) NULL');
    await ensureColumn('users', 'addr_line1', 'VARCHAR(255) NULL');
    await ensureColumn('users', 'addr_line2', 'VARCHAR(255) NULL');
    await ensureColumn('users', 'logo_path', 'TEXT NULL');
    await ensureColumn('users', 'expiration_date', 'DATE NULL');
    await ensureColumn('users', 'renewal_date', 'DATE NULL');
    await ensureColumn('users', 'module_dine_in', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_quick_sale', 'TINYINT(1) NOT NULL DEFAULT 1');
    await ensureColumn('users', 'module_analytics_dashboard', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_printers', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_barcode', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_email_configuration', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_stock_management', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_smart_ordering', 'TINYINT(1) NOT NULL DEFAULT 0');
    await ensureColumn('users', 'module_sales_commission', 'TINYINT(1) NOT NULL DEFAULT 0');
  } catch (_) { }
}

async function findAccountById(id) {
  try {
    const [rows] = await db.execute(
      `SELECT 
         u.id, u.business_id, u.username, u.email, u.phone, u.role, u.created_at,
         COALESCE(b.status, (SELECT ul.status FROM user_locations ul WHERE ul.user_id = u.id ORDER BY ul.id ASC LIMIT 1), 'Active') AS status,
         COALESCE(b.company_name, u.company_name, '') AS company_name,
         COALESCE(b.industry, u.industry, 'Hospitality') AS industry,
         COALESCE(b.address, u.address, '') AS address,
         COALESCE(b.addr_line1, u.addr_line1, '') AS addr_line1,
         COALESCE(b.addr_line2, u.addr_line2, '') AS addr_line2,
         COALESCE(b.logo_path, u.logo_path, '') AS logo_path,
         COALESCE(b.expiration_date, u.expiration_date) AS expiration_date,
         COALESCE(b.renewal_date, u.renewal_date) AS renewal_date,
         COALESCE(b.module_dine_in, u.module_dine_in, 0) AS module_dine_in,
         1 AS module_quick_sale,
         COALESCE(b.module_analytics_dashboard, u.module_analytics_dashboard, 0) AS module_analytics_dashboard,
         COALESCE(b.module_printers, u.module_printers, 0) AS module_printers,
         COALESCE(b.module_barcode, u.module_barcode, 0) AS module_barcode,
         COALESCE(b.module_email_configuration, u.module_email_configuration, 0) AS module_email_configuration,
         COALESCE(b.module_stock_management, u.module_stock_management, 0) AS module_stock_management,
         COALESCE(b.module_smart_ordering, u.module_smart_ordering, 0) AS module_smart_ordering,
         COALESCE(b.module_sales_commission, u.module_sales_commission, 0) AS module_sales_commission
       FROM users u
       LEFT JOIN businesses b ON b.business_id = u.business_id
       WHERE u.id = ?`,
      [id]
    );
    return rows[0] || null;
  } catch (error) {
    if (error && error.code === 'ER_BAD_FIELD_ERROR') {
      try {
        await ensureRequiredColumns();
        const [retryRows] = await db.execute(
          `SELECT ${ACCOUNT_COLUMNS} FROM users WHERE id = ?`,
          [id]
        );
        return retryRows[0] || null;
      } catch (_) {
        const [baseRows] = await db.execute(
          `SELECT id, business_id, company_name, username, email, phone, industry, role, created_at
           FROM users WHERE id = ?`,
          [id]
        );
        if (baseRows.length > 0) {
          const u = baseRows[0];
          return {
            status: 'Active',
            ...u,
            address: '',
            addr_line1: '',
            addr_line2: '',
            logo_path: '',
            module_dine_in: 0,
            module_quick_sale: 1,
            module_analytics_dashboard: 0,
            module_printers: 0,
            module_barcode: 0,
            module_email_configuration: 0,
            module_stock_management: 0,
            module_smart_ordering: 0,
            module_sales_commission: 0,
          };
        }
        return null;
      }
    }
    throw error;
  }
}

// ─────────────────────────────────────────
// GET /api/account
// ─────────────────────────────────────────
async function getAccount(req, res) {
  try {
    if (req.user && req.user.id) {
      const [authRows] = await db.execute(
        `SELECT u.password,
                COALESCE(b.status, (SELECT ul.status FROM user_locations ul WHERE ul.user_id = u.id ORDER BY ul.id ASC LIMIT 1), 'Active') AS status
           FROM users u
           LEFT JOIN businesses b ON b.business_id = u.business_id
          WHERE u.id = ? LIMIT 1`,
        [req.user.id]
      );
      if (!authRows || authRows.length === 0) {
        return res.status(401).json({
          success: false,
          code: 'USER_NOT_FOUND',
          message: 'Your password has been changed in the Admin Panel. Please sign in again.',
        });
      }
      if (authRows[0].status === 'Inactive') {
        return res.status(403).json({
          success: false,
          code: 'ACCOUNT_INACTIVE',
          message: 'Your password has been changed in the Admin Panel. Please sign in again.',
        });
      }
      if (
        req.user.pwd_fp &&
        req.user.pwd_fp !== passwordFingerprint(authRows[0].password)
      ) {
        return res.status(401).json({
          success: false,
          code: 'PASSWORD_CHANGED',
          message: 'Your password has been changed in the Admin Panel. Please sign in again.',
        });
      }
    }

    const account = await findAccountById(req.user.id);

    if (!account) {
      return res.status(404).json({
        success: false,
        message: 'Account not found.',
      });
    }

    const superAdmin = {
      module_dine_in: Boolean(account.module_dine_in),
      module_quick_sale: true,
      module_analytics_dashboard: Boolean(account.module_analytics_dashboard),
      module_printers: Boolean(account.module_printers),
      module_barcode: Boolean(account.module_barcode),
      module_email_configuration: Boolean(account.module_email_configuration),
      module_stock_management: Boolean(account.module_stock_management),
      module_smart_ordering: Boolean(account.module_smart_ordering),
      module_sales_commission: Boolean(account.module_sales_commission),
    };

    const accountLocationId = await resolveAccountLocationId(req, account.business_id);
    const [posRows] = accountLocationId
      ? await db.execute(
          'SELECT * FROM pos_modules WHERE business_id = ? AND location_id = ? LIMIT 1',
          [account.business_id, accountLocationId]
        )
      : await db.execute(
          'SELECT * FROM pos_modules WHERE business_id = ? LIMIT 1',
          [account.business_id]
        );

    let customerSelections = {
      module_dine_in: false,
      module_quick_sale: true,
      module_analytics_dashboard: false,
      module_printers: false,
      module_barcode: false,
      module_email_configuration: false,
      module_stock_management: false,
      module_smart_ordering: false,
      module_sales_commission: false,
    };

    if (posRows.length > 0) {
      const pm = posRows[0];
      customerSelections = {
        module_dine_in: Boolean(pm.module_dine_in),
        module_quick_sale: true,
        module_analytics_dashboard: Boolean(pm.module_analytics_dashboard),
        module_printers: Boolean(pm.module_printers),
        module_barcode: Boolean(pm.module_barcode),
        module_email_configuration: Boolean(pm.module_email_configuration),
        module_stock_management: Boolean(pm.module_stock_management),
        module_smart_ordering: Boolean(pm.module_smart_ordering),
        module_sales_commission: Boolean(pm.module_sales_commission),
      };
    }

    const effectiveModules = {
      module_dine_in: superAdmin.module_dine_in && customerSelections.module_dine_in,
      module_quick_sale: true,
      module_analytics_dashboard: superAdmin.module_analytics_dashboard && customerSelections.module_analytics_dashboard,
      module_printers: superAdmin.module_printers && customerSelections.module_printers,
      module_barcode: superAdmin.module_barcode && customerSelections.module_barcode,
      module_email_configuration: superAdmin.module_email_configuration && customerSelections.module_email_configuration,
      module_stock_management: superAdmin.module_stock_management && customerSelections.module_stock_management,
      module_smart_ordering: superAdmin.module_smart_ordering && customerSelections.module_smart_ordering,
      module_sales_commission: superAdmin.module_sales_commission && customerSelections.module_sales_commission,
    };

    account.location_id = accountLocationId || null;
    account.super_admin_permissions = superAdmin;
    account.customer_selections = customerSelections;
    account.effective_modules = effectiveModules;

    account.module_dine_in = effectiveModules.module_dine_in;
    account.module_quick_sale = true;
    account.module_analytics_dashboard = effectiveModules.module_analytics_dashboard;
    account.module_printers = effectiveModules.module_printers;
    account.module_barcode = effectiveModules.module_barcode;
    account.module_email_configuration = effectiveModules.module_email_configuration;
    account.module_stock_management = effectiveModules.module_stock_management;
    account.module_smart_ordering = effectiveModules.module_smart_ordering;
    account.module_sales_commission = effectiveModules.module_sales_commission;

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

    // Also update businesses table if user has a business_id
    if (req.user && req.user.business_id) {
      try {
        await db.execute(
          `UPDATE businesses
           SET company_name = ?, industry = ?, phone = ?, email = ?
           WHERE business_id = ?`,
          [companyName, industry, phone, email, req.user.business_id]
        );
      } catch (_) {}
    }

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

// ─────────────────────────────────────────
// GET /api/account/modules
// Returns business information, Super Admin permitted modules,
// Customer Admin selected modules, and effective modules.
// ─────────────────────────────────────────
async function getBusinessModules(req, res) {
  try {
    const bizId = (req.user && req.user.business_id) || req.query.business_id || req.headers['x-business-id'];
    if (!bizId) {
      return res.status(400).json({
        success: false,
        message: 'No business associated with this account.',
      });
    }

    // 1. Fetch business and Super Admin module permissions from businesses table (with fallback to users)
    let bizRows = [];
    try {
      [bizRows] = await db.execute(
        `SELECT id, business_id, company_name, owner_name, email, phone, industry, status, created_at,
                COALESCE(address, '') AS address,
                COALESCE(addr_line1, '') AS addr_line1,
                COALESCE(addr_line2, '') AS addr_line2,
                COALESCE(logo_path, '') AS logo_path,
                expiration_date,
                renewal_date,
                COALESCE(module_dine_in, 0) AS module_dine_in,
                COALESCE(module_quick_sale, 1) AS module_quick_sale,
                COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
                COALESCE(module_printers, 0) AS module_printers,
                COALESCE(module_barcode, 0) AS module_barcode,
                COALESCE(module_email_configuration, 0) AS module_email_configuration,
                COALESCE(module_stock_management, 0) AS module_stock_management,
                COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
                COALESCE(module_sales_commission, 0) AS module_sales_commission
         FROM businesses
         WHERE business_id = ?
         LIMIT 1`,
        [bizId]
      );
    } catch (_) {
      bizRows = [];
    }

    if (!bizRows || bizRows.length === 0) {
      try {
        [bizRows] = await db.execute(
          `SELECT id, business_id, company_name, username, email, phone, industry, role, 'Active' AS status, created_at,
                  COALESCE(address, '') AS address,
                  COALESCE(addr_line1, '') AS addr_line1,
                  COALESCE(addr_line2, '') AS addr_line2,
                  COALESCE(logo_path, '') AS logo_path,
                  expiration_date,
                  renewal_date,
                  COALESCE(module_dine_in, 0) AS module_dine_in,
                  COALESCE(module_quick_sale, 1) AS module_quick_sale,
                  COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
                  COALESCE(module_printers, 0) AS module_printers,
                  COALESCE(module_barcode, 0) AS module_barcode,
                  COALESCE(module_email_configuration, 0) AS module_email_configuration,
                  COALESCE(module_stock_management, 0) AS module_stock_management,
                  COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
                  COALESCE(module_sales_commission, 0) AS module_sales_commission
           FROM users
           WHERE business_id = ?
           ORDER BY CASE WHEN role = 'Admin' THEN 0 ELSE 1 END, id ASC
           LIMIT 1`,
          [bizId]
        );
      } catch (innerErr) {
        if (innerErr && innerErr.code === 'ER_BAD_FIELD_ERROR') {
          [bizRows] = await db.execute(
            `SELECT id, business_id, company_name, username, email, phone, industry, role, 'Active' AS status, created_at
             FROM users
             WHERE business_id = ?
             ORDER BY CASE WHEN role = 'Admin' THEN 0 ELSE 1 END, id ASC
             LIMIT 1`,
            [bizId]
          );
          if (bizRows.length > 0) {
            bizRows[0].address = '';
            bizRows[0].addr_line1 = '';
            bizRows[0].addr_line2 = '';
            bizRows[0].logo_path = '';
            bizRows[0].expiration_date = null;
            bizRows[0].renewal_date = null;
            bizRows[0].module_dine_in = 0;
            bizRows[0].module_quick_sale = 1;
            bizRows[0].module_analytics_dashboard = 0;
            bizRows[0].module_printers = 0;
            bizRows[0].module_barcode = 0;
            bizRows[0].module_email_configuration = 0;
            bizRows[0].module_stock_management = 0;
            bizRows[0].module_smart_ordering = 0;
            bizRows[0].module_sales_commission = 0;
          }
        } else {
          throw innerErr;
        }
      }
    }

    if (bizRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    const b = bizRows[0];

    const superAdminPermissions = {
      module_dine_in: Boolean(b.module_dine_in),
      module_quick_sale: true,
      module_analytics_dashboard: Boolean(b.module_analytics_dashboard),
      module_printers: Boolean(b.module_printers),
      module_barcode: Boolean(b.module_barcode),
      module_email_configuration: Boolean(b.module_email_configuration),
      module_stock_management: Boolean(b.module_stock_management),
      module_smart_ordering: Boolean(b.module_smart_ordering),
      module_sales_commission: Boolean(b.module_sales_commission),
    };

    // 2. Fetch Customer Admin module selections from pos_modules for active location
    const moduleLocationId = await resolveAccountLocationId(req, bizId);
    const [posRows] = moduleLocationId
      ? await db.execute(
          'SELECT * FROM pos_modules WHERE business_id = ? AND location_id = ? LIMIT 1',
          [bizId, moduleLocationId]
        )
      : await db.execute(
          'SELECT * FROM pos_modules WHERE business_id = ? LIMIT 1',
          [bizId]
        );

    let customerSelections;
    if (posRows.length === 0) {
      customerSelections = {
        module_dine_in: false,
        module_quick_sale: true,
        module_analytics_dashboard: false,
        module_printers: false,
        module_barcode: false,
        module_email_configuration: false,
        module_stock_management: false,
        module_smart_ordering: false,
        module_sales_commission: false,
      };
    } else {
      const pm = posRows[0];
      customerSelections = {
        module_dine_in: Boolean(pm.module_dine_in),
        module_quick_sale: true,
        module_analytics_dashboard: Boolean(pm.module_analytics_dashboard),
        module_printers: Boolean(pm.module_printers),
        module_barcode: Boolean(pm.module_barcode),
        module_email_configuration: Boolean(pm.module_email_configuration),
        module_stock_management: Boolean(pm.module_stock_management),
        module_smart_ordering: Boolean(pm.module_smart_ordering),
        module_sales_commission: Boolean(pm.module_sales_commission),
      };
    }

    // 3. Compute effective module configuration
    const effectiveModules = {
      module_dine_in: superAdminPermissions.module_dine_in && customerSelections.module_dine_in,
      module_quick_sale: true,
      module_analytics_dashboard: superAdminPermissions.module_analytics_dashboard && customerSelections.module_analytics_dashboard,
      module_printers: superAdminPermissions.module_printers && customerSelections.module_printers,
      module_barcode: superAdminPermissions.module_barcode && customerSelections.module_barcode,
      module_email_configuration: superAdminPermissions.module_email_configuration && customerSelections.module_email_configuration,
      module_stock_management: superAdminPermissions.module_stock_management && customerSelections.module_stock_management,
      module_smart_ordering: superAdminPermissions.module_smart_ordering && customerSelections.module_smart_ordering,
      module_sales_commission: superAdminPermissions.module_sales_commission && customerSelections.module_sales_commission,
    };

    const expDateStr = toDateString(b.expiration_date);
    const renewalDateStr = toDateString(b.renewal_date);
    const daysRem = daysRemaining(b.expiration_date);
    const expired = isExpired(b.expiration_date);

    return res.status(200).json({
      success: true,
      location_id: moduleLocationId,
      expiration_date: expDateStr,
      business_expiration_date: expDateStr,
      renewal_date: renewalDateStr,
      license_days_remaining: daysRem,
      is_license_expired: expired,
      business: {
        id: b.id,
        business_id: b.business_id,
        company_name: b.company_name || 'My Restaurant',
        username: b.username,
        email: b.email,
        phone: b.phone,
        industry: b.industry || 'Restaurant',
        status: b.status || 'Active',
        address: b.address || '',
        addr_line1: b.addr_line1 || '',
        addr_line2: b.addr_line2 || '',
        logo_path: b.logo_path || '',
        created_at: b.created_at,
        expiration_date: expDateStr,
        business_expiration_date: expDateStr,
        renewal_date: renewalDateStr,
        license_days_remaining: daysRem,
        is_license_expired: expired,
      },
      super_admin_permissions: superAdminPermissions,
      customer_selections: customerSelections,
      effective_modules: effectiveModules,
    });
  } catch (error) {
    console.error('getBusinessModules error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve business details and module configuration.',
    });
  }
}

// ─────────────────────────────────────────
// PUT /api/account/modules
// Updates customer active module selections in pos_modules.
// Gating Rule: If Super Admin has disabled a module, Customer Admin cannot enable it.
// Quick Sale is ALWAYS enabled and locked.
// ─────────────────────────────────────────
async function updateBusinessModules(req, res) {
  try {
    const bizId = req.user.business_id;
    if (!bizId) {
      return res.status(400).json({
        success: false,
        message: 'No business associated with this account.',
      });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: false, requireActive: false });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const targetLocationId = locCheck.locationIds[0];

    // 1. Fetch Super Admin permissions from businesses table (with fallback to users)
    let bizRows = [];
    try {
      [bizRows] = await db.execute(
        `SELECT id, business_id,
                COALESCE(module_dine_in, 0) AS module_dine_in,
                COALESCE(module_quick_sale, 1) AS module_quick_sale,
                COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
                COALESCE(module_printers, 0) AS module_printers,
                COALESCE(module_barcode, 0) AS module_barcode,
                COALESCE(module_email_configuration, 0) AS module_email_configuration,
                COALESCE(module_stock_management, 0) AS module_stock_management,
                COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
                COALESCE(module_sales_commission, 0) AS module_sales_commission
         FROM businesses
         WHERE business_id = ?
         LIMIT 1`,
        [bizId]
      );
    } catch (_) {
      bizRows = [];
    }

    if (!bizRows || bizRows.length === 0) {
      try {
        [bizRows] = await db.execute(
          `SELECT id, business_id,
                  COALESCE(module_dine_in, 0) AS module_dine_in,
                  COALESCE(module_quick_sale, 1) AS module_quick_sale,
                  COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
                  COALESCE(module_printers, 0) AS module_printers,
                  COALESCE(module_barcode, 0) AS module_barcode,
                  COALESCE(module_email_configuration, 0) AS module_email_configuration,
                  COALESCE(module_stock_management, 0) AS module_stock_management,
                  COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
                  COALESCE(module_sales_commission, 0) AS module_sales_commission
           FROM users
           WHERE business_id = ?
           ORDER BY CASE WHEN role = 'Admin' THEN 0 ELSE 1 END, id ASC
           LIMIT 1`,
          [bizId]
        );
      } catch (dbErr) {
        if (dbErr && dbErr.code === 'ER_BAD_FIELD_ERROR') {
          await ensureRequiredColumns();
          try {
            [bizRows] = await db.execute(
              `SELECT id, business_id,
                      COALESCE(module_dine_in, 0) AS module_dine_in,
                      COALESCE(module_quick_sale, 1) AS module_quick_sale,
                      COALESCE(module_analytics_dashboard, 0) AS module_analytics_dashboard,
                      COALESCE(module_printers, 0) AS module_printers,
                      COALESCE(module_barcode, 0) AS module_barcode,
                      COALESCE(module_email_configuration, 0) AS module_email_configuration,
                      COALESCE(module_stock_management, 0) AS module_stock_management,
                      COALESCE(module_smart_ordering, 0) AS module_smart_ordering,
                      COALESCE(module_sales_commission, 0) AS module_sales_commission
               FROM users
               WHERE business_id = ?
               ORDER BY CASE WHEN role = 'Admin' THEN 0 ELSE 1 END, id ASC
               LIMIT 1`,
              [bizId]
            );
          } catch (_) {
            const [baseRows] = await db.execute(
              `SELECT id, business_id FROM users WHERE business_id = ? LIMIT 1`,
              [bizId]
            );
            bizRows = baseRows.map((u) => ({
              ...u,
              module_dine_in: 0,
              module_quick_sale: 1,
              module_analytics_dashboard: 0,
              module_printers: 0,
              module_barcode: 0,
              module_email_configuration: 0,
              module_stock_management: 0,
              module_smart_ordering: 0,
              module_sales_commission: 0,
            }));
          }
        } else {
          throw dbErr;
        }
      }
    }

    if (bizRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Business not found.',
      });
    }

    const b = bizRows[0];
    const superAdmin = {
      module_dine_in: Boolean(b.module_dine_in),
      module_quick_sale: true,
      module_analytics_dashboard: Boolean(b.module_analytics_dashboard),
      module_printers: Boolean(b.module_printers),
      module_barcode: Boolean(b.module_barcode),
      module_email_configuration: Boolean(b.module_email_configuration),
      module_stock_management: Boolean(b.module_stock_management),
      module_smart_ordering: Boolean(b.module_smart_ordering),
      module_sales_commission: Boolean(b.module_sales_commission),
    };

    const toBool = (val) => val === true || val === 1 || val === '1' || val === 'true';

    // Enforcement: Only modules permitted by Super Admin can be enabled by Customer Admin
    const dineIn = superAdmin.module_dine_in && toBool(req.body.module_dine_in) ? 1 : 0;
    const quickSale = 1; // Always enabled and locked
    const analytics = superAdmin.module_analytics_dashboard && toBool(req.body.module_analytics_dashboard) ? 1 : 0;
    const printers = superAdmin.module_printers && toBool(req.body.module_printers) ? 1 : 0;
    const barcode = superAdmin.module_barcode && toBool(req.body.module_barcode) ? 1 : 0;
    const emailConfig = superAdmin.module_email_configuration && toBool(req.body.module_email_configuration) ? 1 : 0;
    const stock = superAdmin.module_stock_management && toBool(req.body.module_stock_management) ? 1 : 0;
    const smartOrdering = superAdmin.module_smart_ordering && toBool(req.body.module_smart_ordering) ? 1 : 0;
    const salesCommission = superAdmin.module_sales_commission && toBool(req.body.module_sales_commission) ? 1 : 0;

    // 2. Upsert into pos_modules (unique business_id + location_id)
    await db.execute(
      `INSERT INTO pos_modules (
        business_id,
        location_id,
        module_dine_in,
        module_quick_sale,
        module_analytics_dashboard,
        module_printers,
        module_barcode,
        module_email_configuration,
        module_stock_management,
        module_smart_ordering,
        module_sales_commission
      ) VALUES (?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
      ON DUPLICATE KEY UPDATE
        module_dine_in = VALUES(module_dine_in),
        module_quick_sale = 1,
        module_analytics_dashboard = VALUES(module_analytics_dashboard),
        module_printers = VALUES(module_printers),
        module_barcode = VALUES(module_barcode),
        module_email_configuration = VALUES(module_email_configuration),
        module_stock_management = VALUES(module_stock_management),
        module_smart_ordering = VALUES(module_smart_ordering),
        module_sales_commission = VALUES(module_sales_commission),
        updated_at = CURRENT_TIMESTAMP`,
      [bizId, targetLocationId, dineIn, analytics, printers, barcode, emailConfig, stock, smartOrdering, salesCommission]
    );

    const customerSelections = {
      module_dine_in: Boolean(dineIn),
      module_quick_sale: true,
      module_analytics_dashboard: Boolean(analytics),
      module_printers: Boolean(printers),
      module_barcode: Boolean(barcode),
      module_email_configuration: Boolean(emailConfig),
      module_stock_management: Boolean(stock),
      module_smart_ordering: Boolean(smartOrdering),
      module_sales_commission: Boolean(salesCommission),
    };

    const effectiveModules = {
      module_dine_in: superAdmin.module_dine_in && customerSelections.module_dine_in,
      module_quick_sale: true,
      module_analytics_dashboard: superAdmin.module_analytics_dashboard && customerSelections.module_analytics_dashboard,
      module_printers: superAdmin.module_printers && customerSelections.module_printers,
      module_barcode: superAdmin.module_barcode && customerSelections.module_barcode,
      module_email_configuration: superAdmin.module_email_configuration && customerSelections.module_email_configuration,
      module_stock_management: superAdmin.module_stock_management && customerSelections.module_stock_management,
      module_smart_ordering: superAdmin.module_smart_ordering && customerSelections.module_smart_ordering,
      module_sales_commission: superAdmin.module_sales_commission && customerSelections.module_sales_commission,
    };

    // When Sales Commission module is turned off effectively, turn OFF Sales Commission config for that location too
    if (!effectiveModules.module_sales_commission) {
      await deactivateSalesCommissionConfig(db, bizId, targetLocationId);
    }

    return res.status(200).json({
      success: true,
      message: 'Business module configuration saved successfully.',
      business_id: bizId,
      location_id: targetLocationId,
      super_admin_permissions: superAdmin,
      customer_selections: customerSelections,
      effective_modules: effectiveModules,
    });
  } catch (error) {
    console.error('updateBusinessModules error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to save module configuration.',
    });
  }
}

module.exports = {
  getAccount,
  updateAccount,
  changePassword,
  getBusinessModules,
  updateBusinessModules,
  EDITABLE_FIELDS,
};
