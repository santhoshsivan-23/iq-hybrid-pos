import { io } from 'socket.io-client';
import { API_BASE, getStoredBusinessId, getStoredLocationId } from './api';

let _socket = null;
let _connectedTableId = null;
let _connectedBusinessId = null;
let _connectedLocationId = null;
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

  const currentLoc = normalizeId(_connectedLocationId);
  const incomingLoc = normalizeId(payload.location_id ?? payload.locationId);
  if (incomingLoc && currentLoc && incomingLoc !== currentLoc) {
    return false;
  }

  const currentTable = normalizeId(_connectedTableId);
  const incomingTable = normalizeId(payload.table_id ?? payload.id);
  if (incomingTable && currentTable && incomingTable !== currentTable) {
    return false;
  }

  return true;
}

export function connectTableSocket(tableId, businessId = null, locationId = null) {
  const nextTableId = normalizeId(tableId);
  const nextBizId = normalizeId(businessId || getStoredBusinessId()) || null;
  const nextLocId = normalizeId(locationId || getStoredLocationId()) || null;
  if (!nextTableId) return;

  if (
    _socket &&
    _socket.connected &&
    _connectedTableId === nextTableId &&
    _connectedBusinessId === nextBizId &&
    _connectedLocationId === nextLocId
  ) {
    return;
  }

  disconnectTableSocket();
  _connectedTableId = nextTableId;
  _connectedBusinessId = nextBizId;
  _connectedLocationId = nextLocId;

  const queryObj = {};
  if (nextBizId) queryObj.business_id = nextBizId;
  if (nextLocId) queryObj.location_id = nextLocId;

  _socket = io(API_BASE, {
    transports: ['websocket', 'polling'],
    reconnection: true,
    reconnectionDelay: 2000,
    reconnectionDelayMax: 10000,
    auth: {
      client_type: 'table',
      table_id: nextTableId,
      business_id: nextBizId || undefined,
      location_id: nextLocId || undefined,
    },
    query: queryObj,
    extraHeaders: {
      'ngrok-skip-browser-warning': 'true',
      'bypass-tunnel-reminder': 'true',
      ...(nextBizId ? { 'x-business-id': nextBizId } : {}),
      ...(nextLocId ? { 'x-location-id': nextLocId } : {}),
    },
  });

  _socket.on('connection.ready', (ready = {}) => {
    const serverTable = normalizeId(ready.table_id);
    const serverBiz = normalizeId(ready.business_id);
    const serverLoc = normalizeId(ready.location_id);
    if (
      !serverBiz ||
      (serverTable && serverTable !== _connectedTableId) ||
      (_connectedBusinessId && serverBiz !== _connectedBusinessId) ||
      (_connectedLocationId && serverLoc && serverLoc !== _connectedLocationId)
    ) {
      console.warn('Smart Ordering socket identity mismatch — disconnecting.');
      disconnectTableSocket();
      return;
    }
    _connectedBusinessId = serverBiz;
    if (serverLoc) _connectedLocationId = serverLoc;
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
  _connectedLocationId = null;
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
