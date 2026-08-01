const db = require('../config/db');

// Helper to generate unique order number (e.g. ORD-839201)
async function generateOrderNumber() {
  let unique = false;
  let orderNumber = '';

  while (!unique) {
    const candidate = 'ORD-' + Math.floor(100000 + Math.random() * 900000);
    const [rows] = await db.execute('SELECT id FROM orders WHERE order_number = ?', [candidate]);
    if (rows.length === 0) {
      orderNumber = candidate;
      unique = true;
    }
  }

  return orderNumber;
}

// ── Valid statuses & types ──────────────────────────────────────
const VALID_STATUSES = ['Pending', 'KitchenIn', 'Completed', 'Cancelled', 'Canceled'];
const VALID_TYPES    = ['QuickSale', 'DineIn'];
const VALID_PAYMENTS = ['Cash', 'Credit Card', 'Debit Card', 'UPI', 'Wallet', 'Other'];

// POST /api/orders - Create Order (QuickSale or DineIn)
async function createOrder(req, res) {
  try {
    const {
      business_id    = '100',
      items          = [],
      subtotal       = 0,
      discount_type  = 'none',
      discount_value = 0,
      discount_amount = 0,
      tax_percentage  = 5.0,
      tax_amount      = 0,
      grand_total     = 0,
      order_status    = 'Pending',
      floor_id        = null,
      floor_name      = null,
      table_id        = null,
      table_name      = null,
      order_type      = 'QuickSale',
      customer_name   = null,
      payment_method  = 'Cash',
    } = req.body;

    if (!Array.isArray(items) || items.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Order items cannot be empty.',
      });
    }

    const subtotalVal   = parseFloat(subtotal)        || 0;
    const discountVal   = parseFloat(discount_value)  || 0;
    const discountAmt   = parseFloat(discount_amount) || 0;
    const taxPct        = parseFloat(tax_percentage)  || 0;
    const taxAmt        = parseFloat(tax_amount)      || 0;
    const totalVal      = parseFloat(grand_total)     || 0;

    // Normalize status (accept Canceled -> Cancelled or vice versa)
    let statusVal = 'Pending';
    if (VALID_STATUSES.includes(order_status)) {
      statusVal = (order_status === 'Canceled') ? 'Cancelled' : order_status;
    }

    // Validate type — QuickSale or DineIn
    const typeVal = VALID_TYPES.includes(order_type) ? order_type : 'QuickSale';

    // Customer + payment method surface on the dashboard's Recent Orders table.
    const customerVal = customer_name ? String(customer_name).trim().substring(0, 150) : null;
    const paymentVal  = VALID_PAYMENTS.includes(payment_method) ? payment_method : 'Cash';

    // For QuickSale, floor/table must always be NULL
    const fId   = typeVal === 'DineIn' && floor_id  ? parseInt(floor_id, 10)    : null;
    const fName = typeVal === 'DineIn' && floor_name ? String(floor_name).trim() : null;
    const tId   = typeVal === 'DineIn' && table_id  ? parseInt(table_id, 10)    : null;
    const tName = typeVal === 'DineIn' && table_name ? String(table_name).trim() : null;

    // Check if an active KitchenIn order already exists for this DineIn table
    let orderId = null;
    let finalOrderNum = '';

    if (typeVal === 'DineIn' && tId && statusVal === 'KitchenIn') {
      const [existingOrders] = await db.execute(
        `SELECT id, order_number FROM orders WHERE table_id = ? AND order_type = 'DineIn' AND order_status = 'KitchenIn' ORDER BY created_at DESC LIMIT 1`,
        [tId]
      );
      if (existingOrders.length > 0) {
        orderId = existingOrders[0].id;
        finalOrderNum = existingOrders[0].order_number;

        await db.execute(
          `UPDATE orders SET
            subtotal = ?, discount_type = ?, discount_value = ?, discount_amount = ?,
            tax_percentage = ?, tax_amount = ?, grand_total = ?,
            customer_name = COALESCE(?, customer_name), payment_method = ?
           WHERE id = ?`,
          [subtotalVal, discount_type, discountVal, discountAmt, taxPct, taxAmt, totalVal,
           customerVal, paymentVal, orderId]
        );

        // Clear existing items to insert updated list
        await db.execute('DELETE FROM order_items WHERE order_id = ?', [orderId]);
      }
    }

    if (!orderId) {
      finalOrderNum = await generateOrderNumber();
      const [result] = await db.execute(
        `INSERT INTO orders 
          (order_number, business_id, subtotal, discount_type, discount_value, discount_amount,
           tax_percentage, tax_amount, grand_total, payment_status, order_status,
           floor_id, floor_name, table_id, table_name, order_type,
           customer_name, payment_method)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'Paid', ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          finalOrderNum,
          String(business_id).trim(),
          subtotalVal,
          discount_type,
          discountVal,
          discountAmt,
          taxPct,
          taxAmt,
          totalVal,
          statusVal,
          fId,
          fName,
          tId,
          tName,
          typeVal,
          customerVal,
          paymentVal,
        ]
      );
      orderId = result.insertId;
    }

    // Insert order items
    for (const item of items) {
      const prodId    = item.product_id ? parseInt(item.product_id, 10) : null;
      const prodName  = String(item.product_name || 'Product').trim();
      const qty       = parseInt(item.quantity, 10) || 1;
      const price     = parseFloat(item.price) || 0;
      const itemTotal = price * qty;

      await db.execute(
        `INSERT INTO order_items (order_id, product_id, product_name, quantity, price, total) 
         VALUES (?, ?, ?, ?, ?, ?)`,
        [orderId, prodId, prodName, qty, price, itemTotal]
      );
    }

    return res.status(201).json({
      success:      true,
      message:      'Order placed successfully.',
      order_id:     orderId,
      order_number: finalOrderNum,
      grand_total:  totalVal,
      order_status: statusVal,
      order_type:   typeVal,
      table_name:   tName,
    });
  } catch (error) {
    console.error('createOrder error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/orders - Get Orders List
// Query params: page, limit, status, floor_id, table_id, order_type, start_date, end_date
async function getOrders(req, res) {
  try {
    const {
      page       = 1,
      limit      = 40,
      status     = '',
      floor_id   = '',
      table_id   = '',
      order_type = '',
      start_date = '',
      end_date   = '',
    } = req.query;

    const pageNum  = Math.max(1, parseInt(page, 10)  || 1);
    const limitNum = Math.max(1, parseInt(limit, 10) || 40);
    const offset   = (pageNum - 1) * limitNum;

    let sql      = 'SELECT * FROM orders';
    let countSql = 'SELECT COUNT(*) as total FROM orders';
    const whereClauses = [];
    const params       = [];

    if (status && VALID_STATUSES.includes(status)) {
      const matchStatus = (status === 'Canceled') ? 'Cancelled' : status;
      whereClauses.push('(order_status = ? OR (order_status = "Cancelled" AND ? = "Canceled"))');
      params.push(matchStatus, status);
    }

    if (floor_id && !isNaN(parseInt(floor_id, 10))) {
      whereClauses.push('floor_id = ?');
      params.push(parseInt(floor_id, 10));
    }

    if (table_id && !isNaN(parseInt(table_id, 10))) {
      whereClauses.push('table_id = ?');
      params.push(parseInt(table_id, 10));
    }

    if (order_type && VALID_TYPES.includes(order_type)) {
      whereClauses.push('order_type = ?');
      params.push(order_type);
    }

    if (start_date) {
      whereClauses.push('created_at >= ?');
      params.push(start_date.length === 10 ? `${start_date} 00:00:00` : start_date);
    }

    if (end_date) {
      whereClauses.push('created_at <= ?');
      params.push(end_date.length === 10 ? `${end_date} 23:59:59` : end_date);
    }

    if (whereClauses.length > 0) {
      const whereStr = ' WHERE ' + whereClauses.join(' AND ');
      sql      += whereStr;
      countSql += whereStr;
    }

    sql += ` ORDER BY created_at DESC LIMIT ${limitNum} OFFSET ${offset}`;

    const [orders]   = await db.execute(sql, params);
    const [countRes] = await db.execute(countSql, params);
    const total      = countRes[0].total;

    // Fetch line items for each order
    for (const ord of orders) {
      const [items] = await db.execute(
        'SELECT * FROM order_items WHERE order_id = ?',
        [ord.id]
      );
      ord.items = items;
    }

    return res.status(200).json({
      success: true,
      orders,
      pagination: {
        total,
        page:       pageNum,
        limit:      limitNum,
        totalPages: Math.ceil(total / limitNum) || 1,
      },
    });
  } catch (error) {
    console.error('getOrders error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/orders/stats - Summary Counts for Cards
async function getOrderStats(req, res) {
  try {
    const [allRes] = await db.execute('SELECT COUNT(*) as cnt FROM orders');
    const [compRes] = await db.execute('SELECT COUNT(*) as cnt FROM orders WHERE order_status = "Completed"');
    const [pendRes] = await db.execute('SELECT COUNT(*) as cnt FROM orders WHERE order_status = "Pending"');
    const [cancRes] = await db.execute('SELECT COUNT(*) as cnt FROM orders WHERE order_status IN ("Cancelled", "Canceled")');
    const [kitRes]  = await db.execute('SELECT COUNT(*) as cnt FROM orders WHERE order_status = "KitchenIn"');

    return res.status(200).json({
      success: true,
      stats: {
        all: allRes[0].cnt,
        completed: compRes[0].cnt,
        pending: pendRes[0].cnt,
        cancelled: cancRes[0].cnt,
        kitchen_in: kitRes[0].cnt,
      },
    });
  } catch (error) {
    console.error('getOrderStats error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// DELETE /api/orders/cancelled - Delete all cancelled orders permanently
async function deleteCancelledOrders(req, res) {
  try {
    const [cancOrders] = await db.execute('SELECT id FROM orders WHERE order_status IN ("Cancelled", "Canceled")');
    if (cancOrders.length === 0) {
      return res.status(200).json({
        success: true,
        message: 'No canceled orders to delete.',
        deleted_count: 0,
      });
    }

    const ids = cancOrders.map(o => o.id);
    // Delete line items
    await db.query(`DELETE FROM order_items WHERE order_id IN (?)`, [ids]);
    // Delete orders
    const [delRes] = await db.query(`DELETE FROM orders WHERE id IN (?)`, [ids]);

    return res.status(200).json({
      success: true,
      message: `Permanently deleted ${delRes.affectedRows} canceled orders.`,
      deleted_count: delRes.affectedRows,
    });
  } catch (error) {
    console.error('deleteCancelledOrders error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// PUT /api/orders/:id/status - Update Order Status
async function updateOrderStatus(req, res) {
  try {
    const { id }           = req.params;
    let { order_status }   = req.body;

    if (!order_status || !VALID_STATUSES.includes(order_status)) {
      return res.status(400).json({
        success: false,
        message: `Valid order_status required: ${VALID_STATUSES.join(', ')}.`,
      });
    }

    if (order_status === 'Canceled') order_status = 'Cancelled';

    const [existing] = await db.execute('SELECT id FROM orders WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Order not found.',
      });
    }

    await db.execute('UPDATE orders SET order_status = ? WHERE id = ?', [order_status, id]);

    return res.status(200).json({
      success: true,
      message: `Order status updated to ${order_status}.`,
    });
  } catch (error) {
    console.error('updateOrderStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/orders/:id - Get single order by ID
async function getOrderById(req, res) {
  try {
    const { id } = req.params;
    const [rows] = await db.execute('SELECT * FROM orders WHERE id = ?', [id]);

    if (rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Order not found.' });
    }

    const order = rows[0];
    const [items] = await db.execute('SELECT * FROM order_items WHERE order_id = ?', [id]);
    order.items = items;

    return res.status(200).json({ success: true, order });
  } catch (error) {
    console.error('getOrderById error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

module.exports = {
  createOrder,
  getOrders,
  getOrderStats,
  deleteCancelledOrders,
  getOrderById,
  updateOrderStatus,
};
