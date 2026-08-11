/**
 * Socket.IO layer.
 *
 * Every connection is authenticated with the same JWT the REST API uses and is
 * placed in a room named after its business. Broadcasts therefore reach only
 * the terminals of one restaurant — there is no global channel, and a client
 * cannot ask to join a room, so a token is the only way into one.
 *
 * The HTTP request that created an order is what triggers the broadcast, not
 * the client's own socket. A Sub terminal cannot forge an `order.created` for
 * a business it does not belong to, because it never emits that event at all.
 */

const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');
require('dotenv').config();

let io = null;

/**
 * Room name for a business. Keep it in one place so joins and emits agree.
 *
 * Normalised here rather than at the call sites: the join reads the id from a
 * JWT (where it may be a number) and the emit from the database (where it is a
 * string), and a room whose name differs by a type or a stray space delivers
 * to nobody while looking perfectly correct in the logs.
 */
function businessRoom(businessId) {
  return `business:${String(businessId).trim()}`;
}

/**
 * Pull the token out of a handshake.
 *
 * `auth` is where the Socket.IO clients put it, but the Dart client's older
 * transport path sends it as a query parameter, so both are accepted.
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

function init(httpServer) {
  io = new Server(httpServer, {
    cors: { origin: '*', methods: ['GET', 'POST'] },
    // Tablets on restaurant wifi drop off constantly; a longer window lets a
    // brief dead spot resume the same session instead of forcing a full
    // reconnect-and-rejoin cycle.
    pingTimeout: 25000,
    pingInterval: 20000,
  });

  // Reject unauthenticated sockets at the handshake, before any room is joined.
  io.use((socket, next) => {
    const token = readToken(socket);
    if (!token) return next(new Error('Authentication required.'));

    try {
      const payload = jwt.verify(token, process.env.JWT_SECRET);
      socket.data.user = {
        id: payload.id,
        business_id: payload.business_id,
        username: payload.username,
        role: payload.role,
      };
      return next();
    } catch (error) {
      return next(new Error('Invalid or expired session token.'));
    }
  });

  io.on('connection', (socket) => {
    const user = socket.data.user;
    socket.join(businessRoom(user.business_id));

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

/**
 * Broadcast to one business's room.
 *
 * Returns false when Socket.IO is not running so callers can carry on — an
 * order must still save when real-time delivery is unavailable.
 */
function emitToBusiness(businessId, event, payload) {
  if (!io || businessId === undefined || businessId === null) return false;
  io.to(businessRoom(businessId)).emit(event, payload);
  return true;
}

/** Connected terminals for a business — backs the "who is online" view. */
function connectedTerminals(businessId) {
  if (!io) return [];

  const room = io.sockets.adapter.rooms.get(businessRoom(businessId));
  if (!room) return [];

  return [...room]
    .map((socketId) => {
      const socket = io.sockets.sockets.get(socketId);
      if (!socket) return null;
      return {
        socket_id: socketId,
        user: socket.data.user ? socket.data.user.username : null,
        terminal: socket.data.terminal,
      };
    })
    .filter(Boolean);
}

module.exports = { init, emitToBusiness, connectedTerminals, businessRoom };
