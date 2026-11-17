const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('../config/db');

const JWT_SECRET = process.env.JWT_SECRET || 'iq_pos_smart_ordering_jwt_secret_key_2026';

/** Helper to retrieve a setting value with a fallback */
async function getSettingValue(key, defaultValue = '') {
  try {
    const [rows] = await db.execute('SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1', [key]);
    if (rows.length > 0) {
      return rows[0].setting_value;
    }
    return defaultValue;
  } catch (err) {
    return defaultValue;
  }
}

/**
 * GET /api/customer/settings
 * Public endpoint returning customer authentication configuration.
 */
async function getCustomerSettings(req, res) {
  try {
    const registerWithPasswordVal = await getSettingValue('register_with_password', 'false');
    const smartOrderingBaseUrl = await getSettingValue('smart_ordering_base_url', 'http://localhost:5173');
    const enableDeliveryModuleVal = await getSettingValue('enable_delivery_module', 'false');

    return res.status(200).json({
      success: true,
      register_with_password: registerWithPasswordVal === 'true' || registerWithPasswordVal === '1',
      smart_ordering_base_url: smartOrderingBaseUrl,
      enable_delivery_module: enableDeliveryModuleVal === 'true' || enableDeliveryModuleVal === '1',
    });
  } catch (error) {
    console.error('getCustomerSettings error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch customer settings.',
    });
  }
}

/**
 * POST /api/customer/register
 * Register a new smart ordering customer.
 */
async function registerCustomer(req, res) {
  try {
    const { name, phone, password } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Name is required.',
      });
    }

    if (!phone || String(phone).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Phone number is required.',
      });
    }

    const trimmedName = String(name).trim();
    const trimmedPhone = String(phone).trim();

    // Check setting for password requirement
    const registerWithPasswordVal = await getSettingValue('register_with_password', 'false');
    const isPasswordRequired = registerWithPasswordVal === 'true' || registerWithPasswordVal === '1';

    let passwordHash = null;
    if (isPasswordRequired) {
      if (!password || String(password).trim().length < 4) {
        return res.status(400).json({
          success: false,
          message: 'Password must be at least 4 characters long.',
        });
      }
      passwordHash = await bcrypt.hash(String(password).trim(), 10);
    } else if (password && String(password).trim().length >= 4) {
      // Optional password if provided even when not strictly required
      passwordHash = await bcrypt.hash(String(password).trim(), 10);
    }

    // Check if phone number is already registered
    const [existing] = await db.execute('SELECT id, name, phone FROM customers WHERE phone = ? LIMIT 1', [trimmedPhone]);
    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Phone number is already registered. Please log in.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO customers (name, phone, password_hash, status) VALUES (?, ?, ?, ?)',
      [trimmedName, trimmedPhone, passwordHash, 'Active']
    );

    const customerId = result.insertId;

    const token = jwt.sign(
      { id: customerId, name: trimmedName, phone: trimmedPhone, type: 'customer' },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    return res.status(201).json({
      success: true,
      message: 'Registration successful.',
      customer: {
        id: customerId,
        name: trimmedName,
        phone: trimmedPhone,
        status: 'Active',
      },
      token,
    });
  } catch (error) {
    console.error('registerCustomer error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to register customer.',
    });
  }
}

/**
 * POST /api/customer/login
 * Log in an existing smart ordering customer.
 */
async function loginCustomer(req, res) {
  try {
    const { phone, password, name } = req.body;

    if (!phone || String(phone).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Phone number is required.',
      });
    }

    const trimmedPhone = String(phone).trim();
    const registerWithPasswordVal = await getSettingValue('register_with_password', 'false');
    const isPasswordRequired = registerWithPasswordVal === 'true' || registerWithPasswordVal === '1';

    const [rows] = await db.execute(
      'SELECT id, name, phone, password_hash, status FROM customers WHERE phone = ? LIMIT 1',
      [trimmedPhone]
    );

    if (rows.length === 0) {
      // If password is not required and name is provided, auto-register
      if (!isPasswordRequired && name && String(name).trim() !== '') {
        const trimmedName = String(name).trim();
        const [result] = await db.execute(
          'INSERT INTO customers (name, phone, password_hash, status) VALUES (?, ?, ?, ?)',
          [trimmedName, trimmedPhone, null, 'Active']
        );
        const customerId = result.insertId;
        const token = jwt.sign(
          { id: customerId, name: trimmedName, phone: trimmedPhone, type: 'customer' },
          JWT_SECRET,
          { expiresIn: '30d' }
        );
        return res.status(200).json({
          success: true,
          message: 'Welcome to Smart Ordering!',
          customer: {
            id: customerId,
            name: trimmedName,
            phone: trimmedPhone,
            status: 'Active',
          },
          token,
        });
      }

      return res.status(404).json({
        success: false,
        not_registered: true,
        message: 'No account found with this phone number. Please register.',
      });
    }

    const customer = rows[0];

    if (customer.status === 'Inactive') {
      return res.status(403).json({
        success: false,
        message: 'Your account has been deactivated. Please contact restaurant staff.',
      });
    }

    if (isPasswordRequired) {
      if (!password || String(password).trim() === '') {
        return res.status(400).json({
          success: false,
          message: 'Password is required.',
        });
      }

      if (!customer.password_hash) {
        return res.status(401).json({
          success: false,
          message: 'No password set for this account. Please register with a password.',
        });
      }

      const match = await bcrypt.compare(String(password).trim(), customer.password_hash);
      if (!match) {
        return res.status(401).json({
          success: false,
          message: 'Invalid phone number or password.',
        });
      }
    }

    const token = jwt.sign(
      { id: customer.id, name: customer.name, phone: customer.phone, type: 'customer' },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    return res.status(200).json({
      success: true,
      message: 'Login successful.',
      customer: {
        id: customer.id,
        name: customer.name,
        phone: customer.phone,
        status: customer.status,
      },
      token,
    });
  } catch (error) {
    console.error('loginCustomer error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to sign in.',
    });
  }
}

/**
 * GET /api/customer/me
 * Retrieve current customer profile from token.
 */
async function getCustomerMe(req, res) {
  try {
    const authHeader = req.headers.authorization || '';
    const [scheme, token] = authHeader.split(' ');

    if (scheme !== 'Bearer' || !token) {
      return res.status(401).json({
        success: false,
        message: 'Authentication token required.',
      });
    }

    const payload = jwt.verify(token, JWT_SECRET);
    if (!payload || !payload.id) {
      return res.status(401).json({
        success: false,
        message: 'Invalid token.',
      });
    }

    const [rows] = await db.execute(
      'SELECT id, name, phone, status, created_at FROM customers WHERE id = ? LIMIT 1',
      [payload.id]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Customer not found.',
      });
    }

    return res.status(200).json({
      success: true,
      customer: rows[0],
    });
  } catch (error) {
    return res.status(401).json({
      success: false,
      message: 'Session expired or invalid.',
    });
  }
}

/**
 * GET /api/customers
 * Admin endpoint: List customers with pagination, search, and ordering.
 */
async function getAllCustomers(req, res) {
  try {
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.max(1, Math.min(100, parseInt(req.query.limit, 10) || 20));
    const offset = (page - 1) * limit;
    const search = String(req.query.search || '').trim();

    let whereClause = '';
    const params = [];

    if (search) {
      whereClause = 'WHERE name LIKE ? OR phone LIKE ?';
      const wildcard = `%${search}%`;
      params.push(wildcard, wildcard);
    }

    const [countRows] = await db.execute(
      `SELECT COUNT(*) AS total FROM customers ${whereClause}`,
      params
    );
    const total = countRows[0] ? countRows[0].total : 0;

    const [customers] = await db.execute(
      `SELECT id, name, phone, status, 
              (password_hash IS NOT NULL AND password_hash != '') AS has_password,
              created_at, updated_at 
       FROM customers 
       ${whereClause} 
       ORDER BY id DESC 
       LIMIT ${limit} OFFSET ${offset}`,
      params
    );

    return res.status(200).json({
      success: true,
      customers,
      pagination: {
        total,
        page,
        limit,
        totalPages: Math.ceil(total / limit) || 1,
      },
    });
  } catch (error) {
    console.error('getAllCustomers error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch customers.',
    });
  }
}

/**
 * DELETE /api/customers/:id
 * Admin endpoint: Delete a customer record.
 */
async function deleteCustomer(req, res) {
  try {
    const customerId = parseInt(req.params.id, 10);
    if (isNaN(customerId)) {
      return res.status(400).json({ success: false, message: 'Invalid customer ID.' });
    }

    const [existing] = await db.execute('SELECT id FROM customers WHERE id = ?', [customerId]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Customer not found.' });
    }

    await db.execute('DELETE FROM customers WHERE id = ?', [customerId]);

    return res.status(200).json({
      success: true,
      message: 'Customer deleted successfully.',
    });
  } catch (error) {
    console.error('deleteCustomer error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete customer.',
    });
  }
}

/**
 * GET /api/customer/lookup?phone=... or /api/customer/by-phone/:phone
 * Fast lookup of customer by phone number using index.
 */
async function lookupCustomerByPhone(req, res) {
  try {
    const rawPhone = req.query.phone || req.params.phone || '';
    const phone = String(rawPhone).trim();
    if (!phone) {
      return res.status(400).json({ success: false, message: 'Phone number is required.' });
    }

    // 1. Search customers table using index idx_customers_phone
    const [rows] = await db.execute(
      'SELECT id, name, phone, status FROM customers WHERE phone = ? LIMIT 1',
      [phone]
    );

    if (rows.length > 0) {
      return res.status(200).json({
        success: true,
        found: true,
        customer: rows[0],
      });
    }

    // 2. Fallback: Search recent orders if not yet in customers table
    const [orderRows] = await db.execute(
      'SELECT customer_name, customer_phone FROM orders WHERE customer_phone = ? AND customer_name IS NOT NULL AND customer_name != "" ORDER BY id DESC LIMIT 1',
      [phone]
    );

    if (orderRows.length > 0) {
      return res.status(200).json({
        success: true,
        found: true,
        customer: {
          id: null,
          name: orderRows[0].customer_name,
          phone: orderRows[0].customer_phone,
          status: 'Active',
        },
      });
    }

    return res.status(200).json({
      success: true,
      found: false,
      message: 'No matching customer found.',
    });
  } catch (error) {
    console.error('lookupCustomerByPhone error:', error);
    return res.status(500).json({ success: false, message: 'Failed to lookup customer.' });
  }
}

/**
 * POST /api/customer/add
 * Quick add customer from POS
 */
async function addCustomer(req, res) {
  try {
      const body = req.body || {};
      const rawPhone = body.phone || req.query?.phone;
      const rawName = body.name || req.query?.name;

      if (!rawPhone || String(rawPhone).trim() === '') {
        return res.status(400).json({ success: false, message: 'Phone number is required.' });
      }
      const cleanPhone = String(rawPhone).trim();
      const cleanName = (rawName && String(rawName).trim()) ? String(rawName).trim() : 'Customer';

      const [existing] = await db.execute(
        'SELECT id, name, phone, status FROM customers WHERE phone = ? LIMIT 1',
        [cleanPhone]
      );
      if (existing.length > 0) {
        if (cleanName && cleanName !== 'Customer' && existing[0].name !== cleanName) {
          await db.execute('UPDATE customers SET name = ? WHERE id = ?', [cleanName, existing[0].id]);
          existing[0].name = cleanName;
        }
        return res.status(200).json({
          success: true,
          message: 'Customer found.',
          customer: existing[0],
        });
      }

      const [result] = await db.execute(
        'INSERT INTO customers (name, phone, status) VALUES (?, ?, ?)',
        [cleanName, cleanPhone, 'Active']
      );

      return res.status(201).json({
        success: true,
        message: 'Customer added successfully.',
        customer: {
          id: result.insertId,
          name: cleanName,
          phone: cleanPhone,
          status: 'Active',
        },
      });
    } catch (error) {
      console.error('addCustomer error:', error);
      return res.status(500).json({ success: false, message: 'Failed to add customer.' });
    }
  }

module.exports = {
    getCustomerSettings,
    registerCustomer,
    loginCustomer,
    getCustomerMe,
    getAllCustomers,
    deleteCustomer,
    lookupCustomerByPhone,
    addCustomer,
  };
