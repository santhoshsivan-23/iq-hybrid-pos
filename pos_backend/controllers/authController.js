const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('../config/db');
require('dotenv').config();

// ─────────────────────────────────────────
// Helper: generate a unique 3-digit business_id (100–999)
// ─────────────────────────────────────────
async function generateUniqueBusinessId() {
  let unique = false;
  let businessId = '';

  while (!unique) {
    // Random integer between 100 and 999 inclusive
    const candidate = String(Math.floor(100 + Math.random() * 900));

    const [rows] = await db.execute(
      'SELECT id FROM users WHERE business_id = ?',
      [candidate]
    );

    if (rows.length === 0) {
      businessId = candidate;
      unique = true;
    }
  }

  return businessId;
}

// ─────────────────────────────────────────
// POST /api/auth/register
// ─────────────────────────────────────────
async function register(req, res) {
  try {
    const {
      company_name,
      username,
      email,
      phone,
      password,
      confirm_password,
      industry,
    } = req.body;

    // 1. Password match check
    if (password !== confirm_password) {
      return res.status(400).json({
        success: false,
        message: 'Passwords do not match.',
      });
    }

    // 2. Uniqueness checks
    const [existingEmail] = await db.execute(
      'SELECT id FROM users WHERE email = ?',
      [email.toLowerCase().trim()]
    );
    if (existingEmail.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Email address is already registered.',
      });
    }

    const [existingUsername] = await db.execute(
      'SELECT id FROM users WHERE username = ?',
      [username.trim()]
    );
    if (existingUsername.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Username is already taken.',
      });
    }

    const [existingPhone] = await db.execute(
      'SELECT id FROM users WHERE phone = ?',
      [phone.trim()]
    );
    if (existingPhone.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Phone number is already registered.',
      });
    }

    // 3. Hash the password
    const hashedPassword = await bcrypt.hash(password, 10);

    // 4. Generate unique 3-digit business_id
    const businessId = await generateUniqueBusinessId();

    // 5. Insert user
    const [result] = await db.execute(
      `INSERT INTO users
        (business_id, company_name, username, email, phone, password, industry, role)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'Admin')`,
      [
        businessId,
        company_name.trim(),
        username.trim(),
        email.toLowerCase().trim(),
        phone.trim(),
        hashedPassword,
        industry.trim(),
      ]
    );

    // 6. Return success (no password in response)
    return res.status(201).json({
      success: true,
      message: 'Registration successful.',
      user: {
        id: result.insertId,
        business_id: businessId,
        company_name: company_name.trim(),
        username: username.trim(),
        email: email.toLowerCase().trim(),
        phone: phone.trim(),
        industry: industry.trim(),
        role: 'Admin',
      },
    });
  } catch (error) {
    console.error('Register error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error. Please try again.',
    });
  }
}

// ─────────────────────────────────────────
// POST /api/auth/login
// ─────────────────────────────────────────
async function login(req, res) {
  try {
    const { email_or_username, password } = req.body;

    const identifier = email_or_username.trim();

    // 1. Find user by email OR username
    const [rows] = await db.execute(
      'SELECT * FROM users WHERE email = ? OR username = ?',
      [identifier.toLowerCase(), identifier]
    );

    if (rows.length === 0) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email/username or password.',
      });
    }

    const user = rows[0];

    // 2. Compare password
    const passwordMatch = await bcrypt.compare(password, user.password);
    if (!passwordMatch) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email/username or password.',
      });
    }

    // 3. Deactivated accounts keep their credentials but lose access. Checked
    //    only after the password matched, so the specific message is never a
    //    way for a stranger to learn which usernames exist.
    if (user.status === 'Inactive') {
      return res.status(403).json({
        success: false,
        message: 'This account is deactivated. Please contact your administrator.',
      });
    }

    // 4. Sign JWT
    const token = jwt.sign(
      {
        id: user.id,
        business_id: user.business_id,
        username: user.username,
        role: user.role,
      },
      process.env.JWT_SECRET,
      { expiresIn: process.env.JWT_EXPIRES_IN }
    );

    // 5. Return user info + token (no password)
    return res.status(200).json({
      success: true,
      message: 'Login successful.',
      token,
      user: {
        id: user.id,
        business_id: user.business_id,
        company_name: user.company_name,
        username: user.username,
        email: user.email,
        phone: user.phone,
        industry: user.industry,
        role: user.role,
        status: user.status,
        created_at: user.created_at,
      },
    });
  } catch (error) {
    console.error('Login error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error. Please try again.',
    });
  }
}

module.exports = { register, login };
