const QRCode = require('qrcode');
const db = require('../config/db');
const socket = require('../socket');
const {
  createDynamicQrToken,
  buildDynamicTableQrUrl,
} = require('../services/dynamicQrService');
const { getBusinessQrOrderType } = require('../utils/qrOrderTypeHelper');

/** Get configured base URL for Smart Ordering */
async function getBaseSmartOrderingUrl(businessId) {
  try {
    const [rows] = await db.execute(
      'SELECT setting_value FROM settings WHERE setting_key = ? AND business_id = ? LIMIT 1',
      ['smart_ordering_base_url', businessId]
    );
    if (rows.length > 0 && rows[0].setting_value) {
      return rows[0].setting_value.replace(/\/+$/, '');
    }
  } catch (_) { }
  return 'http://localhost:5173';
}

/** Helper to construct Table QR URL with tableId and business_id */
function buildTableQrUrl(baseUrl, tableId, businessId) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const bizParam = businessId ? `&business_id=${encodeURIComponent(businessId)}` : '';
  return `${cleanBase}/?tableId=${tableId}${bizParam}`;
}

// POST /api/tables - Add Table
async function addTable(req, res) {
  try {
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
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

    // Verify floor exists for this business
    const [floor] = await db.execute(
      'SELECT id FROM floors WHERE id = ? AND business_id = ?',
      [fid, businessId]
    );
    if (floor.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Floor not found for this business.',
      });
    }

    const [result] = await db.execute(
      `INSERT INTO tables (floor_id, table_name, status, shape, position_x, position_y, width, height, pax, business_id) 
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [fid, name, tableStatus, tableShape, posX, posY, tWidth, tHeight, paxCount, businessId]
    );

    const [newTable] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ?`,
      [result.insertId, businessId]
    );

    const baseUrl = await getBaseSmartOrderingUrl(businessId);
    const qrTargetUrl = buildTableQrUrl(baseUrl, result.insertId, businessId);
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

// GET /api/tables - Get Tables (Filter by business_id and optional floor_id)
async function getTables(req, res) {
  try {
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { floor_id } = req.query;

    let sql = `
      SELECT t.*, f.name AS floor_name,
             (SELECT COUNT(*) FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
             (SELECT o.id FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
             (SELECT o.order_number FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
      FROM tables t 
      JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
      WHERE t.business_id = ?
    `;
    const params = [businessId];

    if (floor_id && !isNaN(parseInt(floor_id, 10))) {
      sql += ' AND t.floor_id = ?';
      params.push(parseInt(floor_id, 10));
    }

    sql += ' ORDER BY t.id ASC';

    const [tables] = await db.execute(sql, params);
    const [baseUrl, qrOrderType] = await Promise.all([
      getBaseSmartOrderingUrl(businessId),
      getBusinessQrOrderType(businessId),
    ]);

    const formatted = tables.map((t) => ({
      ...t,
      business_id: businessId,
      pax: parseInt(t.pax || 0, 10),
      has_active_order: Boolean(t.has_active_order),
      qr_url: buildTableQrUrl(baseUrl, t.id, businessId),
    }));

    return res.status(200).json({
      success: true,
      business_id: businessId,
      order_type: qrOrderType,
      qr_order_type: qrOrderType,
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

// GET /api/tables/:id - Single Table Info
async function getTableById(req, res) {
  try {
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { id } = req.params;
    const tableId = parseInt(id, 10);
    if (isNaN(tableId)) {
      return res.status(400).json({ success: false, message: 'Invalid table ID.' });
    }

    const [rows] = await db.execute(
      `SELECT t.*, f.name AS floor_name,
              (SELECT COUNT(*) FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn')) > 0 AS has_active_order,
              (SELECT o.id FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_id,
              (SELECT o.order_number FROM transactions o WHERE o.table_id = t.id AND o.business_id = t.business_id AND o.order_type = 'DineIn' AND o.order_status IN ('Pending', 'KitchenIn') ORDER BY o.id DESC LIMIT 1) AS active_order_number
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ? LIMIT 1`,
      [tableId, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: `Table #${tableId} not found for this business.`,
      });
    }

    const table = rows[0];
    const baseUrl = await getBaseSmartOrderingUrl(businessId);
    const qrTargetUrl = buildTableQrUrl(baseUrl, tableId, businessId);

    return res.status(200).json({
      success: true,
      table: {
        ...table,
        business_id: businessId,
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
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { id } = req.params;
    const tableId = parseInt(id, 10);
    if (isNaN(tableId)) {
      return res.status(400).json({ success: false, message: 'Invalid table ID.' });
    }

    const [rows] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ? LIMIT 1`,
      [tableId, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: `Table #${tableId} not found for this business.`,
      });
    }

    const table = rows[0];
    const baseUrl = await getBaseSmartOrderingUrl(businessId);
    const qrTargetUrl = buildTableQrUrl(baseUrl, table.id, businessId);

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
      business_id: businessId,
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

// POST /api/tables/:id/dynamic-qr - Generate single-session Dynamic QR token & URL for Dine-In Cart
async function createDynamicTableQR(req, res) {
  try {
    const businessId = String(
      req.businessId ||
      req.query.business_id ||
      req.body?.business_id ||
      req.headers['x-business-id'] ||
      ''
    ).trim();
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }

    const { id } = req.params;
    const tableId = parseInt(id, 10);
    if (isNaN(tableId) || tableId <= 0) {
      return res.status(400).json({ success: false, message: 'Invalid table ID.' });
    }

    const [rows] = await db.execute(
      `SELECT t.*, f.name AS floor_name
       FROM tables t
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ? LIMIT 1`,
      [tableId, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: `Table #${tableId} not found for this business.`,
      });
    }

    const table = rows[0];
    const requestedOrderId = req.body?.order_id != null ? parseInt(req.body.order_id, 10) : null;

    const tokenRecord = await createDynamicQrToken({
      businessId,
      tableId: table.id,
      orderId: Number.isFinite(requestedOrderId) ? requestedOrderId : null,
    });

    let baseUrl = await getBaseSmartOrderingUrl(businessId);
    const bodyBaseUrl = typeof req.body?.base_url === 'string' ? req.body.base_url.trim().replace(/\/+$/, '') : '';
    if ((!baseUrl || baseUrl === 'http://localhost:5173') && /^https?:\/\//i.test(bodyBaseUrl)) {
      baseUrl = bodyBaseUrl;
    }

    const qrTargetUrl = buildDynamicTableQrUrl(baseUrl, table.id, businessId, tokenRecord.token);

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

    return res.status(201).json({
      success: true,
      is_dynamic: true,
      token: tokenRecord.token,
      table_id: table.id,
      table_name: table.table_name,
      floor_name: table.floor_name,
      business_id: businessId,
      order_id: tokenRecord.order_id,
      qr_url: qrTargetUrl,
      qr_data_url: qrDataUrl,
      qr_svg: qrSvg,
    });
  } catch (error) {
    console.error('createDynamicTableQR error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate dynamic table QR code.',
    });
  }
}

// PUT /api/tables/:id - Edit Table details
async function updateTable(req, res) {
  try {
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { id } = req.params;
    const { floor_id, table_name, shape, width, height, position_x, position_y, pax } = req.body;

    if (!table_name || String(table_name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Table name/number is required.',
      });
    }

    const name = String(table_name).trim();

    const [existing] = await db.execute(
      'SELECT id FROM tables WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found for this business.',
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
      const [floor] = await db.execute(
        'SELECT id FROM floors WHERE id = ? AND business_id = ?',
        [fid, businessId]
      );
      if (floor.length === 0) {
        return res.status(404).json({
          success: false,
          message: 'Floor not found for this business.',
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

    updateParams.push(id, businessId);
    await db.execute(`UPDATE tables SET ${updateFields.join(', ')} WHERE id = ? AND business_id = ?`, updateParams);

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ?`,
      [id, businessId]
    );

    const baseUrl = await getBaseSmartOrderingUrl(businessId);
    const qrTargetUrl = buildTableQrUrl(baseUrl, id, businessId);

    return res.status(200).json({
      success: true,
      message: 'Table updated successfully.',
      table: {
        ...updated[0],
        business_id: businessId,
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
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { id } = req.params;
    const { status } = req.body;

    if (!status || !['Available', 'Reserved'].includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Valid status (Available or Reserved) is required.',
      });
    }

    const [existing] = await db.execute(
      'SELECT id FROM tables WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found for this business.',
      });
    }

    await db.execute(
      'UPDATE tables SET status = ? WHERE id = ? AND business_id = ?',
      [status, id, businessId]
    );

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id AND f.business_id = t.business_id
       WHERE t.id = ? AND t.business_id = ?`,
      [id, businessId]
    );

    try {
      const tablePayload = updated[0] && updated[0].business_id
        ? updated[0]
        : { ...updated[0], business_id: businessId };
      socket.emitToBusiness(businessId, 'table.updated', tablePayload);
      socket.emitToTable(id, 'table.updated', tablePayload, businessId);
    } catch (_) { }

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
    const businessId = req.businessId || req.query.business_id || req.body?.business_id || req.headers['x-business-id'];
    const { id } = req.params;

    const [existing] = await db.execute(
      'SELECT id FROM tables WHERE id = ? AND business_id = ?',
      [id, businessId]
    );
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found for this business.',
      });
    }

    await db.execute('DELETE FROM tables WHERE id = ? AND business_id = ?', [id, businessId]);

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
  createDynamicTableQR,
  updateTable,
  updateTableStatus,
  deleteTable,
};
