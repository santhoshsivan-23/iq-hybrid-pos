import { io } from 'socket.io-client';
import { API_BASE, getStoredBusinessId } from './api';

let _socket = null;
let _connectedTableId = null;
let _connectedBusinessId = null;
const _reconnectCallbacks = new Set();
const _listeners = new Map();

function normalizeId(value) {
  if (value === undefined || value === null) return '';
  return String(value).trim();
}

export function isAuthorizedTableEvent(payload) {
  if (!payload || typeof payload !== 'object') return false;
  const currentBiz = normalizeId(_connectedBusinessId);
  const incomingBiz = normalizeId(payload.business_id ?? payload.businessId);
  if (!currentBiz || !incomingBiz || currentBiz !== incomingBiz) {
    return false;
  }

  const currentTable = normalizeId(_connectedTableId);
  const incomingTable = normalizeId(payload.table_id ?? payload.id);
  if (incomingTable && currentTable && incomingTable !== currentTable) {
    return false;
  }

  return true;
}

export function connectTableSocket(tableId, businessId = null) {
  const nextTableId = normalizeId(tableId);
  const nextBizId = normalizeId(businessId || getStoredBusinessId()) || null;
  if (!nextTableId) return;

  if (
    _socket &&
    _socket.connected &&
    _connectedTableId === nextTableId &&
    _connectedBusinessId === nextBizId
  ) {
    return;
  }

  disconnectTableSocket();
  _connectedTableId = nextTableId;
  _connectedBusinessId = nextBizId;

  _socket = io(API_BASE, {
    transports: ['websocket', 'polling'],
    reconnection: true,
    reconnectionDelay: 2000,
    reconnectionDelayMax: 10000,
    auth: {
      client_type: 'table',
      table_id: nextTableId,
      business_id: nextBizId || undefined,
    },
    query: nextBizId ? { business_id: nextBizId } : {},
    extraHeaders: {
      'ngrok-skip-browser-warning': 'true',
      'bypass-tunnel-reminder': 'true',
      ...(nextBizId ? { 'x-business-id': nextBizId } : {}),
    },
  });

  _socket.on('connection.ready', (ready = {}) => {
    const serverTable = normalizeId(ready.table_id);
    const serverBiz = normalizeId(ready.business_id);
    if (
      !serverBiz ||
      (serverTable && serverTable !== _connectedTableId) ||
      (_connectedBusinessId && serverBiz !== _connectedBusinessId)
    ) {
      console.warn('Smart Ordering socket identity mismatch — disconnecting.');
      disconnectTableSocket();
      return;
    }
    _connectedBusinessId = serverBiz;
  });

  _socket.on('connect', () => {
    _reconnectCallbacks.forEach((cb) => {
      try {
        cb();
      } catch {}
    });
  });
  _socket.on('disconnect', (reason) => {
    console.log('Smart Ordering socket disconnected:', reason);
  });
  _socket.on('connect_error', (err) => {
    console.warn('Smart Ordering socket connection error:', err.message);
  });

  _listeners.forEach((cbMap, event) => {
    cbMap.forEach((wrapped) => _socket.on(event, wrapped));
  });
}

export function disconnectTableSocket() {
  _connectedTableId = null;
  _connectedBusinessId = null;
  if (!_socket) return;
  _socket.removeAllListeners();
  _socket.disconnect();
  _socket = null;
}

export function onTableSocketReconnect(cb) {
  if (typeof cb === 'function') {
    _reconnectCallbacks.add(cb);
  }
}

export function offTableSocketReconnect(cb) {
  _reconnectCallbacks.delete(cb);
}

export function onTableEvent(event, callback) {
  if (!_listeners.has(event)) _listeners.set(event, new Map());
  const cbMap = _listeners.get(event);
  if (cbMap.has(callback)) return;

  const wrapped = (payload) => {
    if (!isAuthorizedTableEvent(payload)) return;
    callback(payload);
  };
  cbMap.set(callback, wrapped);
  if (_socket) _socket.on(event, wrapped);
}

export function offTableEvent(event, callback) {
  const cbMap = _listeners.get(event);
  if (!cbMap) return;
  const wrapped = cbMap.get(callback);
  if (wrapped) {
    if (_socket) _socket.off(event, wrapped);
    cbMap.delete(callback);
  }
}

export function isTableSocketConnected() {
  return !!(_socket && _socket.connected);
}
