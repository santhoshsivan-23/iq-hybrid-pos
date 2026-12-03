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

async function request(method, path, body) {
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

async function uploadFormData(path, formData) {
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

  const cleanPath = path.startsWith('http')
    ? path
    : `${ADMIN_API_BASE}${path.startsWith('/') ? '' : '/'}${path}`;

  let response;
  try {
    response = await fetch(cleanPath, { method: 'POST', headers, body: formData });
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
  get: (path) => request('GET', path),
  post: (path, body) => request('POST', path, body),
  put: (path, body) => request('PUT', path, body),
  patch: (path, body) => request('PATCH', path, body),
  del: (path) => request('DELETE', path),
  fetchBlob,
  uploadFormData,
};
