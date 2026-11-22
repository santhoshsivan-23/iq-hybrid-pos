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
function resolveBusinessId(req) {
  if (req.query && req.query.business_id && String(req.query.business_id).trim()) {
    return String(req.query.business_id).trim();
  }
  if (req.headers && req.headers['x-business-id'] && String(req.headers['x-business-id']).trim()) {
    return String(req.headers['x-business-id']).trim();
  }
  if (req.user && req.user.business_id && String(req.user.business_id).trim()) {
    return String(req.user.business_id).trim();
  }
  if (req.body && req.body.business_id && String(req.body.business_id).trim()) {
    return String(req.body.business_id).trim();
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
  return null;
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
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to fetch printers.',
      });
    }

    let query = `SELECT p.*,
                        pg.name AS printer_group_name,
                        pg.assignment_type,
                        pg.category_ids,
                        pg.product_ids
                 FROM printers p
                 LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
                 WHERE p.business_id = ?`;
    const params = [businessId];

    if (req.query && req.query.connection_type && String(req.query.connection_type).trim()) {
      query += ` AND p.connection_type = ?`;
      params.push(String(req.query.connection_type).trim().toLowerCase());
    }

    query += ` ORDER BY p.is_default DESC, p.printer_name ASC`;

    const [rows] = await db.execute(query, params);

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
      message: 'Failed to retrieve printers.',
    });
  }
}

// GET /api/printers/:id
async function getPrinterById(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to fetch printer details.',
      });
    }
    const { id } = req.params;
    const [rows] = await db.execute(
      `SELECT p.*,
              pg.name AS printer_group_name,
              pg.assignment_type,
              pg.category_ids,
              pg.product_ids
       FROM printers p
       LEFT JOIN printer_groups pg ON p.printer_group_id = pg.id
       WHERE p.id = ? AND p.business_id = ?`,
      [id, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer not found or belongs to another business.',
      });
    }

    return res.status(200).json({
      success: true,
      business_id: businessId,
      printer: formatPrinter(rows[0]),
    });
  } catch (error) {
    console.error('getPrinterById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve printer.',
    });
  }
}

// POST /api/printers
async function addPrinter(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to add a printer.',
      });
    }

    const {
      printer_name,
      connection_type = 'lan',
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

    const connType = String(connection_type || 'lan').trim().toLowerCase();
    let cleanIp = String(ip_address || '').trim();
    if (connType === 'lan' || connType === 'wifi') {
      if (!cleanIp) {
        return res.status(400).json({ success: false, message: 'IP address is required for LAN/Wi-Fi printers.' });
      }
    } else {
      if (!cleanIp) {
        cleanIp = connType.toUpperCase();
      }
    }

    const cleanPort = parseInt(port, 10) || 9100;
    const isDef = is_default ? 1 : 0;
    const cleanGroupId = (printer_group_id != null && !isNaN(parseInt(printer_group_id, 10)) && parseInt(printer_group_id, 10) > 0)
      ? parseInt(printer_group_id, 10)
      : null;

    if (cleanGroupId) {
      const [pgRows] = await db.execute(
        'SELECT id FROM printer_groups WHERE id = ? AND business_id = ?',
        [cleanGroupId, businessId]
      );
      if (pgRows.length === 0) {
        return res.status(400).json({
          success: false,
          message: 'The selected printer group does not belong to your business.',
        });
      }
    }

    if (isDef === 1) {
      await db.execute('UPDATE printers SET is_default = 0 WHERE business_id = ?', [businessId]);
    }

    const [result] = await db.execute(
      `INSERT INTO printers (
        business_id, printer_name, connection_type, ip_address, port, paper_size,
        is_enabled, is_default, order_receipt_enabled, kitchen_receipt_enabled, print_reports,
        store_logo_path, addr_line1, addr_line2, addr_line3, addr_line4, phone_number, business_name, printer_group_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON DUPLICATE KEY UPDATE
        printer_name = VALUES(printer_name),
        connection_type = VALUES(connection_type),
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
        connType,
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
       WHERE p.id = ? AND p.business_id = ?`,
      [insertedId, businessId]
    );
    const saved = savedRows.length > 0 ? formatPrinter(savedRows[0]) : null;

    return res.status(201).json({
      success: true,
      message: 'Printer saved successfully.',
      printer: saved,
    });
  } catch (error) {
    console.error('addPrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to save printer.',
    });
  }
}

// PUT /api/printers/:id
async function updatePrinter(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to update a printer.',
      });
    }
    const { id } = req.params;
    const {
      printer_name,
      connection_type = 'lan',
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
      return res.status(404).json({ success: false, message: 'Printer not found or belongs to another business.' });
    }

    if (!printer_name || String(printer_name).trim() === '') {
      return res.status(400).json({ success: false, message: 'Printer name is required.' });
    }

    const connType = String(connection_type || existing[0].connection_type || 'lan').trim().toLowerCase();
    let cleanIp = String(ip_address !== undefined ? ip_address : existing[0].ip_address || '').trim();
    if (connType === 'lan' || connType === 'wifi') {
      if (!cleanIp) {
        return res.status(400).json({ success: false, message: 'IP address is required for LAN/Wi-Fi printers.' });
      }
    } else {
      if (!cleanIp) {
        cleanIp = connType.toUpperCase();
      }
    }

    const cleanPort = parseInt(port, 10) || 9100;
    const isDef = is_default ? 1 : 0;

    // Check IP/port collision within same business if IP or port changed
    if (cleanIp && (cleanIp !== existing[0].ip_address || cleanPort !== existing[0].port)) {
      const [clash] = await db.execute(
        'SELECT id FROM printers WHERE business_id = ? AND ip_address = ? AND port = ? AND id != ?',
        [businessId, cleanIp, cleanPort, id]
      );
      if (clash.length > 0) {
        return res.status(400).json({
          success: false,
          message: `Another printer is already configured with IP "${cleanIp}" on port ${cleanPort}.`,
        });
      }
    }

    if (isDef === 1) {
      await db.execute('UPDATE printers SET is_default = 0 WHERE business_id = ? AND id != ?', [businessId, id]);
    }

    let cleanGroupId = (printer_group_id !== undefined)
      ? (printer_group_id != null && !isNaN(parseInt(printer_group_id, 10)) && parseInt(printer_group_id, 10) > 0 ? parseInt(printer_group_id, 10) : null)
      : existing[0].printer_group_id;

    if (cleanGroupId) {
      const [pgRows] = await db.execute(
        'SELECT id FROM printer_groups WHERE id = ? AND business_id = ?',
        [cleanGroupId, businessId]
      );
      if (pgRows.length === 0) {
        return res.status(400).json({
          success: false,
          message: 'The selected printer group does not belong to your business.',
        });
      }
    }

    await db.execute(
      `UPDATE printers SET
        printer_name = ?,
        connection_type = ?,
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
        connType,
        cleanIp,
        cleanPort,
        paper_size || 'mm80',
        is_enabled ? 1 : 0,
        isDef,
        order_receipt_enabled ? 1 : 0,
        kitchen_receipt_enabled ? 1 : 0,
        print_reports ? 1 : 0,
        store_logo_path !== undefined ? (store_logo_path || null) : existing[0].store_logo_path,
        addr_line1 !== undefined ? (addr_line1 || null) : existing[0].addr_line1,
        addr_line2 !== undefined ? (addr_line2 || null) : existing[0].addr_line2,
        addr_line3 !== undefined ? (addr_line3 || null) : existing[0].addr_line3,
        addr_line4 !== undefined ? (addr_line4 || null) : existing[0].addr_line4,
        phone_number !== undefined ? (phone_number || null) : existing[0].phone_number,
        business_name !== undefined ? (business_name || '') : existing[0].business_name,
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
       WHERE p.id = ? AND p.business_id = ?`,
      [id, businessId]
    );

    return res.status(200).json({
      success: true,
      message: 'Printer updated successfully.',
      printer: formatPrinter(updatedRows[0]),
    });
  } catch (error) {
    console.error('updatePrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update printer.',
    });
  }
}

// DELETE /api/printers/:id
async function deletePrinter(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to delete a printer.',
      });
    }
    const { id } = req.params;

    const [result] = await db.execute(
      'DELETE FROM printers WHERE id = ? AND business_id = ?',
      [id, businessId]
    );

    if (result.affectedRows === 0) {
      return res.status(404).json({
        success: false,
        message: 'Printer not found or belongs to another business.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Printer deleted successfully.',
    });
  } catch (error) {
    console.error('deletePrinter error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete printer.',
    });
  }
}

// POST /api/printers/sync
// Batch synchronize printers for the given business
async function syncPrinters(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({
        success: false,
        message: 'business_id is required to synchronize printers.',
      });
    }
    const { printers = [] } = req.body;

    if (Array.isArray(printers)) {
      for (const p of printers) {
        if (!p) continue;
        const name = p.printer_name || p.printerName;
        const connType = String(p.connection_type || p.connectionType || 'lan').toLowerCase();
        const ip = p.ip_address || p.ipAddress || (connType !== 'lan' ? connType.toUpperCase() : '');
        const port = parseInt(p.port, 10) || 9100;
        const paperSize = p.paper_size || p.paperSize || 'mm80';
        const isEnabled = (p.is_enabled ?? p.isEnabled) ? 1 : 0;
        const isDefault = (p.is_default ?? p.isDefault) ? 1 : 0;
        const orderReceipt = (p.order_receipt_enabled ?? p.orderReceiptEnabled) ? 1 : 0;
        const kitchenReceipt = (p.kitchen_receipt_enabled ?? p.kitchenReceiptEnabled) ? 1 : 0;
        const printReports = (p.print_reports ?? p.printReports) ? 1 : 0;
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
            is_enabled, is_default, order_receipt_enabled, kitchen_receipt_enabled, print_reports,
            store_logo_path, addr_line1, addr_line2, addr_line3, addr_line4, phone_number, business_name, printer_group_id
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON DUPLICATE KEY UPDATE
            printer_name = VALUES(printer_name),
            connection_type = VALUES(connection_type),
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
            String(name).trim(),
            connType,
            String(ip).trim(),
            port,
            paperSize,
            isEnabled,
            isDefault,
            orderReceipt,
            kitchenReceipt,
            printReports,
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
       WHERE p.business_id = ?
       ORDER BY p.is_default DESC, p.printer_name ASC`,
      [businessId]
    );

    return res.status(200).json({
      success: true,
      message: 'Printers synchronized successfully.',
      business_id: businessId,
      printers: rows.map(formatPrinter),
      count: rows.length,
    });
  } catch (error) {
    console.error('syncPrinters error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to synchronize printers.',
    });
  }
}

module.exports = {
  getPrinters,
  getPrinterById,
  addPrinter,
  updatePrinter,
  deletePrinter,
  syncPrinters,
  resolveBusinessId,
  formatPrinter,
};
