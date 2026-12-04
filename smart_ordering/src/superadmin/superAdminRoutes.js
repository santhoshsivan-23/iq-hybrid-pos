export const SUPER_ADMIN_BASE_PATH = '/superadmin/admin/specialadmin/admin';

export function isSuperAdminPath(pathname = '') {
  const normalized = String(pathname || '')
    .toLowerCase()
    .replace(/\/+$/, '');
  return (
    normalized === SUPER_ADMIN_BASE_PATH ||
    normalized.startsWith(`${SUPER_ADMIN_BASE_PATH}/`)
  );
}

/**
 * Resolves the active Super Admin route key from window.location.pathname:
 * 'login' | 'register' | 'dashboard' | 'email-settings'
 */
export function resolveSuperAdminRouteKey(pathname = '', isAuthenticated = false) {
  const clean = String(pathname || '')
    .toLowerCase()
    .replace(/\/+$/, '');

  if (!clean.startsWith(SUPER_ADMIN_BASE_PATH)) {
    return isAuthenticated ? 'dashboard' : 'login';
  }

  const sub = clean.slice(SUPER_ADMIN_BASE_PATH.length).replace(/^\/+/, '');
  if (sub === 'register' || sub === 'register.html') return 'register';
  if (sub === 'login' || sub === 'login.html') return 'login';
  if (sub === 'email-settings' || sub === 'email-settings.html' || sub === 'business-settings') {
    return 'email-settings';
  }
  if (sub === 'dashboard' || sub === 'dashboard.html') return 'dashboard';

  return isAuthenticated ? 'dashboard' : 'login';
}

export function buildSuperAdminUrl(routeKey, hash = '') {
  const slug =
    !routeKey || routeKey === 'dashboard'
      ? 'dashboard'
      : routeKey === 'email-settings'
        ? 'email-settings'
        : routeKey === 'register'
          ? 'register'
          : 'login';

  const base = `${SUPER_ADMIN_BASE_PATH}/${slug}`;
  if (!hash) return base;
  return `${base}${hash.startsWith('#') ? hash : `#${hash}`}`;
}

export const SUPER_ADMIN_PAGE_TITLES = {
  login: 'Super Admin Login — IQ POS',
  register: 'Super Admin Registration — IQ POS',
  dashboard: 'Platform Business Directory — IQ POS Super Admin',
  'email-settings': 'Business Email Settings — IQ POS Super Admin',
};
