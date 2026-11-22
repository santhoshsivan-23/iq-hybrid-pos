import { io } from 'socket.io-client';
import { API_BASE, getStoredBusinessId } from './api';

let _socket = null;
const _reconnectCallbacks = [];
const _listeners = {};

export function connectTableSocket(tableId, businessId = null) {
  if (_socket && _socket.connected) return;
  disconnectTableSocket();
  const bizId = businessId || getStoredBusinessId();
  _socket = io(API_BASE, {
    transports: ['websocket', 'polling'],
    reconnection: true,
    reconnectionDelay: 2000,
    reconnectionDelayMax: 10000,
    auth: {
      client_type: 'table',
      table_id: String(tableId),
      business_id: bizId ? String(bizId) : undefined,
    },
    query: bizId ? { business_id: String(bizId) } : {},
    extraHeaders: {
      'ngrok-skip-browser-warning': 'true',
      'bypass-tunnel-reminder': 'true',
      ...(bizId ? { 'x-business-id': String(bizId) } : {}),
    },
  });
  _socket.on('connect', () => {
    _reconnectCallbacks.forEach((cb) => { try { cb(); } catch (e) {} });
  });
  _socket.on('disconnect', (reason) => {
    console.log('Smart Ordering socket disconnected:', reason);
  });
  _socket.on('connect_error', (err) => {
    console.warn('Smart Ordering socket connection error:', err.message);
  });
  Object.entries(_listeners).forEach(([event, cbs]) => {
    cbs.forEach((cb) => _socket.on(event, cb));
  });
}

export function disconnectTableSocket() {
  if (!_socket) return;
  _socket.removeAllListeners();
  _socket.disconnect();
  _socket = null;
}

export function onTableSocketReconnect(cb) {
  _reconnectCallbacks.push(cb);
}

export function onTableEvent(event, callback) {
  if (!_listeners[event]) _listeners[event] = new Set();
  _listeners[event].add(callback);
  if (_socket) _socket.on(event, callback);
}

export function offTableEvent(event, callback) {
  _listeners[event]?.delete(callback);
  if (_socket) _socket.off(event, callback);
}

export function isTableSocketConnected() {
  return !!(_socket && _socket.connected);
}
