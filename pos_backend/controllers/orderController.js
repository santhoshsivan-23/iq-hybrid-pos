const db = require('../config/db');
const { emitToBusiness } = require('../socket');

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
// Mirrors terminals.terminal_type. Whitelisted rather than interpolated so the
// filter cannot be used to smuggle SQL through the query string.
const VALID_TERMINAL_TYPES = ['Primary', 'Sub'];

/**
 * Resolve the terminal an order claims to come from.
 *
 * The name and type are read from the `terminals` table rather than trusted
 * from the request, so a client cannot label its order as coming from some
 * other station. A terminal belonging to another business resolves to null —
 * the order still saves, it just carries no terminal attribution.
 */
async function resolveTerminal(terminalId, businessId) {
  if (!terminalId) return null;

  const [rows] = await db.execute(
    'SELECT id, terminal_name, terminal_type FROM terminals WHERE id = ? AND business_id = ?',
    [parseInt(terminalId, 10), String(businessId).trim()]
  );

  return rows[0] || null;
}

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
      terminal_id     = null,
    } = req.body;

    if (!Array.isArray(items) || items.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Order items cannot be empty.',
      });
    }

    // The tenant this order belongs to, taken from the session in preference to
    // the body.
    //
    // `business_id` is a random 3-digit key assigned at registration, but every
    // client sends a hardcoded '100'. For any business that is not literally
    // 100 that one wrong value broke real-time sync in two separate places, and
    // both failed silently:
    //
    //   • resolveTerminal looks the terminal up by (id, business_id), so it
    //     matched nothing and the order was written with no terminal_id, name
    //     or type. The Kitchen In (T) board filters on terminal_type = 'Sub',
    //     so a Quick Sale rung on a handheld never appeared on it at all.
    //   • The broadcast below went to room `business:100` while every terminal
    //     had joined the room for its real business_id, so no terminal ever
    //     received `order.created` — nothing refreshed, no kitchen ticket
    //     auto-printed, and the only way to see the order was a manual reload.
    //
    // Reads are unaffected: getOrders does not scope by business, which is why
    // a manual refresh always did find the order and hid this until now.
    //
    // The body is still honoured for the anonymous callers these routes have
    // always accepted, which have no session to read.
    const businessId = req.user && req.user.business_id
      ? String(req.user.business_id).trim()
      : String(business_id).trim();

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

    // Who placed this, and from where. `req.user` is set by attachUser when the
    // client sent a token; both stay null for the older unauthenticated callers.
    const terminal = await resolveTerminal(terminal_id, businessId);
    const termId   = terminal ? terminal.id : null;
    const termName = terminal ? terminal.terminal_name : null;
    const termType = terminal ? terminal.terminal_type : null;
    const userId   = req.user ? req.user.id : null;
    const userName = req.user ? req.user.username : null;

    // Check if an active KitchenIn order already exists for this DineIn table
    let orderId = null;
    let finalOrderNum = '';
    // Set when this call folds into a table's already-open order, which decides
    // whether the broadcast below is order.created or order.updated.
    let existingOrderId = null;

    if (typeVal === 'DineIn' && tId && statusVal === 'KitchenIn') {
      const [existingOrders] = await db.execute(
        `SELECT id, order_number FROM orders WHERE table_id = ? AND order_type = 'DineIn' AND order_status = 'KitchenIn' ORDER BY created_at DESC LIMIT 1`,
        [tId]
      );
      if (existingOrders.length > 0) {
        orderId = existingOrders[0].id;
        existingOrderId = orderId;
        finalOrderNum = existingOrders[0].order_number;

        // A dine-in table's running order can be added to from any terminal, so
        // the attribution columns use COALESCE: whichever terminal opened the
        // order keeps the credit, and a later write only fills them in when
        // they were never set (an order from before terminals existed).
        await db.execute(
          `UPDATE orders SET
            subtotal = ?, discount_type = ?, discount_value = ?, discount_amount = ?,
            tax_percentage = ?, tax_amount = ?, grand_total = ?,
            customer_name = COALESCE(?, customer_name), payment_method = ?,
            terminal_id = COALESCE(terminal_id, ?), terminal_name = COALESCE(terminal_name, ?),
            terminal_type = COALESCE(terminal_type, ?),
            user_id = COALESCE(user_id, ?), username = COALESCE(username, ?)
           WHERE id = ?`,
          [subtotalVal, discount_type, discountVal, discountAmt, taxPct, taxAmt, totalVal,
           customerVal, paymentVal,
           termId, termName, termType, userId, userName,
           orderId]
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
           customer_name, payment_method,
           terminal_id, terminal_name, terminal_type, user_id, username)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'Paid', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          finalOrderNum,
          businessId,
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
          termId,
          termName,
          termType,
          userId,
          userName,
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

    // Seat the table here rather than leaving it to the client.
    //
    // Every client used to do this itself with a follow-up PUT, which raced the
    // broadcast below: a terminal refetching the floor plan on `order.created`
    // read the table before the placing client had marked it, and the table
    // stayed green on the counter while the kitchen was already cooking for it.
    // Writing it before the broadcast makes the event's arrival a guarantee
    // that the floor plan is worth rereading. The redundant client PUTs remain
    // harmless — they set the same value.
    if (typeVal === 'DineIn' && tId && statusVal === 'KitchenIn') {
      try {
        await db.execute(
          "UPDATE tables SET status = 'Reserved' WHERE id = ?",
          [tId]
        );
      } catch (tableError) {
        // A table that could not be seated must not fail the order — the food
        // still has to be cooked. The floor plan self-corrects on next refresh.
        console.error('table reserve failed:', tableError.message);
      }
    }

    // Broadcast only after the order and all its items are committed, so a
    // Primary terminal that reacts by refetching cannot arrive before the row
    // it is coming to read. Delivery is best-effort: a failure here must not
    // turn a saved order into an error for the terminal that placed it.
    const isUpdate = !!existingOrderId;
    try {
      emitToBusiness(businessId, isUpdate ? 'order.updated' : 'order.created', {
        order_id:      orderId,
        order_number:  finalOrderNum,
        business_id:   businessId,
        terminal_id:   termId,
        terminal_name: termName,
        terminal_type: termType,
        user_id:       userId,
        username:      userName,
        order_type:    typeVal,
        order_status:  statusVal,
        table_id:      tId,
        table_name:    tName,
        customer_name: customerVal,
        item_count:    items.length,
        grand_total:   totalVal,
        timestamp:     new Date().toISOString(),
      });
    } catch (emitError) {
      console.error('order broadcast failed:', emitError.message);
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
      terminal_id:   termId,
      terminal_name: termName,
      terminal_type: termType,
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
      terminal_type = '',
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

    // Which station rang the order. Kitchen In (T) uses this to show only the
    // Quick Sales that came from a handheld, so they stay separate from the
    // ones the Primary terminal rang and completes at its own counter.
    if (terminal_type && VALID_TERMINAL_TYPES.includes(terminal_type)) {
      whereClauses.push('terminal_type = ?');
      params.push(terminal_type);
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

// POST /api/orders/:id/kitchen-print - Claim the right to print the kitchen copy
//
// The one guard against duplicate kitchen tickets. An order can reach a printer
// from four directions — auto-printed when it arrives from a sub terminal,
// "Kitchen In" on the Dine-In screen, "Kitchen In" on a kitchen board, or
// Complete pressed without any of the above — and the kitchen must end up with
// exactly one copy however many of those fire.
//
// The check and the stamp are a single conditional UPDATE rather than a SELECT
// followed by an UPDATE: two terminals reacting to the same broadcast run this
// concurrently, and a read-then-write would let both see NULL and both print.
// `affectedRows` is how the winner is told it won — MySQL reports 1 only for
// the statement that actually moved the row from NULL.
//
// Responds 200 either way. Losing the race is the system working, not an error.
async function claimKitchenPrint(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM orders WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Order not found.' });
    }

    const [result] = await db.execute(
      'UPDATE orders SET kitchen_printed_at = NOW() WHERE id = ? AND kitchen_printed_at IS NULL',
      [id]
    );

    const claimed = result.affectedRows > 0;
    return res.status(200).json({
      success: true,
      claimed,
      message: claimed
        ? 'Kitchen print claimed.'
        : 'Kitchen copy has already been printed for this order.',
    });
  } catch (error) {
    console.error('claimKitchenPrint error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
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
  claimKitchenPrint,
};
