const db = require('../config/db');

/**
 * Resolves the business_id for the incoming request.
 * Prioritizes:
 * 1. req.user.business_id (from JWT verification)
 * 2. Header 'x-business-id'
 * 3. req.body.business_id or req.query.business_id
 * 4. Business ID from users table (Admin)
 * 5. Default fallback '100'
 */
async function resolveBusinessId(req) {
  if (req.user && req.user.business_id) {
    return String(req.user.business_id).trim();
  }
  const fromParam =
    (req.query && req.query.business_id) ||
    (req.body && req.body.business_id) ||
    (req.headers && req.headers['x-business-id']);
  if (fromParam && String(fromParam).trim()) {
    return String(fromParam).trim();
  }
  const authHeader = (req.headers && req.headers.authorization) || '';
  if (authHeader.startsWith('Bearer ')) {
    try {
      const jwt = require('jsonwebtoken');
      const payload = jwt.verify(authHeader.split(' ')[1], process.env.JWT_SECRET);
      if (payload && payload.business_id) {
        return String(payload.business_id).trim();
      }
    } catch (_) { }
  }
  try {
    const [rows] = await db.execute(
      "SELECT business_id FROM users WHERE role = 'Admin' AND business_id IS NOT NULL AND business_id != '' LIMIT 1"
    );
    if (rows.length > 0 && rows[0].business_id) {
      return String(rows[0].business_id).trim();
    }
  } catch (_) { }
  return '100';
}

function parseIdArray(raw) {
  if (!raw) return [];
  if (Array.isArray(raw)) {
    return raw.map((x) => parseInt(x, 10)).filter((x) => !isNaN(x) && x > 0);
  }
  if (typeof raw === 'string') {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.map((x) => parseInt(x, 10)).filter((x) => !isNaN(x) && x > 0);
      }
    } catch (_) {
      return raw
        .split(',')
        .map((x) => parseInt(x.trim(), 10))
        .filter((x) => !isNaN(x) && x > 0);
    }
  }
  return [];
}

function formatPrinter(row) {
  if (!row) return null;
  return {
    id: row.id,
    business_id: String(row.business_id || ''),
    printer_name: row.printer_name,
    connection_type: row.connection_type || 'lan',
    ip_address: row.ip_address,
    port: parseInt(row.port, 10) || 9100,
    paper_size: row.paper_size || 'mm80',
    is_enabled: Boolean(row.is_enabled),
    is_default: Boolean(row.is_default),
    order_receipt_enabled: Boolean(row.order_receipt_enabled),
    kitchen_receipt_enabled: Boolean(row.kitchen_receipt_enabled),
    print_reports: Boolean(row.print_reports),
    store_logo_path: row.store_logo_path || null,
    addr_line1: row.addr_line1 || null,
    addr_line2: row.addr_line2 || null,
    addr_line3: row.addr_line3 || null,
    addr_line4: row.addr_line4 || null,
    phone_number: row.phone_number || null,
    business_name: row.business_name || '',
    printer_group_id: row.printer_group_id != null ? parseInt(row.printer_group_id, 10) : null,
    printer_group_name: row.printer_group_name || null,
    assignment_type: row.assignment_type || null,
    category_ids: parseIdArray(row.category_ids),
    product_ids: parseIdArray(row.product_ids),
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

// GET /api/printers
async function getPrinters(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const [rows] = await db.execute(
      `SELECT p.*,
              pg.name AS printer_group_name,
              pg.assignment_type,
              pg.category_ids,
              pg.product_ids
       FROM printers p
       LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
       WHERE p.business_id = ? AND p.connection_type = 'lan'
       ORDER BY p.is_default DESC, p.printer_name ASC`,
      [businessId]
    );

    return res.status(200).json({
      success: true,
      business_id: businessId,
      printers: rows.map(formatPrinter),
      count: rows.length,
    });
  } catch (error) {
    console.error('getPrinters error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve LAN printers.',
    });
  }
}

// POST /api/printers
async function addPrinter(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const {
      printer_name,
      ip_address,
      port = 9100,
      paper_size = 'mm80',
      is_enabled = 1,
      is_default = 0,
      order_receipt_enabled = 1,
      kitchen_receipt_enabled = 1,
      print_reports = 0,
      store_logo_path = null,
      addr_line1 = null,
      addr_line2 = null,
      addr_line3 = null,
      addr_line4 = null,
      phone_number = null,
      business_name = '',
      printer_group_id = null,
    } = req.body;

    if (!printer_name || String(printer_name).trim() === '') {
      return res.status(400).json({ success: false, message: 'Printer name is required.' });
    }
    if (!ip_address || String(ip_address).trim() === '') {
      return res.status(400).json({ success: false, message: 'IP address is required for LAN printers.' });
    }

    const cleanIp = String(ip_address).trim();
    const cleanPort = parseInt(port, 10) || 9100;
    const isDef = is_default ? 1 : 0;
    const cleanGroupId = (printer_group_id != null && !isNaN(parseInt(printer_group_id, 10)) && parseInt(printer_group_id, 10) > 0)
      ? parseInt(printer_group_id, 10)
      : null;

    if (isDef === 1) {
      await db.execute('UPDATE printers SET is_default = 0 WHERE business_id = ?', [businessId]);
    }

    const [result] = await db.execute(
      `INSERT INTO printers (
        business_id, printer_name, connection_type, ip_address, port, paper_size,
        is_enabled, is_default, order_receipt_enabled, kitchen_receipt_enabled, print_reports,
        store_logo_path, addr_line1, addr_line2, addr_line3, addr_line4, phone_number, business_name, printer_group_id
      ) VALUES (?, ?, 'lan', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON DUPLICATE KEY UPDATE
        printer_name = VALUES(printer_name),
        paper_size = VALUES(paper_size),
        is_enabled = VALUES(is_enabled),
        is_default = VALUES(is_default),
        order_receipt_enabled = VALUES(order_receipt_enabled),
        kitchen_receipt_enabled = VALUES(kitchen_receipt_enabled),
        print_reports = VALUES(print_reports),
        store_logo_path = VALUES(store_logo_path),
        addr_line1 = VALUES(addr_line1),
        addr_line2 = VALUES(addr_line2),
        addr_line3 = VALUES(addr_line3),
        addr_line4 = VALUES(addr_line4),
        phone_number = VALUES(phone_number),
        business_name = VALUES(business_name),
        printer_group_id = VALUES(printer_group_id),
        updated_at = NOW()`,
      [
        businessId,
        String(printer_name).trim(),
        cleanIp,
        cleanPort,
        paper_size || 'mm80',
        is_enabled ? 1 : 0,
        isDef,
        order_receipt_enabled ? 1 : 0,
        kitchen_receipt_enabled ? 1 : 0,
        print_reports ? 1 : 0,
        store_logo_path || null,
        addr_line1 || null,
        addr_line2 || null,
        addr_line3 || null,
        addr_line4 || null,
        phone_number || null,
        business_name || '',
        cleanGroupId,
      ]
    );

    const insertedId = result.insertId || (
      (await db.execute(
        'SELECT id FROM printers WHERE business_id = ? AND ip_address = ? AND port = ? LIMIT 1',
        [businessId, cleanIp, cleanPort]
      ))[0][0]?.id
    );

    const [savedRows] = await db.execute(
      `SELECT p.*,
              pg.name AS printer_group_name,
              pg.assignment_type,
              pg.category_ids,
              pg.product_ids
       FROM printers p
       LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
       WHERE p.id = ?`,
      [insertedId]
    );
    const saved = savedRows.length > 0 ? formatPrinter(savedRows[0]) : null;

    return res.status(201).json({
      success: true,
      message: 'LAN printer saved successfully.',
      printer: saved,
    });
  } catch (error) {
    console.error('addPrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to save LAN printer.',
    });
  }
}

// PUT /api/printers/:id
async function updatePrinter(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { id } = req.params;
    const {
      printer_name,
      ip_address,
      port = 9100,
      paper_size = 'mm80',
      is_enabled = 1,
      is_default = 0,
      order_receipt_enabled = 1,
      kitchen_receipt_enabled = 1,
      print_reports = 0,
      store_logo_path = null,
      addr_line1 = null,
      addr_line2 = null,
      addr_line3 = null,
      addr_line4 = null,
      phone_number = null,
      business_name = '',
      printer_group_id,
    } = req.body;

    const [existing] = await db.execute(
      'SELECT * FROM printers WHERE id = ? AND business_id = ?',
      [id, businessId]
    );

    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Printer not found.' });
    }

    const isDef = is_default ? 1 : 0;
    if (isDef === 1) {
      await db.execute('UPDATE printers SET is_default = 0 WHERE business_id = ? AND id != ?', [businessId, id]);
    }

    const cleanGroupId = (printer_group_id !== undefined)
      ? (printer_group_id != null && !isNaN(parseInt(printer_group_id, 10)) && parseInt(printer_group_id, 10) > 0 ? parseInt(printer_group_id, 10) : null)
      : existing[0].printer_group_id;

    await db.execute(
      `UPDATE printers SET
        printer_name = ?,
        ip_address = ?,
        port = ?,
        paper_size = ?,
        is_enabled = ?,
        is_default = ?,
        order_receipt_enabled = ?,
        kitchen_receipt_enabled = ?,
        print_reports = ?,
        store_logo_path = ?,
        addr_line1 = ?,
        addr_line2 = ?,
        addr_line3 = ?,
        addr_line4 = ?,
        phone_number = ?,
        business_name = ?,
        printer_group_id = ?,
        updated_at = NOW()
      WHERE id = ? AND business_id = ?`,
      [
        String(printer_name || '').trim(),
        String(ip_address || '').trim(),
        parseInt(port, 10) || 9100,
        paper_size || 'mm80',
        is_enabled ? 1 : 0,
        isDef,
        order_receipt_enabled ? 1 : 0,
        kitchen_receipt_enabled ? 1 : 0,
        print_reports ? 1 : 0,
        store_logo_path || null,
        addr_line1 || null,
        addr_line2 || null,
        addr_line3 || null,
        addr_line4 || null,
        phone_number || null,
        business_name || '',
        cleanGroupId,
        id,
        businessId,
      ]
    );

    const [updatedRows] = await db.execute(
      `SELECT p.*,
              pg.name AS printer_group_name,
              pg.assignment_type,
              pg.category_ids,
              pg.product_ids
       FROM printers p
       LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
       WHERE p.id = ?`,
      [id]
    );
    return res.status(200).json({
      success: true,
      message: 'LAN printer updated successfully.',
      printer: formatPrinter(updatedRows[0]),
    });
  } catch (error) {
    console.error('updatePrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update LAN printer.',
    });
  }
}

// DELETE /api/printers/:id
async function deletePrinter(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { id } = req.params;

    const [result] = await db.execute(
      'DELETE FROM printers WHERE id = ? AND business_id = ?',
      [id, businessId]
    );

    if (result.affectedRows === 0) {
      // Also try matching by ip or port if id was client-generated
      return res.status(200).json({
        success: true,
        message: 'Printer deleted or not found.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'LAN printer deleted successfully.',
    });
  } catch (error) {
    console.error('deletePrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete LAN printer.',
    });
  }
}

// POST /api/printers/sync
// Batch synchronize all LAN printers for the given business
async function syncPrinters(req, res) {
  try {
    const businessId = await resolveBusinessId(req);
    const { printers = [] } = req.body;

    if (Array.isArray(printers)) {
      for (const p of printers) {
        if (!p || p.connection_type !== 'lan' && p.connectionType !== 'lan') continue;
        const name = p.printer_name || p.printerName;
        const ip = p.ip_address || p.ipAddress;
        const port = parseInt(p.port, 10) || 9100;
        const paperSize = p.paper_size || p.paperSize || 'mm80';
        const isEnabled = (p.is_enabled ?? p.isEnabled) ? 1 : 0;
        const isDefault = (p.is_default ?? p.isDefault) ? 1 : 0;
        const orderReceipt = (p.order_receipt_enabled ?? p.orderReceiptEnabled) ? 1 : 0;
        const kitchenReceipt = (p.kitchen_receipt_enabled ?? p.kitchenReceiptEnabled) ? 1 : 0;
        const storeLogo = p.store_logo_path || p.storeLogoPath || null;
        const a1 = p.addr_line1 || p.addrLine1 || null;
        const a2 = p.addr_line2 || p.addrLine2 || null;
        const a3 = p.addr_line3 || p.addrLine3 || null;
        const a4 = p.addr_line4 || p.addrLine4 || null;
        const phone = p.phone_number || p.phoneNumber || null;
        const bizName = p.business_name || p.businessName || '';
        const rawPg = p.printer_group_id ?? p.printerGroupId;
        const cleanGroupId = (rawPg != null && !isNaN(parseInt(rawPg, 10)) && parseInt(rawPg, 10) > 0)
          ? parseInt(rawPg, 10)
          : null;

        if (!name || !ip) continue;

        await db.execute(
          `INSERT INTO printers (
            business_id, printer_name, connection_type, ip_address, port, paper_size,
            is_enabled, is_default, order_receipt_enabled, kitchen_receipt_enabled,
            store_logo_path, addr_line1, addr_line2, addr_line3, addr_line4, phone_number, business_name, printer_group_id
          ) VALUES (?, ?, 'lan', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON DUPLICATE KEY UPDATE
            printer_name = VALUES(printer_name),
            paper_size = VALUES(paper_size),
            is_enabled = VALUES(is_enabled),
            is_default = VALUES(is_default),
            order_receipt_enabled = VALUES(order_receipt_enabled),
            kitchen_receipt_enabled = VALUES(kitchen_receipt_enabled),
            store_logo_path = VALUES(store_logo_path),
            addr_line1 = VALUES(addr_line1),
            addr_line2 = VALUES(addr_line2),
            addr_line3 = VALUES(addr_line3),
            addr_line4 = VALUES(addr_line4),
            phone_number = VALUES(phone_number),
            business_name = VALUES(business_name),
            printer_group_id = VALUES(printer_group_id),
            updated_at = NOW()`,
          [
            businessId,
            String(name).trim(),
            String(ip).trim(),
            port,
            paperSize,
            isEnabled,
            isDefault,
            orderReceipt,
            kitchenReceipt,
            storeLogo,
            a1,
            a2,
            a3,
            a4,
            phone,
            bizName,
            cleanGroupId,
          ]
        );
      }
    }

    const [rows] = await db.execute(
      `SELECT p.*,
              pg.name AS printer_group_name,
              pg.assignment_type,
              pg.category_ids,
              pg.product_ids
       FROM printers p
       LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
       WHERE p.business_id = ? AND p.connection_type = 'lan'
       ORDER BY p.is_default DESC, p.printer_name ASC`,
      [businessId]
    );

    return res.status(200).json({
      success: true,
      message: 'LAN printers synchronized successfully.',
      business_id: businessId,
      printers: rows.map(formatPrinter),
      count: rows.length,
    });
  } catch (error) {
    console.error('syncPrinters error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to synchronize LAN printers.',
    });
  }
}

module.exports = {
  getPrinters,
  addPrinter,
  updatePrinter,
  deletePrinter,
  syncPrinters,
  resolveBusinessId,
  formatPrinter,
};
