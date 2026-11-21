const QRCode = require('qrcode');
const db = require('../config/db');
const socket = require('../socket');

/** Get configured base URL for Smart Ordering */
async function getBaseSmartOrderingUrl() {
  try {
    const [rows] = await db.execute(
      'SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1',
      ['smart_ordering_base_url']
    );
    if (rows.length > 0 && rows[0].setting_value) {
      return rows[0].setting_value.replace(/\/+$/, '');
    }
  } catch (_) {}
  return 'http://localhost:5173';
}

/** Get default Business ID dynamically from registered admin */
async function getDefaultBusinessId() {
  try {
    const [rows] = await db.execute(
      "SELECT business_id FROM users WHERE role = 'Admin' AND business_id IS NOT NULL AND business_id != '' ORDER BY id ASC LIMIT 1"
    );
    if (rows.length > 0 && rows[0].business_id) {
      return String(rows[0].business_id).trim();
    }
  } catch (_) {}
  return '';
}

/** Helper to construct Table QR URL with tableId and businessId */
function buildTableQrUrl(baseUrl, tableId, businessId) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const bizParam = businessId ? `&businessId=${encodeURIComponent(businessId)}` : '';
  return `${cleanBase}/?tableId=${tableId}${bizParam}`;
}

// POST /api/tables - Add Table
async function addTable(req, res) {
  try {
    const {
      floor_id,
      table_name,
      status = 'Available',
      pax = 0,
      shape = 'Square',
      width,
      height,
      position_x,
      position_y,
    } = req.body;

    if (!floor_id || isNaN(parseInt(floor_id, 10))) {
      return res.status(400).json({
        success: false,
        message: 'Valid floor_id is required.',
      });
    }

    if (!table_name || String(table_name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Table name/number is required.',
      });
    }

    let paxCount = 0;
    if (pax !== undefined && pax !== null && String(pax).trim() !== '') {
      const parsedPax = parseInt(pax, 10);
      if (isNaN(parsedPax) || parsedPax < 0) {
        return res.status(400).json({
          success: false,
          message: 'Pax count must be a non-negative number.',
        });
      }
      paxCount = parsedPax;
    }

    const fid = parseInt(floor_id, 10);
    const name = String(table_name).trim();
    const tableStatus = status === 'Reserved' ? 'Reserved' : 'Available';

    // Shape & Dimensions validation
    const allowedShapes = ['Square', 'Rectangle', 'Circle'];
    const tableShape = allowedShapes.includes(shape) ? shape : 'Square';

    const defaultWidth = tableShape === 'Rectangle' ? 140.0 : 100.0;
    const defaultHeight = tableShape === 'Rectangle' ? 90.0 : 100.0;

    const tWidth = width !== undefined && !isNaN(parseFloat(width)) && parseFloat(width) > 0
      ? parseFloat(width)
      : defaultWidth;
    const tHeight = height !== undefined && !isNaN(parseFloat(height)) && parseFloat(height) > 0
      ? parseFloat(height)
      : defaultHeight;
    const posX = position_x !== undefined && !isNaN(parseFloat(position_x))
      ? parseFloat(position_x)
      : 0.0;
    const posY = position_y !== undefined && !isNaN(parseFloat(position_y))
      ? parseFloat(position_y)
      : 0.0;

    // Verify floor exists
    const [floor] = await db.execute('SELECT id FROM floors WHERE id = ?', [fid]);
    if (floor.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Floor not found.',
      });
    }

    const bizId = (req.user && req.user.business_id)
      ? String(req.user.business_id).trim()
      : (req.body?.business_id || req.body?.businessId || req.headers['x-business-id'] || (await getDefaultBusinessId()));

    const [result] = await db.execute(
      `INSERT INTO tables (floor_id, table_name, status, shape, position_x, position_y, width, height, pax, business_id) 
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [fid, name, tableStatus, tableShape, posX, posY, tWidth, tHeight, paxCount, bizId]
    );

    const [newTable] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [result.insertId]
    );

    const baseUrl = await getBaseSmartOrderingUrl();
    const qrTargetUrl = buildTableQrUrl(baseUrl, result.insertId, bizId);
    let qrDataUrl = null;
    try {
      qrDataUrl = await QRCode.toDataURL(qrTargetUrl, {
        width: 320,
        margin: 2,
        color: { dark: '#111827', light: '#FFFFFF' },
      });
    } catch (qrErr) {
      console.error('QR generation error:', qrErr);
    }

    const tableObj = {
      ...newTable[0],
      qr_url: qrTargetUrl,
      qr_data_url: qrDataUrl,
    };

    return res.status(201).json({
      success: true,
      message: 'Table created successfully.',
      table: tableObj,
    });
  } catch (error) {
    console.error('addTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/tables - Get Tables (Filter by floor_id optional)
async function getTables(req, res) {
  try {
    const { floor_id } = req.query;

    let sql = `
      SELECT t.*, f.name AS floor_name,
             (SELECT COUNT(*) FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
             (SELECT o.id FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
             (SELECT o.order_number FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
      FROM tables t 
      JOIN floors f ON t.floor_id = f.id
    `;
    const params = [];

    if (floor_id && !isNaN(parseInt(floor_id, 10))) {
      sql += ' WHERE t.floor_id = ?';
      params.push(parseInt(floor_id, 10));
    }

    sql += ' ORDER BY t.id ASC';

    const [tables] = await db.execute(sql, params);
    const baseUrl = await getBaseSmartOrderingUrl();
    const defaultBiz = await getDefaultBusinessId();

    const formatted = tables.map((t) => {
      const bizId = t.business_id || req.user?.business_id || req.headers['x-business-id'] || req.query?.businessId || req.query?.business_id || defaultBiz;
      return {
        ...t,
        business_id: bizId,
        pax: parseInt(t.pax || 0, 10),
        has_active_order: Boolean(t.has_active_order),
        qr_url: buildTableQrUrl(baseUrl, t.id, bizId),
      };
    });

    return res.status(200).json({
      success: true,
      tables: formatted,
    });
  } catch (error) {
    console.error('getTables error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/tables/:id - Single Table Info (Used by Customer Smart Ordering App to detect table)
async function getTableById(req, res) {
  try {
    const { id } = req.params;
    const tableId = parseInt(id, 10);
    if (isNaN(tableId)) {
      return res.status(400).json({ success: false, message: 'Invalid table ID.' });
    }

    const suppliedBizId = req.query.businessId || req.query.business_id || req.headers['x-business-id'] || null;

    const [rows] = await db.execute(
      `SELECT t.*, f.name AS floor_name,
              (SELECT COUNT(*) FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
              (SELECT o.id FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
              (SELECT o.order_number FROM orders o WHERE o.table_id = t.id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ? LIMIT 1`,
      [tableId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: `Table with ID #${tableId} not found.`,
      });
    }

    const table = rows[0];

    // Validate that the table belongs to the supplied business ID
    if (suppliedBizId && table.business_id && String(table.business_id).trim() !== String(suppliedBizId).trim()) {
      return res.status(403).json({
        success: false,
        message: `Table #${tableId} does not belong to business ${suppliedBizId}.`,
      });
    }

    const effectiveBizId = table.business_id || suppliedBizId || req.user?.business_id || (await getDefaultBusinessId());
    const baseUrl = await getBaseSmartOrderingUrl();
    const qrTargetUrl = buildTableQrUrl(baseUrl, tableId, effectiveBizId);

    return res.status(200).json({
      success: true,
      table: {
        ...table,
        business_id: effectiveBizId,
        pax: parseInt(table.pax || 0, 10),
        has_active_order: Boolean(table.has_active_order),
        qr_url: qrTargetUrl,
      },
    });
  } catch (error) {
    console.error('getTableById error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/tables/:id/qr - Generate & Return QR code image data
async function getTableQR(req, res) {
  try {
    const { id } = req.params;
    const tableId = parseInt(id, 10);
    if (isNaN(tableId)) {
      return res.status(400).json({ success: false, message: 'Invalid table ID.' });
    }

    const suppliedBizId = req.query.businessId || req.query.business_id || req.headers['x-business-id'] || req.user?.business_id || null;

    const [rows] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ? LIMIT 1`,
      [tableId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: `Table with ID #${tableId} not found.`,
      });
    }

    const table = rows[0];

    // Validate that the table belongs to the supplied business ID
    if (suppliedBizId && table.business_id && String(table.business_id).trim() !== String(suppliedBizId).trim()) {
      return res.status(403).json({
        success: false,
        message: `Table #${tableId} does not belong to business ${suppliedBizId}.`,
      });
    }

    const effectiveBizId = table.business_id || suppliedBizId || req.user?.business_id || (await getDefaultBusinessId());
    const baseUrl = await getBaseSmartOrderingUrl();
    const qrTargetUrl = buildTableQrUrl(baseUrl, table.id, effectiveBizId);

    const qrDataUrl = await QRCode.toDataURL(qrTargetUrl, {
      width: 400,
      margin: 2,
      color: { dark: '#111827', light: '#FFFFFF' },
    });

    const qrSvg = await QRCode.toString(qrTargetUrl, {
      type: 'svg',
      margin: 2,
      color: { dark: '#111827', light: '#FFFFFF' },
    });

    return res.status(200).json({
      success: true,
      table_id: table.id,
      table_name: table.table_name,
      floor_name: table.floor_name,
      business_id: effectiveBizId,
      qr_url: qrTargetUrl,
      qr_data_url: qrDataUrl,
      qr_svg: qrSvg,
    });
  } catch (error) {
    console.error('getTableQR error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate table QR code.',
    });
  }
}

// PUT /api/tables/:id - Edit Table details
async function updateTable(req, res) {
  try {
    const { id } = req.params;
    const { floor_id, table_name, shape, width, height, position_x, position_y, pax } = req.body;

    if (!table_name || String(table_name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Table name/number is required.',
      });
    }

    const name = String(table_name).trim();

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    const updateFields = ['table_name = ?'];
    const updateParams = [name];

    if (pax !== undefined && pax !== null && String(pax).trim() !== '') {
      const parsedPax = parseInt(pax, 10);
      if (isNaN(parsedPax) || parsedPax < 0) {
        return res.status(400).json({
          success: false,
          message: 'Pax count must be a non-negative number.',
        });
      }
      updateFields.push('pax = ?');
      updateParams.push(parsedPax);
    }

    if (floor_id) {
      const fid = parseInt(floor_id, 10);
      if (isNaN(fid)) {
        return res.status(400).json({
          success: false,
          message: 'Valid floor_id is required.',
        });
      }
      const [floor] = await db.execute('SELECT id FROM floors WHERE id = ?', [fid]);
      if (floor.length === 0) {
        return res.status(404).json({
          success: false,
          message: 'Floor not found.',
        });
      }
      updateFields.push('floor_id = ?');
      updateParams.push(fid);
    }

    const allowedShapes = ['Square', 'Rectangle', 'Circle'];
    if (shape && allowedShapes.includes(shape)) {
      updateFields.push('shape = ?');
      updateParams.push(shape);
    }

    if (width !== undefined && !isNaN(parseFloat(width)) && parseFloat(width) > 0) {
      updateFields.push('width = ?');
      updateParams.push(parseFloat(width));
    }

    if (height !== undefined && !isNaN(parseFloat(height)) && parseFloat(height) > 0) {
      updateFields.push('height = ?');
      updateParams.push(parseFloat(height));
    }

    if (position_x !== undefined && !isNaN(parseFloat(position_x))) {
      updateFields.push('position_x = ?');
      updateParams.push(parseFloat(position_x));
    }

    if (position_y !== undefined && !isNaN(parseFloat(position_y))) {
      updateFields.push('position_y = ?');
      updateParams.push(parseFloat(position_y));
    }

    updateParams.push(id);
    await db.execute(`UPDATE tables SET ${updateFields.join(', ')} WHERE id = ?`, updateParams);

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [id]
    );

    const baseUrl = await getBaseSmartOrderingUrl();
    const effectiveBizId = updated[0].business_id || req.user?.business_id || (await getDefaultBusinessId());
    const qrTargetUrl = buildTableQrUrl(baseUrl, id, effectiveBizId);

    return res.status(200).json({
      success: true,
      message: 'Table updated successfully.',
      table: {
        ...updated[0],
        business_id: effectiveBizId,
        pax: parseInt(updated[0].pax || 0, 10),
        qr_url: qrTargetUrl,
      },
    });
  } catch (error) {
    console.error('updateTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// PUT /api/tables/:id/status - Toggle/Set Table Status ('Available' | 'Reserved')
async function updateTableStatus(req, res) {
  try {
    const { id } = req.params;
    const { status } = req.body;

    if (!status || !['Available', 'Reserved'].includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Valid status (Available or Reserved) is required.',
      });
    }

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    await db.execute('UPDATE tables SET status = ? WHERE id = ?', [status, id]);

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [id]
    );

    try {
      socket.emitToBusiness(null, 'table.updated', updated[0]);
      socket.emitToTable(id, 'table.updated', updated[0]);
    } catch (_) {}

    return res.status(200).json({
      success: true,
      message: `Table status updated to ${status}.`,
      table: updated[0],
    });
  } catch (error) {
    console.error('updateTableStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// DELETE /api/tables/:id - Delete Table
async function deleteTable(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    await db.execute('DELETE FROM tables WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Table deleted successfully.',
    });
  } catch (error) {
    console.error('deleteTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  addTable,
  getTables,
  getTableById,
  getTableQR,
  updateTable,
  updateTableStatus,
  deleteTable,
};

