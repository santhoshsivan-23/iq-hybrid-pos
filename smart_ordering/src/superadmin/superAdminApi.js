const TOKEN_KEY = 'superadmin_token';
const ADMIN_KEY = 'superadmin_user';

export function resolveSuperAdminApiBase() {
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

export const SUPER_ADMIN_API_BASE = resolveSuperAdminApiBase();

export const SuperAdminSession = {
  getToken() {
    try {
      return localStorage.getItem(TOKEN_KEY);
    } catch {
      return null;
    }
  },
  getAdmin() {
    try {
      const raw = localStorage.getItem(ADMIN_KEY);
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  },
  setSession(token, admin) {
    localStorage.setItem(TOKEN_KEY, token);
    localStorage.setItem(ADMIN_KEY, JSON.stringify(admin || {}));
  },
  clearSession() {
    localStorage.removeItem(TOKEN_KEY);
    localStorage.removeItem(ADMIN_KEY);
  },
  isAuthenticated() {
    return Boolean(SuperAdminSession.getToken());
  },
};

export class SuperAdminApiError extends Error {
  constructor(message, status) {
    super(message);
    this.name = 'SuperAdminApiError';
    this.status = status;
  }
}

let onUnauthorizedCallback = null;
export function setSuperAdminUnauthorizedHandler(fn) {
  onUnauthorizedCallback = fn;
}

function buildUrl(path) {
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return path;
  }
  return `${SUPER_ADMIN_API_BASE}${path.startsWith('/') ? '' : '/'}${path}`;
}

async function rawRequest(method, path, body, { authenticated = true } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (authenticated) {
    const token = SuperAdminSession.getToken();
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
  }

  const options = { method, headers };
  if (body !== undefined) {
    options.body = JSON.stringify(body);
  }

  let response;
  try {
    response = await fetch(buildUrl(path), options);
  } catch {
    throw new SuperAdminApiError(
      'Connection error. Please ensure the backend server is running.',
      0
    );
  }

  if (authenticated && (response.status === 401 || response.status === 403)) {
    SuperAdminSession.clearSession();
    if (typeof onUnauthorizedCallback === 'function') {
      onUnauthorizedCallback();
    }
    let serverMsg = 'Session expired or unauthorized. Please sign in again.';
    try {
      const errJson = await response.json();
      if (errJson?.message) serverMsg = errJson.message;
    } catch {
      // ignore non-JSON body
    }
    throw new SuperAdminApiError(serverMsg, response.status);
  }

  let payload;
  try {
    payload = await response.json();
  } catch {
    throw new SuperAdminApiError('The server returned an unreadable response.', response.status);
  }

  if (!response.ok || payload.success === false) {
    throw new SuperAdminApiError(
      payload.message || 'Something went wrong. Please try again.',
      response.status
    );
  }

  return payload;
}

export const SuperAdminApi = {
  login: (username, password) =>
    rawRequest('POST', '/api/superadmin/login', { username, password }, { authenticated: false }),
  register: ({ secret_key, username, password }) =>
    rawRequest(
      'POST',
      '/api/superadmin/register',
      { secret_key, username, password },
      { authenticated: false }
    ),
  get: (path) => rawRequest('GET', path),
  post: (path, body) => rawRequest('POST', path, body),
  put: (path, body) => rawRequest('PUT', path, body),
  patch: (path, body) => rawRequest('PATCH', path, body),
  getOAuthConnectUrl: (businessId) =>
    `${SUPER_ADMIN_API_BASE}/api/superadmin/email-settings/oauth/connect?business_id=${encodeURIComponent(
      businessId
    )}`,
  getOAuthCallbackUrl: () =>
    `${SUPER_ADMIN_API_BASE}/api/superadmin/email-settings/oauth/callback`,
};
