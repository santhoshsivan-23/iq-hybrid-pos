/**
 * Socket.IO layer.
 *
 * Supports two types of authenticated clients:
 *
 * 1. Staff terminals (POS, KDS, ODS, Sub-terminals) — authenticated with the
 *    same JWT the REST API uses, placed in a room named after their business.
 *    This path is ALWAYS active regardless of any module settings.
 *
 * 2. Customer / table clients (Smart Ordering web app) — authenticated by
 *    table_id and business, placed in a table-specific room (`table:${tableId}`).
 *    This path is only accepted when `enable_delivery_module` is enabled in
 *    the settings table. When disabled, the handshake is rejected so no
 *    customer-facing socket overhead exists for pure-POS installations.
 *
 * The HTTP request that created an order is what triggers the broadcast, not
 * the client's own socket. A Sub terminal cannot forge an `order.created` for
 * a business it does not belong to, because it never emits that event at all.
 */

const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');
const db = require('../config/db');
const {
  ENABLE_DELIVERY_MODULE_KEY,
  parseBooleanSetting,
} = require('../utils/customerSettingsHelper');
require('dotenv').config();

let io = null;

// ── Room helpers ──────────────────────────────────────────────────────────────

/**
 * Room name for a business's staff terminals.
 * Normalised here rather than at call sites so joins and emits always agree.
 */
function businessRoom(businessId) {
  return `business:${String(businessId).trim()}`;
}

/**
 * Room name for a single table's customer-facing clients (Smart Ordering).
 * Isolated so patrons at Table 10 never receive events for Table 11.
 */
function tableRoom(tableId) {
  return `table:${String(tableId).trim()}`;
}

// ── Token extraction ──────────────────────────────────────────────────────────

/**
 * Pull the JWT out of a staff handshake.
 * `auth.token` is the primary path; query param and Authorization header are
 * accepted for older Dart client transports.
 */
function readToken(socket) {
  const auth = socket.handshake.auth || {};
  if (auth.token) return String(auth.token);

  const query = socket.handshake.query || {};
  if (query.token) return String(query.token);

  const header = socket.handshake.headers.authorization || '';
  const [scheme, value] = header.split(' ');
  if (scheme === 'Bearer' && value) return value;

  return null;
}

// ── Delivery module check ─────────────────────────────────────────────────────

/**
 * Returns true when the Smart Ordering / Delivery module is enabled in the
 * settings table. Falls back to false (off) when the row is absent or the
 * query fails, so customer sockets are never accidentally opened.
 */
async function isDeliveryModuleEnabled(businessId = null) {
  try {
    const biz = businessId ? String(businessId).trim() : '';
    if (biz) {
      const [bizRows] = await db.execute(
        'SELECT setting_value FROM settings WHERE business_id = ? AND setting_key = ? LIMIT 1',
        [biz, ENABLE_DELIVERY_MODULE_KEY]
      );
      if (bizRows.length > 0) {
        return parseBooleanSetting(bizRows[0].setting_value, false);
      }
    }
    const [rows] = await db.execute(
      'SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1',
      [ENABLE_DELIVERY_MODULE_KEY]
    );
    if (rows.length === 0) return false;
    return parseBooleanSetting(rows[0].setting_value, false);
  } catch {
    return false;
  }
}

// ── Server initialisation ─────────────────────────────────────────────────────

function init(httpServer) {
  io = new Server(httpServer, {
    cors: { origin: '*', methods: ['GET', 'POST'] },
    // Accept both Engine.IO v3 (Socket.IO ≤ 3.x) and v4 clients.
    // Without this flag a Flutter socket_io_client built against EIO3
    // is rejected at handshake with a protocol mismatch.
    allowEIO3: true,
    // Allow the HTTP long-polling fallback so ngrok / reverse proxies that
    // strip the Upgrade header do not leave the client connectionless.
    transports: ['websocket', 'polling'],
    // Tablets on restaurant wifi drop off constantly; a longer window lets a
    // brief dead spot resume the same session instead of forcing a full
    // reconnect-and-rejoin cycle.
    pingTimeout: 25000,
    pingInterval: 20000,
  });

  // ── Authentication middleware ─────────────────────────────────────────────
  io.use(async (socket, next) => {
    const auth = socket.handshake.auth || {};

    // ── Path A: Customer / table client (Smart Ordering) ──────────────────
    if (auth.client_type === 'table') {
      const tableId = auth.table_id;
      if (!tableId) {
        return next(new Error('table_id is required for table connections.'));
      }

      const rawBiz = auth.business_id || socket.handshake.query?.business_id || socket.handshake.headers?.['x-business-id'];

      // Gate on the Delivery Module setting — default OFF.
      const enabled = await isDeliveryModuleEnabled(rawBiz);
      if (!enabled) {
        return next(new Error('Smart Ordering & Delivery module is disabled.'));
      }

      // Store identity for later use in the connection handler.
      socket.data.clientType = 'table';
      socket.data.tableId = String(tableId).trim();
      socket.data.businessId = rawBiz ? String(rawBiz).trim() : null;
      return next();
    }

    // ── Path B: Staff terminal (POS / KDS / ODS / Sub) ────────────────────
    // Always active — no module check required.
    const token = readToken(socket);
    if (!token) return next(new Error('Authentication required.'));

    try {
      const payload = jwt.verify(token, process.env.JWT_SECRET);
      socket.data.clientType = 'staff';
      socket.data.user = {
        id: payload.id,
        business_id: payload.business_id,
        username: payload.username,
        role: payload.role,
      };
      return next();
    } catch {
      return next(new Error('Invalid or expired session token.'));
    }
  });

  // ── Connection handler ────────────────────────────────────────────────────
  io.on('connection', (socket) => {
    if (socket.data.clientType === 'table') {
      // Customer / Smart Ordering client — join an isolated table room.
      const tid = socket.data.tableId;
      socket.join(tableRoom(tid));

      console.log(`📱 Smart Ordering connected on table ${tid}`);

      socket.emit('connection.ready', { table_id: tid, business_id: socket.data.businessId || null });

      socket.on('disconnect', (reason) => {
        console.log(`📱 Smart Ordering table ${tid} disconnected (${reason})`);
      });

      return;
    }

    // Staff terminal connection.
    const user = socket.data.user;
    socket.join(businessRoom(user.business_id));
    // Also join the unified catch-all staff room so that orders originating
    // from anonymous customer endpoints (where business_id is not in the
    // request) can still be broadcast to every connected staff terminal.
    socket.join('staff:all');

    // The terminal identity is informational — it labels this connection for
    // the roster below. Authorization never reads it, so a client overstating
    // its terminal gains nothing.
    const handshakeTerminal = socket.handshake.auth?.terminal || {};
    socket.data.terminal = {
      id: handshakeTerminal.id ?? null,
      name: handshakeTerminal.name ?? null,
      type: handshakeTerminal.type ?? null,
    };

    console.log(
      `🔌 ${user.username} connected` +
        (socket.data.terminal.name ? ` on ${socket.data.terminal.name}` : '') +
        ` (business ${user.business_id})`
    );

    socket.emit('connection.ready', {
      user: { id: user.id, username: user.username, role: user.role },
      business_id: user.business_id,
      terminal: socket.data.terminal,
    });

    // Lets a terminal correct its identity after the user picks one without
    // having to tear the socket down and reconnect.
    socket.on('terminal.register', (payload = {}) => {
      socket.data.terminal = {
        id: payload.id ?? null,
        name: payload.name ?? null,
        type: payload.type ?? null,
      };
      socket.emit('terminal.registered', socket.data.terminal);
    });

    socket.on('disconnect', (reason) => {
      console.log(`🔌 ${user.username} disconnected (${reason})`);
    });
  });

  console.log('🔊 Socket.IO ready');
  return io;
}

// ── Broadcast helpers ─────────────────────────────────────────────────────────

/**
 * Broadcast to one business's staff room.
 * Returns false when Socket.IO is not running so callers can carry on — an
 * order must still save when real-time delivery is unavailable.
 */
function emitToBusiness(businessId, event, payload) {
  if (!io) return false;
  // Always broadcast to the business-scoped room when a valid id is present.
  if (businessId !== undefined && businessId !== null) {
    io.to(businessRoom(businessId)).emit(event, payload);
  }
  // Also broadcast to the unified staff room so that orders placed by
  // anonymous customers (Smart Ordering) — whose business_id may be the
  // default '100' or absent — still reach every authenticated POS/KDS terminal
  // regardless of which business room they joined.
  io.to('staff:all').emit(event, payload);
  return true;
}

/**
 * Broadcast to the Smart Ordering clients connected on a specific table.
 * Non-fatal: if the Delivery module is off or no patron is connected the
 * emit is a no-op with no error thrown.
 */
function emitToTable(tableId, event, payload) {
  if (!io || tableId === undefined || tableId === null) return false;
  io.to(tableRoom(tableId)).emit(event, payload);
  return true;
}

/** Connected staff terminals for a business — backs the "who is online" view. */
function connectedTerminals(businessId) {
  if (!io) return [];

  const room = io.sockets.adapter.rooms.get(businessRoom(businessId));
  if (!room) return [];

  return [...room]
    .map((socketId) => {
      const socket = io.sockets.sockets.get(socketId);
      if (!socket) return null;
      if (socket.data.clientType === 'table') return null; // exclude patron devices
      return {
        socket_id: socketId,
        user: socket.data.user ? socket.data.user.username : null,
        terminal: socket.data.terminal,
      };
    })
    .filter(Boolean);
}

/** Disconnects active customer table sockets while preserving staff (POS/KDS/ODS) connections. */
function disconnectTableSockets(businessId = null) {
  if (!io) return 0;
  const biz = businessId ? String(businessId).trim() : null;
  let disconnected = 0;
  for (const socket of io.sockets.sockets.values()) {
    if (socket.data?.clientType !== 'table') continue;
    if (biz && socket.data?.businessId && String(socket.data.businessId).trim() !== biz) {
      continue;
    }
    socket.disconnect(true);
    disconnected++;
  }
  return disconnected;
}

module.exports = {
  init,
  emitToBusiness,
  emitToTable,
  connectedTerminals,
  disconnectTableSockets,
  businessRoom,
  tableRoom,
};

