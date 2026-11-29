/**
 * Kitchen Ticket Controller
 *
 * Manages the kitchen-display lifecycle for orders:
 *   KitchenIn → Ready → Closed
 *
 * This lifecycle is ENTIRELY separate from POS order_status
 * (Pending / KitchenIn / Completed / Cancelled). These functions
 * never write to orders.order_status, payment_status, or table
 * status — those remain the POS cashier's responsibility.
 */

const db = require('../config/db');
const { emitToBusiness, emitToTable } = require('../socket');
const { attachOrderItemModifiersAndCombos } = require('../utils/modifierHelper');

// ── Helpers ────────────────────────────────────────────────────

function safeStr(v) {
  return v != null ? String(v).trim() : null;
}

function safeInt(v) {
  const n = parseInt(v, 10);
  return isNaN(n) ? null : n;
}

// ── Internal: create a ticket after order insert ───────────────

/**
 * Called from orderController.createOrder after a successful
 * INSERT (or UPDATE for existing DineIn tables).
 *
 * Creates or reopens a kitchen_tickets row and broadcasts
 * `kitchen_ticket_created` / `kitchen_ticket_updated` to all terminals.
 *
 * If a ticket already exists for this order (e.g. table adds new items):
 * - Reopens ticket to 'KitchenIn' (Preparing)
 * - Updates items to the newly submitted items only
 *
 * @param {number}       orderId
 * @param {string}       orderNumber
 * @param {string}       orderType       'DineIn' | 'QuickSale'
 * @param {string}       businessId
 * @param {number|null}  tableId
 * @param {string|null}  tableName
 * @param {string|null}  customerName
 * @param {Array|null}   items           Submitted items for this ticket
 */
async function createTicketForOrder({
  orderId,
  orderNumber,
  orderType,
  businessId,
  tableId = null,
  tableName = null,
  customerName = null,
  items = [],
}) {
  try {
    // Always use the complete accumulated item list for the order so the
    // Kitchen In Mode screen displays all dishes ordered across all rounds.
    let fullItems = items || [];
    if (orderId) {
      try {
        const [orderItemRows] = await db.execute(
          `SELECT id, product_id, product_name, quantity, price, total,
                  product_type, base_price, modifiers_total, combo_items_json
             FROM order_items
            WHERE order_id = ?
            ORDER BY id ASC`,
          [orderId]
        );
        if (orderItemRows && orderItemRows.length > 0) {
          await attachOrderItemModifiersAndCombos(db, orderItemRows);
          fullItems = orderItemRows.map((row) => {
            const copy = { ...row };
            delete copy.combo_items_json;
            return copy;
          });
        } else if (orderItemRows && orderItemRows.length === 0 && (!items || items.length === 0)) {
          fullItems = [];
        }
      } catch (dbErr) {
        console.warn('createTicketForOrder fetch order_items warning:', dbErr.message);
      }
    }

    // Check if a ticket already exists for this order
    const [existing] = await db.execute(
      'SELECT id, kitchen_ticket_status FROM kitchen_tickets WHERE order_id = ?',
      [orderId]
    );

    // If all items have been removed/voided from the order, close the kitchen ticket and remove it from KDS
    if (!fullItems || fullItems.length === 0) {
      if (existing.length > 0) {
        const ticketId = existing[0].id;
        await db.execute(
          "UPDATE kitchen_tickets SET kitchen_ticket_status = 'Closed', items = '[]', updated_at = NOW() WHERE id = ?",
          [ticketId]
        );
        const closedPayload = {
          ticket_id: ticketId,
          order_id: orderId,
          order_number: orderNumber,
          order_type: orderType,
          business_id: businessId,
          table_id: tableId,
          table_name: tableName,
          customer_name: customerName,
          kitchen_ticket_status: 'Closed',
          is_voided: true,
        };
        emitToBusiness(businessId, 'kitchen_ticket_closed', closedPayload);
        if (tableId) {
          emitToTable(tableId, 'kitchen_ticket_closed', closedPayload);
        }
      }
      return;
    }

    const itemsJson = JSON.stringify(fullItems || []);

    let ticketId = null;

    if (existing.length > 0) {
      ticketId = existing[0].id;
      await db.execute(
        `UPDATE kitchen_tickets
           SET kitchen_ticket_status = 'KitchenIn',
               items = ?,
               order_number = ?,
               order_type = ?,
               table_id = ?,
               table_name = ?,
               customer_name = ?,
               updated_at = NOW()
         WHERE id = ?`,
        [
          itemsJson,
          safeStr(orderNumber),
          orderType,
          tableId ? safeInt(tableId) : null,
          tableName ? safeStr(tableName) : null,
          customerName ? safeStr(customerName) : null,
          ticketId,
        ]
      );

      // Clean up any extra duplicate tickets for this order if any exist
      if (existing.length > 1) {
        await db.execute('DELETE FROM kitchen_tickets WHERE order_id = ? AND id != ?', [orderId, ticketId]);
      }
    } else {
      const [result] = await db.execute(
        `INSERT INTO kitchen_tickets
           (order_id, order_number, order_type, business_id,
            table_id, table_name, customer_name,
            kitchen_ticket_status, items)
         VALUES (?, ?, ?, ?, ?, ?, ?, 'KitchenIn', ?)`,
        [
          orderId,
          safeStr(orderNumber),
          orderType,
          safeStr(businessId),
          tableId ? safeInt(tableId) : null,
          tableName ? safeStr(tableName) : null,
          customerName ? safeStr(customerName) : null,
          itemsJson,
        ]
      );
      ticketId = result.insertId;
    }

    const payload = {
      ticket_id: ticketId,
      order_id: orderId,
      order_number: orderNumber,
      order_type: orderType,
      business_id: businessId,
      table_id: tableId,
      table_name: tableName,
      customer_name: customerName,
      kitchen_ticket_status: 'KitchenIn',
      items: fullItems || [],
    };

    emitToBusiness(businessId, 'kitchen_ticket_created', payload);
    emitToBusiness(businessId, 'kitchen_ticket_updated', payload);
    if (tableId) {
      emitToTable(tableId, 'kitchen_ticket_updated', payload);
    }
  } catch (err) {
    console.error('createTicketForOrder failed (non-fatal):', err.message);
  }
}

// ── GET /api/kitchen-tickets ───────────────────────────────────

/**
 * Returns all kitchen tickets that are NOT Closed, joined with
 * their order's items list.
 *
 * Query params:
 *   status     – 'KitchenIn' | 'Ready' (omit for both)
 *   order_type – 'DineIn' | 'QuickSale' (omit for both)
 */
async function getKitchenTickets(req, res) {
  try {
    const businessId = req.businessId || (req.user && req.user.business_id) || req.query.business_id || req.body?.business_id;
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }

    const { status = '', order_type = '' } = req.query;

    const VALID_TICKET_STATUSES = ['KitchenIn', 'Ready', 'Closed'];
    const VALID_TYPES = ['DineIn', 'QuickSale'];

    const where = [
      'kt.business_id = ?',
      'kt.kitchen_ticket_status <> \'Closed\'',
      'o.order_status NOT IN (\'Cancelled\', \'Canceled\')',
    ];
    const params = [businessId];

    if (status && VALID_TICKET_STATUSES.includes(status)) {
      where.push('kt.kitchen_ticket_status = ?');
      params.push(status);
    }

    if (order_type && VALID_TYPES.includes(order_type)) {
      where.push('kt.order_type = ?');
      params.push(order_type);
    }

    const whereStr = where.length ? ' WHERE ' + where.join(' AND ') : '';

    // Fetch tickets joined with order grand_total for the card footer
    const queryParams = [businessId, businessId, ...params];
    const [tickets] = await db.execute(
      `SELECT
         kt.id                    AS ticket_id,
         kt.order_id,
         COALESCE(NULLIF(kt.order_number, ''), o.order_number, 'ORD-0000') AS order_number,
         COALESCE(NULLIF(kt.order_type, ''), o.order_type, 'QuickSale')     AS order_type,
         kt.business_id,
         COALESCE(kt.table_id, o.table_id)                                  AS table_id,
         COALESCE(NULLIF(kt.table_name, ''), o.table_name)                  AS table_name,
         COALESCE(NULLIF(kt.customer_name, ''), c.name)                    AS customer_name,
         kt.kitchen_ticket_status,
         kt.items                 AS ticket_items,
         kt.created_at,
         kt.updated_at,
         o.grand_total,
         o.subtotal,
         o.terminal_name,
         o.order_status           AS pos_order_status
       FROM kitchen_tickets kt
       JOIN (
         SELECT id, order_number, order_type, table_id, table_name, customer_id,
                grand_total, subtotal, terminal_name, order_status
           FROM orders
          WHERE business_id = ?
         UNION ALL
         SELECT t.id, t.order_number, t.order_type, t.table_id, t.table_name, t.customer_id,
                t.grand_total, t.subtotal, t.terminal_name, t.order_status
           FROM transactions t
          WHERE t.business_id = ?
            AND NOT EXISTS (SELECT 1 FROM orders eo WHERE eo.id = t.id)
       ) o ON o.id = kt.order_id
       LEFT JOIN customers c ON c.id = o.customer_id
       ${whereStr}
       ORDER BY kt.created_at ASC`,
      queryParams
    );

    // Attach items to each ticket
    for (const ticket of tickets) {
      let itemsList = [];
      if (ticket.ticket_items) {
        try {
          itemsList = typeof ticket.ticket_items === 'string'
            ? JSON.parse(ticket.ticket_items)
            : ticket.ticket_items;
        } catch (_) {
          itemsList = [];
        }
      }
      if (!Array.isArray(itemsList) || itemsList.length === 0) {
        const [orderItems] = await db.execute(
          'SELECT * FROM order_items WHERE order_id = ? ORDER BY id ASC',
          [ticket.order_id]
        );
        itemsList = orderItems;
      }
      if (Array.isArray(itemsList) && itemsList.length > 0) {
        await attachOrderItemModifiersAndCombos(db, itemsList);
      }
      ticket.items = itemsList;
    }

    // ── Attach void_items from kitchen_print_batches ──────────
    const orderIds = tickets.map((t) => t.order_id).filter(Boolean);
    if (orderIds.length > 0) {
      const [batches] = await db.query(
        `SELECT order_id, payload FROM kitchen_print_batches WHERE order_id IN (?) AND status = 'Printed' ORDER BY id ASC`,
        [orderIds]
      );

      const voidByOrder = new Map();
      for (const batch of batches) {
        try {
          const parsed = typeof batch.payload === 'string' ? JSON.parse(batch.payload) : batch.payload;
          if (parsed && Array.isArray(parsed.void_items) && parsed.void_items.length > 0) {
            const list = voidByOrder.get(batch.order_id) || [];
            for (const vi of parsed.void_items) {
              const qty = parseInt(vi.quantity, 10) || 0;
              if (qty <= 0) continue;
              const existing = list.find((item) =>
                (item.item_key && vi.item_key && item.item_key === vi.item_key) ||
                (item.product_name === vi.product_name && Number(item.price) === Number(vi.price))
              );
              if (existing) {
                existing.quantity += qty;
              } else {
                list.push({
                  item_key: vi.item_key || null,
                  product_id: vi.product_id == null ? null : parseInt(vi.product_id, 10),
                  product_name: vi.product_name,
                  price: Number(vi.price) || 0,
                  quantity: qty,
                });
              }
            }
            voidByOrder.set(batch.order_id, list);
          }
        } catch (_) { }
      }

      for (const ticket of tickets) {
        ticket.void_items = voidByOrder.get(ticket.order_id) || [];
      }
    }

    return res.status(200).json({ success: true, tickets });
  } catch (error) {
    console.error('getKitchenTickets error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

// ── POST /api/kitchen-tickets/:id/ready ───────────────────────

/**
 * Advances a ticket from KitchenIn → Ready.
 * Emits `kitchen_ticket_ready`.
 * Does NOT touch orders.order_status.
 */
async function markTicketReady(req, res) {
  try {
    const businessId = req.businessId || (req.user && req.user.business_id) || req.query.business_id || req.body?.business_id;
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }

    const ticketId = safeInt(req.params.id);
    if (!ticketId) {
      return res.status(400).json({ success: false, message: 'Invalid ticket id.' });
    }

    const [rows] = await db.execute(
      `SELECT
         kt.id,
         kt.order_id,
         kt.business_id,
         kt.kitchen_ticket_status,
         COALESCE(NULLIF(kt.order_number, ''), o.order_number, 'ORD-0000') AS order_number,
         COALESCE(NULLIF(kt.order_type, ''), o.order_type, 'QuickSale')     AS order_type,
         COALESCE(kt.table_id, o.table_id)                                  AS table_id,
         COALESCE(NULLIF(kt.table_name, ''), o.table_name)                  AS table_name,
         COALESCE(NULLIF(kt.customer_name, ''), c.name)                    AS customer_name
       FROM kitchen_tickets kt
       LEFT JOIN (
         SELECT id, order_number, order_type, table_id, table_name, customer_id
           FROM orders WHERE business_id = ?
         UNION ALL
         SELECT t.id, t.order_number, t.order_type, t.table_id, t.table_name, t.customer_id
           FROM transactions t WHERE t.business_id = ? AND NOT EXISTS (SELECT 1 FROM orders eo WHERE eo.id = t.id)
       ) o ON o.id = kt.order_id
       LEFT JOIN customers c ON c.id = o.customer_id
       WHERE kt.id = ? AND kt.business_id = ?`,
      [businessId, businessId, ticketId, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Ticket not found.' });
    }

    const ticket = rows[0];

    if (ticket.kitchen_ticket_status === 'Closed') {
      return res.status(409).json({ success: false, message: 'Ticket is already closed.' });
    }

    await db.execute(
      "UPDATE kitchen_tickets SET kitchen_ticket_status = 'Ready' WHERE id = ? AND business_id = ?",
      [ticketId, businessId]
    );

    const readyPayload = {
      ticket_id: ticketId,
      order_id: ticket.order_id,
      order_number: ticket.order_number,
      order_type: ticket.order_type,
      business_id: ticket.business_id,
      table_id: ticket.table_id,
      table_name: ticket.table_name,
      customer_name: ticket.customer_name,
      kitchen_ticket_status: 'Ready',
    };
    emitToBusiness(ticket.business_id, 'kitchen_ticket_ready', readyPayload);

    // Notify patron's Smart Ordering device that food is ready.
    // Non-fatal no-op when Delivery module is off or table has no patron connected.
    if (ticket.table_id) {
      emitToTable(ticket.table_id, 'kitchen_ticket_ready', readyPayload);
    }

    return res.status(200).json({
      success: true,
      message: 'Ticket marked as ready.',
      ticket_id: ticketId,
      kitchen_ticket_status: 'Ready',
    });
  } catch (error) {
    console.error('markTicketReady error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

// ── POST /api/kitchen-tickets/:id/close ───────────────────────

/**
 * Closes a ticket (any status → Closed).
 * Emits `kitchen_ticket_closed`.
 * Does NOT touch orders.order_status, table status, or receipts.
 */
async function closeTicket(req, res) {
  try {
    const businessId = req.businessId || (req.user && req.user.business_id) || req.query.business_id || req.body?.business_id;
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }

    const ticketId = safeInt(req.params.id);
    if (!ticketId) {
      return res.status(400).json({ success: false, message: 'Invalid ticket id.' });
    }

    const [rows] = await db.execute(
      `SELECT
         kt.id,
         kt.order_id,
         kt.business_id,
         kt.kitchen_ticket_status,
         COALESCE(NULLIF(kt.order_number, ''), o.order_number, 'ORD-0000') AS order_number,
         COALESCE(NULLIF(kt.order_type, ''), o.order_type, 'QuickSale')     AS order_type,
         COALESCE(kt.table_id, o.table_id)                                  AS table_id,
         COALESCE(NULLIF(kt.table_name, ''), o.table_name)                  AS table_name,
         COALESCE(NULLIF(kt.customer_name, ''), c.name)                    AS customer_name
       FROM kitchen_tickets kt
       LEFT JOIN (
         SELECT id, order_number, order_type, table_id, table_name, customer_id
           FROM orders WHERE business_id = ?
         UNION ALL
         SELECT t.id, t.order_number, t.order_type, t.table_id, t.table_name, t.customer_id
           FROM transactions t WHERE t.business_id = ? AND NOT EXISTS (SELECT 1 FROM orders eo WHERE eo.id = t.id)
       ) o ON o.id = kt.order_id
       LEFT JOIN customers c ON c.id = o.customer_id
       WHERE kt.id = ? AND kt.business_id = ?`,
      [businessId, businessId, ticketId, businessId]
    );

    if (rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Ticket not found.' });
    }

    const ticket = rows[0];

    if (ticket.kitchen_ticket_status === 'Closed') {
      // Idempotent — already closed is fine
      return res.status(200).json({
        success: true,
        message: 'Ticket was already closed.',
        ticket_id: ticketId,
        kitchen_ticket_status: 'Closed',
      });
    }

    await db.execute(
      "UPDATE kitchen_tickets SET kitchen_ticket_status = 'Closed' WHERE id = ? AND business_id = ?",
      [ticketId, businessId]
    );

    const closedPayload = {
      ticket_id: ticketId,
      order_id: ticket.order_id,
      order_number: ticket.order_number,
      order_type: ticket.order_type,
      business_id: ticket.business_id,
      table_id: ticket.table_id,
      table_name: ticket.table_name,
      customer_name: ticket.customer_name,
      kitchen_ticket_status: 'Closed',
    };
    emitToBusiness(ticket.business_id, 'kitchen_ticket_closed', closedPayload);

    // Notify patron's Smart Ordering device that the ticket is closed.
    if (ticket.table_id) {
      emitToTable(ticket.table_id, 'kitchen_ticket_closed', closedPayload);
    }

    return res.status(200).json({
      success: true,
      message: 'Ticket closed.',
      ticket_id: ticketId,
      kitchen_ticket_status: 'Closed',
    });
  } catch (error) {
    console.error('closeTicket error:', error);
    return res.status(500).json({ success: false, message: 'Internal server error.' });
  }
}

module.exports = {
  createTicketForOrder,
  getKitchenTickets,
  markTicketReady,
  closeTicket,
};
