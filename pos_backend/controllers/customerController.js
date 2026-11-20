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
      'INSERT INTO customers (name, phone, password_hash, credits, status) VALUES (?, ?, ?, 0.00, ?)',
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
        credits: 0.0,
        points: 0,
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
      'SELECT id, name, phone, password_hash, credits, points, status FROM customers WHERE phone = ? LIMIT 1',
      [trimmedPhone]
    );

    if (rows.length === 0) {
      // If password is not required and name is provided, auto-register
      if (!isPasswordRequired && name && String(name).trim() !== '') {
        const trimmedName = String(name).trim();
        const [result] = await db.execute(
          'INSERT INTO customers (name, phone, password_hash, credits, points, status) VALUES (?, ?, ?, 0.00, 0, ?)',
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
            credits: 0.0,
            points: 0,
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
        credits: parseFloat(customer.credits || 0),
        points: parseInt(customer.points || 0, 10),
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
      'SELECT id, name, phone, credits, points, status, created_at FROM customers WHERE id = ? LIMIT 1',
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
      customer: {
        ...rows[0],
        credits: parseFloat(rows[0].credits || 0),
        points: parseInt(rows[0].points || 0, 10),
      },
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
      `SELECT id, name, phone, credits, points, status, 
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
      customers: customers.map((c) => ({
        ...c,
        credits: parseFloat(c.credits || 0),
        points: parseInt(c.points || 0, 10),
      })),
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
      'SELECT id, name, phone, credits, points, status FROM customers WHERE phone = ? LIMIT 1',
      [phone]
    );

    if (rows.length > 0) {
      return res.status(200).json({
        success: true,
        found: true,
        customer: {
          ...rows[0],
          credits: parseFloat(rows[0].credits || 0),
          points: parseInt(rows[0].points || 0, 10),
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
      'SELECT id, name, phone, credits, points, status FROM customers WHERE phone = ? LIMIT 1',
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
        customer: {
          ...existing[0],
          credits: parseFloat(existing[0].credits || 0),
          points: parseInt(existing[0].points || 0, 10),
        },
      });
    }

    const [result] = await db.execute(
      'INSERT INTO customers (name, phone, credits, points, status) VALUES (?, ?, 0.00, 0, ?)',
      [cleanName, cleanPhone, 'Active']
    );

    return res.status(201).json({
      success: true,
      message: 'Customer added successfully.',
      customer: {
        id: result.insertId,
        name: cleanName,
        phone: cleanPhone,
        credits: 0.0,
        points: 0,
        status: 'Active',
      },
    });
  } catch (error) {
    console.error('addCustomer error:', error);
    return res.status(500).json({ success: false, message: 'Failed to add customer.' });
  }
}

/**
 * POST /api/customer/credits/topup
 * Top up customer credits and record in customer_credit_transactions table.
 *
 * Stores:
 * - Transaction ID (id / transaction_id)
 * - Customer ID (Foreign Key)
 * - Credit Top-Up Amount (amount / topup_amount)
 * - Payment Method
 * - Created Date and Time (created_at)
 */
async function topupCustomerCredits(req, res) {
  let conn;
  try {
    const { customer_id, customerId, amount, topup_amount, payment_method } = req.body || {};

    const targetCustomerId = parseInt(customer_id || customerId, 10);
    if (isNaN(targetCustomerId) || targetCustomerId <= 0) {
      return res.status(400).json({ success: false, message: 'Valid customer ID is required.' });
    }

    const topupAmount = parseFloat(amount !== undefined ? amount : topup_amount);
    if (isNaN(topupAmount) || topupAmount <= 0) {
      return res.status(400).json({ success: false, message: 'Top-up amount must be greater than 0.' });
    }

    const paymentMethod = String(payment_method || 'Cash').trim();
    if (!paymentMethod) {
      return res.status(400).json({ success: false, message: 'Payment method is required.' });
    }

    conn = await db.getConnection();
    await conn.beginTransaction();

    // 1. Verify customer exists
    const [custRows] = await conn.execute(
      'SELECT id, name, phone, credits, points, status FROM customers WHERE id = ? FOR UPDATE',
      [targetCustomerId]
    );

    if (custRows.length === 0) {
      await conn.rollback();
      return res.status(404).json({ success: false, message: 'Customer not found.' });
    }

    const customer = custRows[0];
    if (customer.status === 'Inactive') {
      await conn.rollback();
      return res.status(403).json({ success: false, message: 'Cannot top up credits for inactive customer.' });
    }

    const currentBalance = parseFloat(customer.credits || 0);
    const newBalance = parseFloat((currentBalance + topupAmount).toFixed(2));

    // 2. Insert into customer_credit_transactions (stores only credit top-ups)
    const [txResult] = await conn.execute(
      `INSERT INTO customer_credit_transactions 
       (customer_id, amount, payment_method) 
       VALUES (?, ?, ?)`,
      [targetCustomerId, topupAmount, paymentMethod]
    );

    // 3. Update customer's available credit balance
    await conn.execute(
      'UPDATE customers SET credits = ? WHERE id = ?',
      [newBalance, targetCustomerId]
    );

    await conn.commit();

    return res.status(201).json({
      success: true,
      message: 'Credit top-up successful.',
      transaction: {
        id: txResult.insertId,
        transaction_id: txResult.insertId,
        customer_id: targetCustomerId,
        amount: topupAmount,
        topup_amount: topupAmount,
        payment_method: paymentMethod,
        created_at: new Date().toISOString(),
      },
      customer: {
        id: targetCustomerId,
        name: customer.name,
        phone: customer.phone,
        credits: newBalance,
        points: parseInt(customer.points || 0, 10),
      },
    });
  } catch (error) {
    if (conn) {
      try { await conn.rollback(); } catch (_) { }
    }
    console.error('topupCustomerCredits error:', error);
    return res.status(500).json({ success: false, message: 'Failed to process credit top-up.' });
  } finally {
    if (conn) conn.release();
  }
}

/**
 * GET /api/customer/credits/transactions/:customerId
 * Get credit top-up transactions for a customer.
 */
async function getCustomerCreditTransactions(req, res) {
  try {
    const rawId = req.params.customerId || req.params.customer_id || req.query.customer_id;
    const customerId = parseInt(rawId, 10);
    if (isNaN(customerId) || customerId <= 0) {
      return res.status(400).json({ success: false, message: 'Valid customer ID is required.' });
    }

    const [custRows] = await db.execute(
      'SELECT id, name, phone, credits, points, status FROM customers WHERE id = ? LIMIT 1',
      [customerId]
    );

    if (custRows.length === 0) {
      return res.status(404).json({ success: false, message: 'Customer not found.' });
    }

    const [transactions] = await db.execute(
      `SELECT id, id AS transaction_id, customer_id, amount, amount AS topup_amount, 
              payment_method, created_at 
       FROM customer_credit_transactions 
       WHERE customer_id = ? 
       ORDER BY created_at DESC, id DESC`,
      [customerId]
    );

    return res.status(200).json({
      success: true,
      customer: {
        id: custRows[0].id,
        name: custRows[0].name,
        phone: custRows[0].phone,
        credits: parseFloat(custRows[0].credits || 0),
        points: parseInt(custRows[0].points || 0, 10),
      },
      transactions: transactions.map((t) => ({
        id: t.id,
        transaction_id: t.transaction_id,
        customer_id: t.customer_id,
        amount: parseFloat(t.amount || 0),
        topup_amount: parseFloat(t.topup_amount || 0),
        payment_method: t.payment_method,
        created_at: t.created_at,
      })),
    });
  } catch (error) {
    console.error('getCustomerCreditTransactions error:', error);
    return res.status(500).json({ success: false, message: 'Failed to fetch credit transactions.' });
  }
}

/**
 * GET /api/customers/credits/transactions
 * GET /api/customer/credits/transactions
 * Admin endpoint: List customer credit top-up transactions with server-side pagination and search.
 * Only displays credit top-up records, not regular order payments or credit deductions.
 */
async function getAllCreditTransactions(req, res) {
  try {
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.max(1, Math.min(100, parseInt(req.query.limit, 10) || 20));
    const offset = (page - 1) * limit;
    const search = String(req.query.search || '').trim();

    let whereConditions = [];
    const params = [];

    if (search) {
      whereConditions.push('(c.name LIKE ? OR c.phone LIKE ? OR t.payment_method LIKE ?)');
      const wildcard = `%${search}%`;
      params.push(wildcard, wildcard, wildcard);
    }

    const whereClause = whereConditions.length > 0 ? `WHERE ${whereConditions.join(' AND ')}` : '';

    const [countRows] = await db.execute(
      `SELECT COUNT(*) AS total, COALESCE(SUM(t.amount), 0) AS total_amount
       FROM customer_credit_transactions t
       INNER JOIN customers c ON c.id = t.customer_id
       ${whereClause}`,
      params
    );
    const total = countRows[0] ? parseInt(countRows[0].total, 10) : 0;
    const totalAmount = countRows[0] ? parseFloat(countRows[0].total_amount) : 0.0;

    const [transactions] = await db.execute(
      `SELECT t.id,
              t.id AS transaction_id,
              t.customer_id,
              t.amount AS credit_amount,
              t.amount,
              t.payment_method,
              t.created_at,
              c.name AS customer_name,
              c.phone AS customer_phone,
              c.credits AS customer_available_credits,
              c.points AS customer_points
       FROM customer_credit_transactions t
       INNER JOIN customers c ON c.id = t.customer_id
       ${whereClause}
       ORDER BY t.created_at DESC, t.id DESC
       LIMIT ${limit} OFFSET ${offset}`,
      params
    );

    return res.status(200).json({
      success: true,
      transactions: transactions.map((t) => ({
        id: t.id,
        transaction_id: t.id,
        customer_id: t.customer_id,
        customer_name: t.customer_name,
        customer_phone: t.customer_phone,
        credit_amount: parseFloat(t.amount || 0),
        amount: parseFloat(t.amount || 0),
        payment_method: t.payment_method,
        created_at: t.created_at,
        customer_available_credits: parseFloat(t.customer_available_credits || 0),
      })),
      summary: {
        total_transactions: total,
        total_credit_amount: totalAmount,
      },
      pagination: {
        total,
        page,
        limit,
        totalPages: Math.ceil(total / limit) || 1,
      },
    });
  } catch (error) {
    console.error('getAllCreditTransactions error:', error);
    return res.status(500).json({ success: false, message: 'Failed to fetch credit top-up transactions.' });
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
  topupCustomerCredits,
  getCustomerCreditTransactions,
  getAllCreditTransactions,
};

/**
 * PUT /api/customer/profile
 * Update customer profile details (name, phone)
 */
async function updateCustomerProfile(req, res) {
  try {
    let customerId = null;

    // 1. Check Bearer Token
    const authHeader = req.headers.authorization || '';
    const [scheme, token] = authHeader.split(' ');
    if (scheme === 'Bearer' && token) {
      try {
        const payload = jwt.verify(token, JWT_SECRET);
        if (payload && payload.id) {
          customerId = payload.id;
        }
      } catch (err) {
        // token invalid or expired
      }
    }

    // 2. Check params or body
    if (!customerId && req.params.id) {
      customerId = req.params.id;
    }
    if (!customerId && req.body.customer_id) {
      customerId = req.body.customer_id;
    }

    if (!customerId) {
      return res.status(401).json({
        success: false,
        message: 'Authentication required to update profile.',
      });
    }

    const { name, phone } = req.body;

    if (!name || !name.trim()) {
      return res.status(400).json({
        success: false,
        message: 'Name is required.',
      });
    }

    if (!phone || !phone.trim()) {
      return res.status(400).json({
        success: false,
        message: 'Phone number is required.',
      });
    }

    const trimmedName = name.trim();
    const trimmedPhone = phone.trim();

    // Check if phone number is already registered to another customer
    const [existing] = await db.execute(
      'SELECT id FROM customers WHERE phone = ? AND id != ? LIMIT 1',
      [trimmedPhone, customerId]
    );

    if (existing.length > 0) {
      return res.status(400).json({
        success: false,
        message: 'This phone number is already registered to another customer.',
      });
    }

    // Update customer in database
    await db.execute(
      'UPDATE customers SET name = ?, phone = ?, updated_at = NOW() WHERE id = ?',
      [trimmedName, trimmedPhone, customerId]
    );

    // Fetch updated record
    const [rows] = await db.execute(
      'SELECT id, name, phone, credits, points, status, created_at, updated_at FROM customers WHERE id = ? LIMIT 1',
      [customerId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Customer not found.',
      });
    }

    const updatedCustomer = {
      ...rows[0],
      credits: parseFloat(rows[0].credits || 0),
      points: parseInt(rows[0].points || 0, 10),
    };

    return res.status(200).json({
      success: true,
      message: 'Profile updated successfully.',
      customer: updatedCustomer,
    });
  } catch (error) {
    console.error('updateCustomerProfile error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update profile.',
    });
  }
}

module.exports.updateCustomerProfile = updateCustomerProfile;
