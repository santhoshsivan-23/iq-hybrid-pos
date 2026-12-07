const db = require('../config/db');
const { resolveBusinessIdFromReq } = require('../utils/businessValidator');
const {
  buildJunctionLocationFilterSql,
  resolveWriteLocationIds,
  hydrateLocationsMap,
  syncEntityLocations,
} = require('../utils/locationValidator');

async function authorizePaymentMethodAccess(pmId, req) {
  if (!req || !req.locationScope) return true;
  const [rows] = await db.execute(
    'SELECT location_id FROM payment_method_locations WHERE payment_method_id = ?',
    [pmId]
  );
  if (rows.length === 0) return true;
  const pmLocs = rows.map((r) => Number(r.location_id));
  if (req.locationScope === 'all') {
    return Array.isArray(req.locationIds) && pmLocs.some((id) => req.locationIds.includes(id));
  }
  return pmLocs.includes(Number(req.locationId));
}

function attachLocationsToPaymentMethod(row, locs = []) {
  if (!row) return row;
  return {
    ...row,
    location_id: locs[0]?.id || null,
    location_ids: locs.map((l) => l.id),
    locations: locs,
  };
}

const VALID_CHANNELS = ['POS', 'Smart Ordering', 'Both'];

function normalizeChannel(raw) {
  if (raw === undefined || raw === null) return null;
  const v = String(raw).trim().toLowerCase();
  if (!v) return null;
  if (v === 'pos') return 'POS';
  if (v === 'smart_ordering' || v === 'smart ordering' || v === 'smartordering') {
    return 'Smart Ordering';
  }
  if (v === 'both' || v === 'all') return 'Both';
  return null;
}

function parseEnabledFlag(val) {
  return (val === false || val === 0 || val === '0' || String(val).trim().toLowerCase() === 'false')
    ? 0
    : 1;
}

function isPermanentCashRow(row) {
  if (!row) return false;
  return (
    Number(row.is_permanent) === 1 ||
    String(row.code || '').trim().toLowerCase() === 'cash' ||
    String(row.name || '').trim().toLowerCase() === 'cash'
  );
}

/**
 * GET /api/payment-methods
 * Retrieve payment methods.
 * Supports:
 *   ?enabled_only=true|1
 *   ?channel=pos|smart_ordering|both (case-insensitive)
 */
async function getPaymentMethods(req, res) {
  try {
    const { enabled_only, channel } = req.query;
    const businessId = req.businessId || resolveBusinessIdFromReq(req);

    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const locFilter = buildJunctionLocationFilterSql('payment_method_locations', 'payment_method_id', 'pm', req);
    const conditions = ['pm.business_id = ?', locFilter.clause];
    const params = [businessId, ...locFilter.params];

    if (enabled_only === 'true' || enabled_only === '1') {
      conditions.push('pm.is_enabled = 1');
    }

    if (channel !== undefined && String(channel).trim() !== '') {
      const normalized = normalizeChannel(channel);
      if (!normalized) {
        return res.status(400).json({
          success: false,
          message: `Invalid channel filter "${channel}". Allowed values: POS, Smart Ordering, Both.`,
        });
      }
      if (normalized === 'POS') {
        conditions.push("pm.available_in IN ('POS', 'Both')");
      } else if (normalized === 'Smart Ordering') {
        conditions.push("pm.available_in IN ('Smart Ordering', 'Both')");
      } else {
        conditions.push("pm.available_in = 'Both'");
      }
    }

    let sql = 'SELECT pm.* FROM payment_methods pm WHERE ' + conditions.join(' AND ');
    sql += ' ORDER BY pm.display_order ASC, pm.id ASC';

    const [rows] = await db.execute(sql, params);
    const locMap = await hydrateLocationsMap('payment_method_locations', 'payment_method_id', rows.map((r) => r.id), db);
    const hydrated = rows.map((r) => attachLocationsToPaymentMethod(r, locMap.get(Number(r.id)) || []));

    return res.status(200).json({
      success: true,
      business_id: businessId,
      payment_methods: hydrated,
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
    const businessId = req.businessId || resolveBusinessIdFromReq(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const {
      name,
      code,
      is_enabled = 1,
      display_order = 0,
      available_in = 'Both',
    } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Payment method name is required.',
      });
    }

    const normalizedChannel = normalizeChannel(available_in);
    if (!normalizedChannel || !VALID_CHANNELS.includes(normalizedChannel)) {
      return res.status(400).json({
        success: false,
        message: 'Valid selection option (POS, Smart Ordering, or Both) is required.',
      });
    }

    const trimmedName = String(name).trim();
    const cleanCode = (
      code
        ? String(code).trim().toLowerCase().replace(/[^a-z0-9_]/g, '_')
        : trimmedName.toLowerCase().replace(/[^a-z0-9]/g, '_')
    ).replace(/_+/g, '_').replace(/^_|_$/g, '') || 'payment_method';

    const enabledVal = parseEnabledFlag(is_enabled);
    const orderVal = parseInt(display_order, 10) || 0;

    if (trimmedName.toLowerCase() === 'cash' || cleanCode === 'cash') {
      return res.status(409).json({
        success: false,
        message: 'Cash is already configured as a permanent payment method.',
      });
    }

    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const writeLocationIds = locCheck.locationIds;

    const [existing] = await db.execute(
      'SELECT id FROM payment_methods WHERE business_id = ? AND (LOWER(name) = LOWER(?) OR LOWER(code) = LOWER(?)) LIMIT 1',
      [businessId, trimmedName, cleanCode]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'A payment method with this name or code already exists.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO payment_methods (business_id, name, code, is_enabled, display_order, available_in, is_permanent) VALUES (?, ?, ?, ?, ?, ?, 0)',
      [businessId, trimmedName, cleanCode, enabledVal, orderVal, normalizedChannel]
    );
    await syncEntityLocations(db, 'payment_method_locations', 'payment_method_id', businessId, result.insertId, writeLocationIds);

    const [newRow] = await db.execute(
      'SELECT * FROM payment_methods WHERE id = ? AND business_id = ?',
      [result.insertId, businessId]
    );
    const locMap = await hydrateLocationsMap('payment_method_locations', 'payment_method_id', [result.insertId], db);

    return res.status(201).json({
      success: true,
      message: 'Payment method created successfully.',
      payment_method: attachLocationsToPaymentMethod(newRow[0], locMap.get(Number(result.insertId)) || []),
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
    const businessId = req.businessId || resolveBusinessIdFromReq(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const { id } = req.params;
    const { name, code, is_enabled, display_order, available_in } = req.body;

    const [existing] = await db.execute('SELECT * FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }
    if (!(await authorizePaymentMethodAccess(id, req))) {
      return res.status(403).json({ success: false, message: 'Payment method belongs to another business location.' });
    }

    let nextLocationIds = null;
    if (req.body?.location_ids !== undefined || req.body?.location_id !== undefined) {
      const locCheck = await resolveWriteLocationIds(req, { multi: true });
      if (!locCheck.valid) {
        return res.status(locCheck.statusCode || 400).json({
          success: false,
          message: locCheck.message,
        });
      }
      nextLocationIds = locCheck.locationIds;
    }

    const current = existing[0];
    const permanentCash = isPermanentCashRow(current);

    const updatedName = name !== undefined ? String(name).trim() : current.name;
    const updatedCode = code !== undefined
      ? String(code).trim().toLowerCase().replace(/[^a-z0-9_]/g, '_')
      : current.code;

    if (!updatedName) {
      return res.status(400).json({
        success: false,
        message: 'Payment method name cannot be empty.',
      });
    }
    if (!updatedCode) {
      return res.status(400).json({
        success: false,
        message: 'Payment method code cannot be empty.',
      });
    }

    if (permanentCash) {
      if (
        updatedName.toLowerCase() !== 'cash' ||
        updatedCode.toLowerCase() !== 'cash'
      ) {
        return res.status(400).json({
          success: false,
          message: 'Cash is a permanent payment method and its name or code cannot be changed.',
        });
      }
    }

    let updatedAvailableIn = current.available_in || 'Both';
    if (available_in !== undefined) {
      const normalizedChannel = normalizeChannel(available_in);
      if (!normalizedChannel || !VALID_CHANNELS.includes(normalizedChannel)) {
        return res.status(400).json({
          success: false,
          message: 'Valid selection option (POS, Smart Ordering, or Both) is required.',
        });
      }
      updatedAvailableIn = normalizedChannel;
    }

    const [conflicts] = await db.execute(
      'SELECT id FROM payment_methods WHERE business_id = ? AND (LOWER(name) = LOWER(?) OR LOWER(code) = LOWER(?)) AND id <> ? LIMIT 1',
      [businessId, updatedName, updatedCode, id]
    );
    if (conflicts.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Another payment method with this name or code already exists.',
      });
    }

    const updatedEnabled = is_enabled !== undefined ? parseEnabledFlag(is_enabled) : current.is_enabled;
    const updatedOrder = display_order !== undefined
      ? (parseInt(display_order, 10) || 0)
      : current.display_order;

    await db.execute(
      'UPDATE payment_methods SET name = ?, code = ?, is_enabled = ?, display_order = ?, available_in = ? WHERE id = ? AND business_id = ?',
      [
        permanentCash ? 'Cash' : updatedName,
        permanentCash ? 'cash' : updatedCode,
        updatedEnabled,
        updatedOrder,
        updatedAvailableIn,
        id,
        businessId,
      ]
    );
    if (nextLocationIds) {
      await syncEntityLocations(db, 'payment_method_locations', 'payment_method_id', businessId, id, nextLocationIds);
    }

    const [updatedRow] = await db.execute('SELECT * FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);
    const locMap = await hydrateLocationsMap('payment_method_locations', 'payment_method_id', [Number(id)], db);

    return res.status(200).json({
      success: true,
      message: 'Payment method updated successfully.',
      payment_method: attachLocationsToPaymentMethod(updatedRow[0], locMap.get(Number(id)) || []),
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
    const businessId = req.businessId || resolveBusinessIdFromReq(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const { id } = req.params;
    const { is_enabled } = req.body;

    const [existing] = await db.execute('SELECT * FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }
    if (!(await authorizePaymentMethodAccess(id, req))) {
      return res.status(403).json({ success: false, message: 'Payment method belongs to another business location.' });
    }

    let nextState;
    if (is_enabled !== undefined) {
      nextState = parseEnabledFlag(is_enabled);
    } else {
      nextState = existing[0].is_enabled === 1 ? 0 : 1;
    }

    await db.execute('UPDATE payment_methods SET is_enabled = ? WHERE id = ? AND business_id = ?', [nextState, id, businessId]);
    const [updatedRow] = await db.execute('SELECT * FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);
    const locMap = await hydrateLocationsMap('payment_method_locations', 'payment_method_id', [Number(id)], db);

    return res.status(200).json({
      success: true,
      message: `Payment method ${nextState === 1 ? 'enabled' : 'disabled'} successfully.`,
      payment_method: attachLocationsToPaymentMethod(updatedRow[0], locMap.get(Number(id)) || []),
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
 * Admin endpoint: Delete a payment method (Permanent Cash cannot be deleted).
 */
async function deletePaymentMethod(req, res) {
  try {
    const businessId = req.businessId || resolveBusinessIdFromReq(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }

    const { id } = req.params;

    const [existing] = await db.execute('SELECT * FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Payment method not found.' });
    }
    if (!(await authorizePaymentMethodAccess(id, req))) {
      return res.status(403).json({ success: false, message: 'Payment method belongs to another business location.' });
    }

    if (isPermanentCashRow(existing[0])) {
      return res.status(403).json({
        success: false,
        message: 'Cash is a permanent payment method and cannot be deleted.',
      });
    }

    await db.execute('DELETE FROM payment_method_locations WHERE payment_method_id = ?', [id]);
    await db.execute('DELETE FROM payment_methods WHERE id = ? AND business_id = ?', [id, businessId]);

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
