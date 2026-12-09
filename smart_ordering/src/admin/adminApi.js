import { useEffect, useState } from 'react';

const SESSION_KEY = 'pos_portal_session';
const BIZ_ID_KEY = 'admin_portal_business_id';

export function resolveAdminApiBase() {
  if (import.meta.env.VITE_API_URL) {
    return String(import.meta.env.VITE_API_URL).replace(/\/+$/, '');
  }
  if (typeof window !== 'undefined' && window.location?.hostname) {
    const host = window.location.hostname;
    if (host === 'localhost' || host === '127.0.0.1' || /^(\d{1,3}\.){3}\d{1,3}$/.test(host)) {
      const proto = window.location.protocol === 'https:' ? 'https:' : 'http:';
      return `${proto}//${host}:5000`;
    }
  }
  return 'http://localhost:5000';
}

export const ADMIN_API_BASE = resolveAdminApiBase();

export function readUrlBusinessId() {
  if (typeof window === 'undefined') return '';
  try {
    const params = new URLSearchParams(window.location.search);
    const paramBiz = params.get('business_id') || params.get('businessId') || params.get('bizId');
    if (paramBiz && paramBiz.trim()) {
      const cleaned = paramBiz.trim();
      sessionStorage.setItem(BIZ_ID_KEY, cleaned);
      return cleaned;
    }
    const saved = sessionStorage.getItem(BIZ_ID_KEY);
    if (saved && saved.trim()) return saved.trim();
  } catch {
    // ignore storage errors
  }
  return '';
}

export const AdminSession = {
  save(token, user) {
    localStorage.setItem(SESSION_KEY, JSON.stringify({ token, user }));
    if (user?.business_id) {
      try {
        sessionStorage.setItem(BIZ_ID_KEY, String(user.business_id).trim());
      } catch {
        // ignore
      }
    }
  },
  read() {
    try {
      const raw = localStorage.getItem(SESSION_KEY);
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  },
  clear() {
    localStorage.removeItem(SESSION_KEY);
  },
  token() {
    const s = AdminSession.read();
    return s && s.token ? s.token : null;
  },
  user() {
    const s = AdminSession.read();
    return s && s.user ? s.user : null;
  },
};

// ── Business Location Runtime State ──────────────────────────────────────────

let _locCache = [];
let _locDefaultId = null;
let _locSingleOnly = false;
let _locPromise = null;
let _locLoaded = false;
let _locVersion = 0;
const _locSubscribers = new Set();

function notifyLocationSubscribers() {
  _locVersion += 1;
  _locSubscribers.forEach((cb) => {
    try {
      cb();
    } catch {
      // ignore listener errors
    }
  });
}

function locationStorageKey() {
  const user = AdminSession.user();
  const bizId = readUrlBusinessId() || (user && user.business_id ? String(user.business_id).trim() : '') || 'default';
  return `pos_portal_location_${bizId}`;
}

function readStoredLocationRaw() {
  try {
    return localStorage.getItem(locationStorageKey());
  } catch {
    return null;
  }
}

function writeStoredLocationRaw(val) {
  try {
    if (val === null || val === undefined || val === '') {
      localStorage.removeItem(locationStorageKey());
    } else {
      localStorage.setItem(locationStorageKey(), String(val));
    }
  } catch {
    // ignore storage errors
  }
}

function getEffectiveSelectedValue() {
  const stored = readStoredLocationRaw();
  if (stored === 'all') {
    if (!_locSingleOnly) return 'all';
    return _locDefaultId ? String(_locDefaultId) : (_locCache[0] ? String(_locCache[0].id) : '');
  }
  if (stored && /^\d+$/.test(String(stored))) {
    if (_locLoaded && _locCache.length > 0) {
      const exists = _locCache.some((l) => String(l.id) === String(stored));
      if (!exists) {
        return _locDefaultId ? String(_locDefaultId) : String(_locCache[0].id);
      }
    }
    return String(stored);
  }
  if (_locDefaultId) return String(_locDefaultId);
  if (_locCache.length > 0) return String(_locCache[0].id);
  return '';
}

export const AdminLocation = {
  setSingleOnly(flag) {
    const next = Boolean(flag);
    if (_locSingleOnly !== next) {
      _locSingleOnly = next;
      notifyLocationSubscribers();
    }
  },
  isSingleOnly() {
    return _locSingleOnly;
  },
  list() {
    return _locCache.slice();
  },
  activeList() {
    return _locCache.filter((l) => l.status === 'Active');
  },
  isLoaded() {
    return _locLoaded;
  },
  getDefaultLocationId() {
    if (_locDefaultId) return _locDefaultId;
    const def = _locCache.find((l) => l.is_default) || _locCache[0];
    return def ? Number(def.id) : null;
  },
  getById(id) {
    const num = Number(id);
    return _locCache.find((l) => Number(l.id) === num) || null;
  },
  getSelected() {
    const val = getEffectiveSelectedValue();
    return val || null;
  },
  isAllSelected() {
    return getEffectiveSelectedValue() === 'all';
  },
  getHeaderValue() {
    const val = getEffectiveSelectedValue();
    return val || null;
  },
  resolveForWrite() {
    const val = getEffectiveSelectedValue();
    if (val && val !== 'all' && /^\d+$/.test(String(val))) {
      const chosen = AdminLocation.getById(Number(val));
      if (!chosen || chosen.status === 'Active') {
        return Number(val);
      }
    }
    const activeDef = _locCache.find((l) => l.is_default && l.status === 'Active');
    if (activeDef) return Number(activeDef.id);
    const firstActive = _locCache.find((l) => l.status === 'Active');
    if (firstActive) return Number(firstActive.id);
    return AdminLocation.getDefaultLocationId();
  },
  setSelected(val, { silent = false } = {}) {
    let normalized = val === 'all' && !_locSingleOnly ? 'all' : (val ? String(val).trim() : '');
    if (val === 'all' && _locSingleOnly) {
      normalized = _locDefaultId ? String(_locDefaultId) : (_locCache[0] ? String(_locCache[0].id) : '');
    }
    const prev = getEffectiveSelectedValue();
    writeStoredLocationRaw(normalized || null);
    if (!silent && normalized !== prev) {
      notifyLocationSubscribers();
    }
  },
  async load(force = false) {
    if (_locPromise && !force) return _locPromise;
    if (!AdminSession.token()) {
      _locCache = [];
      _locDefaultId = null;
      _locLoaded = false;
      return [];
    }
    _locPromise = request('GET', '/api/locations', undefined, { skipLocationHeader: true })
      .then((data) => {
        _locCache = Array.isArray(data.locations) ? data.locations : [];
        _locDefaultId = data.default_location_id ? Number(data.default_location_id) : null;
        if (!_locDefaultId && _locCache.length > 0) {
          const def = _locCache.find((l) => l.is_default) || _locCache[0];
          _locDefaultId = def ? Number(def.id) : null;
        }
        _locLoaded = true;

        const stored = readStoredLocationRaw();
        if (stored && stored !== 'all') {
          const exists = _locCache.some((l) => String(l.id) === String(stored));
          if (!exists && _locDefaultId) {
            writeStoredLocationRaw(String(_locDefaultId));
          }
        } else if (!stored && _locDefaultId) {
          writeStoredLocationRaw(String(_locDefaultId));
        }

        notifyLocationSubscribers();
        return _locCache.slice();
      })
      .catch(() => {
        _locLoaded = true;
        return _locCache.slice();
      });
    return _locPromise;
  },
  refresh() {
    return AdminLocation.load(true);
  },
  ready() {
    return _locPromise || AdminLocation.load(false);
  },
  reset() {
    _locCache = [];
    _locDefaultId = null;
    _locPromise = null;
    _locLoaded = false;
    notifyLocationSubscribers();
  },
  subscribe(cb) {
    _locSubscribers.add(cb);
    return () => _locSubscribers.delete(cb);
  },
};

export function useAdminLocation() {
  const [tick, setTick] = useState(_locVersion);

  useEffect(() => {
    const unsub = AdminLocation.subscribe(() => {
      setTick(_locVersion);
    });
    if (!_locLoaded && AdminSession.token()) {
      AdminLocation.ready();
    }
    return unsub;
  }, []);

  const selected = AdminLocation.getSelected();
  return {
    locations: AdminLocation.list(),
    activeLocations: AdminLocation.activeList(),
    selected,
    selectedId: selected && selected !== 'all' ? Number(selected) : null,
    isAll: AdminLocation.isAllSelected(),
    singleOnly: AdminLocation.isSingleOnly(),
    defaultLocationId: AdminLocation.getDefaultLocationId(),
    writeLocationId: AdminLocation.resolveForWrite(),
    loaded: AdminLocation.isLoaded(),
    version: tick,
  };
}

export class AdminApiError extends Error {
  constructor(message, status) {
    super(message);
    this.name = 'AdminApiError';
    this.status = status;
  }
}

let onUnauthorizedCallback = null;
export function setAdminUnauthorizedHandler(fn) {
  onUnauthorizedCallback = fn;
}

function applyLocationHeader(headers, opts = {}) {
  if (opts?.skipLocationHeader) return;
  const locHeader =
    opts?.locationId !== undefined && opts?.locationId !== null && opts?.locationId !== ''
      ? String(opts.locationId)
      : AdminLocation.getHeaderValue();
  if (locHeader) {
    headers['X-Location-Id'] = locHeader;
  }
}

async function request(method, path, body, opts = {}) {
  const headers = { 'Content-Type': 'application/json' };
  const token = AdminSession.token();
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }

  const user = AdminSession.user();
  const bizId = readUrlBusinessId() || (user && user.business_id) || '';
  if (bizId) {
    headers['X-Business-Id'] = String(bizId).trim();
  }
  applyLocationHeader(headers, opts);

  const cleanPath = path.startsWith('http')
    ? path
    : `${ADMIN_API_BASE}${path.startsWith('/') ? '' : '/'}${path}`;

  const options = { method, headers };
  if (body !== undefined) {
    options.body = JSON.stringify(body);
  }

  let response;
  try {
    response = await fetch(cleanPath, options);
  } catch {
    throw new AdminApiError('Cannot reach the server. Check that it is running.', 0);
  }

  if (response.status === 401) {
    AdminSession.clear();
    if (typeof onUnauthorizedCallback === 'function') {
      onUnauthorizedCallback();
    }
    throw new AdminApiError('Your session has expired. Please sign in again.', 401);
  }

  let payload;
  try {
    payload = await response.json();
  } catch {
    throw new AdminApiError('The server returned an unreadable response.', response.status);
  }

  if (!response.ok || payload.success === false) {
    throw new AdminApiError(
      payload.message || 'Something went wrong. Please try again.',
      response.status
    );
  }

  return payload;
}

async function fetchBlob(path, options = {}) {
  const {
    method = 'GET',
    body,
    fallbackError = 'Failed to download file.',
  } = options || {};

  const headers = {};
  const token = AdminSession.token();
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }

  const user = AdminSession.user();
  const bizId = readUrlBusinessId() || (user && user.business_id) || '';
  if (bizId) {
    headers['X-Business-Id'] = String(bizId).trim();
  }
  applyLocationHeader(headers, options);

  const fetchOpts = { method, headers };
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    fetchOpts.body = JSON.stringify(body);
  }

  const cleanPath = path.startsWith('http')
    ? path
    : `${ADMIN_API_BASE}${path.startsWith('/') ? '' : '/'}${path}`;

  let response;
  try {
    response = await fetch(cleanPath, fetchOpts);
  } catch {
    throw new AdminApiError('Cannot reach the server. Check that it is running.', 0);
  }

  if (response.status === 401) {
    AdminSession.clear();
    if (typeof onUnauthorizedCallback === 'function') {
      onUnauthorizedCallback();
    }
    throw new AdminApiError('Your session has expired. Please sign in again.', 401);
  }

  if (!response.ok) {
    let msg = fallbackError;
    try {
      const errJson = await response.json();
      if (errJson?.message) msg = errJson.message;
    } catch {
      // ignore non-json error body
    }
    throw new AdminApiError(msg, response.status);
  }

  const contentDisp = response.headers.get('Content-Disposition') || '';
  const match = contentDisp.match(/filename\*?=(?:UTF-8''|")?([^";\r\n]+)"?/i);
  const filename = match && match[1] ? decodeURIComponent(match[1]) : 'download.xlsx';
  const blob = await response.blob();
  return { blob, filename };
}

async function uploadFormData(path, formData, opts = {}) {
  const headers = {};
  const token = AdminSession.token();
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }

  const user = AdminSession.user();
  const bizId = readUrlBusinessId() || (user && user.business_id) || '';
  if (bizId) {
    headers['X-Business-Id'] = String(bizId).trim();
  }
  applyLocationHeader(headers, opts);

  const cleanPath = path.startsWith('http')
    ? path
    : `${ADMIN_API_BASE}${path.startsWith('/') ? '' : '/'}${path}`;

  let response;
  try {
    response = await fetch(cleanPath, { method: opts.method || 'POST', headers, body: formData });
  } catch {
    throw new AdminApiError('Cannot reach the server. Check that it is running.', 0);
  }

  if (response.status === 401) {
    AdminSession.clear();
    if (typeof onUnauthorizedCallback === 'function') {
      onUnauthorizedCallback();
    }
    throw new AdminApiError('Your session has expired. Please sign in again.', 401);
  }

  let payload;
  try {
    payload = await response.json();
  } catch {
    throw new AdminApiError('The server returned an unreadable response.', response.status);
  }

  if (!response.ok || payload.success === false) {
    throw new AdminApiError(
      payload.message || 'Something went wrong. Please try again.',
      response.status
    );
  }

  return payload;
}

export const AdminApi = {
  get: (path, opts) => request('GET', path, undefined, opts),
  post: (path, body, opts) => request('POST', path, body, opts),
  put: (path, body, opts) => request('PUT', path, body, opts),
  patch: (path, body, opts) => request('PATCH', path, body, opts),
  del: (path, opts) => request('DELETE', path, undefined, opts),
  fetchBlob,
  uploadFormData,
};
