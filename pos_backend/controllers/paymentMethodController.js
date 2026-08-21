const db = require('../config/db');

/**
 * GET /api/payment-methods
 * Retrieve payment methods. Supports ?enabled_only=true for customer app.
 */
async function getPaymentMethods(req, res) {
  try {
    const { enabled_only } = req.query;

    let sql = 'SELECT * FROM payment_methods';
    const params = [];

    if (enabled_only === 'true' || enabled_only === '1') {
      sql += ' WHERE is_enabled = 1';
    }

    sql += ' ORDER BY display_order ASC, id ASC';

    const [rows] = await db.execute(sql, params);

    return res.status(200).json({
      success: true,
      payment_methods: rows,
    });
  } catch (error) {
    console.error('getPaymentMethods error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch payment methods.',
    });
  }
}

/**
 * POST /api/payment-methods
 * Admin endpoint: Create a new payment method.
 */
async function addPaymentMethod(req, res) {
  try {
    const { name, code, is_enabled = 1, display_order = 0 } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Payment method name is required.',
      });
    }

    const trimmedName = String(name).trim();
    const cleanCode = (code ? String(code).trim().toLowerCase() : trimmedName.toLowerCase().replace(/[^a-z0-9]/g, '_'));
    const enabledVal = is_enabled === false || is_enabled === 0 || is_enabled === '0' ? 0 : 1;
    const orderVal = parseInt(display_order, 10) || 0;

    const [existing] = await db.execute(
      'SELECT id FROM payment_methods WHERE name = ? OR code = ? LIMIT 1',
      [trimmedName, cleanCode]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'A payment method with this name or code already exists.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO payment_methods (name, code, is_enabled, display_order) VALUES (?, ?, ?, ?)',
      [trimmedName, cleanCode, enabledVal, orderVal]
    );

    const [newRow] = await db.execute(
      'SELECT * FROM payment_methods WHERE id = ?',
      [result.insertId]
    );

    return res.status(201).json({
      success: true,
      message: 'Payment method created successfully.',
      payment_method: newRow[0],
    });
  } catch (error) {
    console.error('addPaymentMethod error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to add payment method.',
    });
  }
}

/**
 * PUT /api/payment-methods/:id
 * Admin endpoint: Update payment method details.
 */
async function updatePaymentMethod(req, res) {
  try {
    const { id } = req.params;
    const { name, code, is_enabled, display_order } = req.body;

    const [existing] = await db.execute('SELECT * FROM payment_methods WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }

    const current = existing[0];
    const updatedName = name !== undefined ? String(name).trim() : current.name;
    const updatedCode = code !== undefined ? String(code).trim().toLowerCase() : current.code;
    const updatedEnabled = is_enabled !== undefined ? (is_enabled ? 1 : 0) : current.is_enabled;
    const updatedOrder = display_order !== undefined ? parseInt(display_order, 10) || 0 : current.display_order;

    await db.execute(
      'UPDATE payment_methods SET name = ?, code = ?, is_enabled = ?, display_order = ? WHERE id = ?',
      [updatedName, updatedCode, updatedEnabled, updatedOrder, id]
    );

    const [updatedRow] = await db.execute('SELECT * FROM payment_methods WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Payment method updated successfully.',
      payment_method: updatedRow[0],
    });
  } catch (error) {
    console.error('updatePaymentMethod error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update payment method.',
    });
  }
}

/**
 * PUT /api/payment-methods/:id/toggle
 * Admin endpoint: Toggle enable/disable status of a payment method.
 */
async function togglePaymentMethod(req, res) {
  try {
    const { id } = req.params;
    const { is_enabled } = req.body;

    const [existing] = await db.execute('SELECT * FROM payment_methods WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }

    let nextState;
    if (is_enabled !== undefined) {
      nextState = (is_enabled === true || is_enabled === 1 || is_enabled === '1') ? 1 : 0;
    } else {
      nextState = existing[0].is_enabled === 1 ? 0 : 1;
    }

    await db.execute('UPDATE payment_methods SET is_enabled = ? WHERE id = ?', [nextState, id]);
    const [updatedRow] = await db.execute('SELECT * FROM payment_methods WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: `Payment method ${nextState === 1 ? 'enabled' : 'disabled'} successfully.`,
      payment_method: updatedRow[0],
    });
  } catch (error) {
    console.error('togglePaymentMethod error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to toggle payment method.',
    });
  }
}

/**
 * DELETE /api/payment-methods/:id
 * Admin endpoint: Delete a payment method.
 */
async function deletePaymentMethod(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM payment_methods WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }

    await db.execute('DELETE FROM payment_methods WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Payment method deleted successfully.',
    });
  } catch (error) {
    console.error('deletePaymentMethod error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete payment method.',
    });
  }
}

module.exports = {
  getPaymentMethods,
  addPaymentMethod,
  updatePaymentMethod,
  togglePaymentMethod,
  deletePaymentMethod,
};
