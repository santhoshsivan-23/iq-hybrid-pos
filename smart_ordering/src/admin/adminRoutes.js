export const ADMIN_BASE_PATH = '/admin/portal';

/**
 * Normalizes a pathname under /admin/portal into a canonical route key.
 */
export function resolveAdminRouteKey(pathname = '') {
  const clean = String(pathname || '')
    .toLowerCase()
    .replace(/\/+$/, '');

  const prefix = ADMIN_BASE_PATH;
  if (!clean.startsWith(prefix)) return 'dashboard';

  let sub = clean.slice(prefix.length).replace(/^\/+/, '');
  sub = sub.replace(/\.html$/, '');

  if (!sub || sub === 'index' || sub === 'dashboard') return 'dashboard';

  const aliasMap = {
    'smart-ordering': 'smart-ordering-qr',
    'smart-ordering-qr': 'smart-ordering-qr',
    'smart-ordering-banners': 'smart-ordering-banners',
    'smart-ordering-config': 'smart-ordering-config',
    sales: 'sales',
    reports: 'reports',
    'view-reports': 'view-reports',
    analytics: 'analytics',
    'business-details': 'business-details',
    locations: 'locations',
    'business-settings': 'business-settings',
    'customer-settings': 'customer-settings',
    tables: 'tables',
    customers: 'customers',
    'customer-credits': 'customer-credits',
    coupons: 'coupons',
    categories: 'categories',
    products: 'products',
    modifiers: 'modifiers',
    'modifier-sets': 'modifier-sets',
    modifier_sets: 'modifier-sets',
    printers: 'printers',
    'printer-groups': 'printer-groups',
    terminals: 'terminals',
    'sales-commission': 'sales-commission',
    sales_commission: 'sales-commission',
    'commission-groups': 'commission-groups',
    commission_groups: 'commission-groups',
    users: 'users',
    payments: 'payments',
    login: 'login',
  };

  return aliasMap[sub] || 'dashboard';
}

  export function buildAdminUrl(routeKey, businessId, extraParams = null) {
    const slug =
      !routeKey || routeKey === 'dashboard'
        ? ''
        : routeKey === 'smart-ordering-qr'
          ? 'smart-ordering'
          : routeKey;

    const basePath = slug ? `${ADMIN_BASE_PATH}/${slug}` : `${ADMIN_BASE_PATH}/`;
    const params = new URLSearchParams();
    if (businessId && String(businessId).trim()) {
      params.set('business_id', String(businessId).trim());
    }
    if (extraParams && typeof extraParams === 'object') {
      Object.entries(extraParams).forEach(([k, v]) => {
        if (v !== undefined && v !== null && String(v).trim() !== '') {
          params.set(k, String(v));
        }
      });
    }
    const qs = params.toString();
    return qs ? `${basePath}?${qs}` : basePath;
  }

  export const ADMIN_ROUTE_META = {
    dashboard: { title: 'Dashboard', backendRoute: 'portal/dashboard.html' },
    sales: { title: 'Sales', backendRoute: 'portal/sales.html' },
    reports: { title: 'Reports', backendRoute: 'portal/reports.html' },
    'view-reports': { title: 'View Reports', backendRoute: 'portal/reports.html' },
    analytics: { title: 'Analytics Dashboard', backendRoute: 'portal/analytics.html' },
    'business-details': { title: 'Business Details', backendRoute: 'portal/business-details.html' },
    locations: { title: 'Business Locations', backendRoute: 'portal/locations.html' },
    'business-settings': { title: 'Business Settings', backendRoute: 'portal/business-settings.html' },
    'customer-settings': { title: 'Customer Settings', backendRoute: 'portal/customer-settings.html' },
    tables: { title: 'Tables & QR Codes', backendRoute: 'portal/tables.html' },
    'smart-ordering-qr': { title: 'Generate QR', backendRoute: 'portal/smart-ordering.html' },
    'smart-ordering-banners': { title: 'Banner Image', backendRoute: 'portal/smart-ordering-banners.html' },
    'smart-ordering-config': { title: 'Smart Ordering', backendRoute: 'portal/smart-ordering-config.html' },
    customers: { title: 'Customers', backendRoute: 'portal/customers.html' },
    'customer-credits': { title: 'View Credits', backendRoute: 'portal/customer-credits.html' },
    coupons: { title: 'Coupon Management', backendRoute: 'portal/coupons.html' },
    categories: { title: 'Category Management', backendRoute: 'portal/categories.html' },
    products: { title: 'Product Inventory', backendRoute: 'portal/products.html' },
    modifiers: { title: 'Add Modifier', backendRoute: 'admin/portal/modifiers' },
    'modifier-sets': { title: 'Modifier Set', backendRoute: 'admin/portal/modifier-sets' },
    printers: { title: 'Printers', backendRoute: 'portal/printers.html' },
    'printer-groups': { title: 'Printer Groups', backendRoute: 'portal/printer-groups.html' },
    terminals: { title: 'Terminal Management', backendRoute: 'portal/terminals.html' },
    'sales-commission': { title: 'Business Sales Commission Configuration', backendRoute: 'portal/sales-commission.html' },
    'commission-groups': { title: 'Commission Groups', backendRoute: 'portal/commission-groups.html' },
    users: { title: 'Users', backendRoute: 'portal/users.html' },
    payments: { title: 'Payments', backendRoute: 'portal/payments.html' },
  };

  export const SINGLE_ONLY_ADMIN_KEYS = new Set([
    'business-details',
    'business-settings',
    'payments',
    'customer-settings',
    'tables',
    'smart-ordering',
    'smart-ordering-qr',
    'smart-ordering-config',
    'sales-commission',
  ]);
