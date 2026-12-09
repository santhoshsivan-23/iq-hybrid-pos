function resolveDefaultApiBase() {
  if (typeof import.meta !== 'undefined' && import.meta.env && import.meta.env.VITE_API_URL) {
    return import.meta.env.VITE_API_URL;
  }
  if (typeof window !== 'undefined' && window.location?.hostname) {
    const host = window.location.hostname;
    if (host === 'localhost' || host === '127.0.0.1' || /^(\d{1,3}\.){3}\d{1,3}$/.test(host)) {
      return `${window.location.protocol === 'https:' ? 'https:' : 'http:'}//${host}:5000`;
    }
  }
  return 'http://localhost:5000';
}

export const API_BASE = resolveDefaultApiBase();
export function resolveImageUrl(imageUrl) {
  if (!imageUrl || typeof imageUrl !== 'string') return null;
  const trimmed = imageUrl.trim();
  if (!trimmed) return null;

  if (trimmed.startsWith('data:')) {
    return trimmed;
  }

  const cleanBase = API_BASE.endsWith('/')
    ? API_BASE.slice(0, -1)
    : API_BASE;

  let resolved = '';

  const uploadsIdx = trimmed.indexOf('/uploads/');
  if (uploadsIdx !== -1) {
    const uploadPath = trimmed.substring(uploadsIdx);
    resolved = `${cleanBase}${uploadPath}`;
  } else if (trimmed.startsWith('uploads/')) {
    resolved = `${cleanBase}/${trimmed}`;
  } else if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    resolved = trimmed;
  } else {
    const cleanPath = trimmed.startsWith('/') ? trimmed : `/${trimmed}`;
    resolved = `${cleanBase}${cleanPath}`;
  }

  // Bypass ngrok browser warning for <img> tags
  if (resolved.includes('ngrok-free.dev') || resolved.includes('ngrok.io')) {
    if (!resolved.includes('ngrok-skip-browser-warning')) {
      const sep = resolved.includes('?') ? '&' : '?';
      resolved = `${resolved}${sep}ngrok-skip-browser-warning=true`;
    }
  }

  return resolved;
}

const blobUrlCache = new Map();

export async function fetchImageBlobUrl(imageUrl) {
  const resolved = resolveImageUrl(imageUrl);
  if (!resolved) return null;

  if (resolved.startsWith('data:') || resolved.startsWith('blob:')) {
    return resolved;
  }

  if (blobUrlCache.has(resolved)) {
    return blobUrlCache.get(resolved);
  }

  try {
    const res = await fetch(resolved, {
      headers: {
        'ngrok-skip-browser-warning': 'true',
        'bypass-tunnel-reminder': 'true',
      },
    });

    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }

    const contentType = res.headers.get('content-type');
    if (contentType && contentType.includes('text/html')) {
      throw new Error('Received HTML page instead of image');
    }

    const blob = await res.blob();
    const objectUrl = URL.createObjectURL(blob);
    blobUrlCache.set(resolved, objectUrl);
    return objectUrl;
  } catch (err) {
    console.error('Failed to fetch image blob:', err);
    return null;
  }
}

function normalizePositiveIntId(value) {
  if (value === undefined || value === null) return null;
  const trimmed = String(value).trim();
  if (!trimmed || !/^\d+$/.test(trimmed)) return null;
  return Number(trimmed) > 0 ? trimmed : null;
}

export function getUrlBusinessId() {
  try {
    if (typeof window !== 'undefined' && window.location && window.location.search) {
      const params = new URLSearchParams(window.location.search);
      const urlBiz = params.get('business_id') || params.get('businessId') || params.get('bizId');
      if (urlBiz && urlBiz.trim()) return urlBiz.trim();
    }
  } catch { }
  return null;
}

export function getUrlLocationId() {
  try {
    if (typeof window !== 'undefined' && window.location && window.location.search) {
      const params = new URLSearchParams(window.location.search);
      const urlLoc = params.get('location_id') || params.get('locationId') || params.get('locId');
      return normalizePositiveIntId(urlLoc);
    }
  } catch { }
  return null;
}

export function clearBranchSessionContext() {
  try {
    if (typeof sessionStorage !== 'undefined') {
      sessionStorage.removeItem('smart_ordering_location_id');
      sessionStorage.removeItem('smart_ordering_table_id');
      sessionStorage.removeItem('smart_ordering_is_takeaway');
      sessionStorage.removeItem('smart_ordering_qr_token');
      sessionStorage.removeItem('smart_ordering_takeaway_order');
    }
    if (typeof localStorage !== 'undefined') {
      localStorage.removeItem('smart_ordering_location_id');
    }
  } catch { }
}

export function syncUrlBranchContext() {
  try {
    if (typeof window === 'undefined' || typeof sessionStorage === 'undefined') return;
    const urlBiz = getUrlBusinessId();
    const urlLoc = getUrlLocationId();
    const prevBiz = sessionStorage.getItem('smart_ordering_business_id');
    const prevLoc = sessionStorage.getItem('smart_ordering_location_id');

    const bizChanged = Boolean(urlBiz && prevBiz && prevBiz.trim() !== urlBiz);
    const locChanged = Boolean(urlLoc && prevLoc && prevLoc.trim() !== urlLoc);
    if (bizChanged || locChanged) {
      clearBranchSessionContext();
    }
    if (urlBiz) {
      sessionStorage.setItem('smart_ordering_business_id', urlBiz);
      if (typeof localStorage !== 'undefined') {
        localStorage.setItem('smart_ordering_business_id', urlBiz);
      }
    }
    if (urlLoc) {
      sessionStorage.setItem('smart_ordering_location_id', urlLoc);
      if (typeof localStorage !== 'undefined') {
        localStorage.removeItem('smart_ordering_location_id');
      }
    }
  } catch { }
}

export function getStoredBusinessId() {
  try {
    const urlBiz = getUrlBusinessId();
    if (urlBiz) {
      if (typeof sessionStorage !== 'undefined') {
        const prevBiz = sessionStorage.getItem('smart_ordering_business_id');
        if (prevBiz && prevBiz.trim() && prevBiz.trim() !== urlBiz) {
          clearBranchSessionContext();
        }
        sessionStorage.setItem('smart_ordering_business_id', urlBiz);
      }
      if (typeof localStorage !== 'undefined') {
        localStorage.setItem('smart_ordering_business_id', urlBiz);
      }
      return urlBiz;
    }
    if (typeof sessionStorage !== 'undefined') {
      const s = sessionStorage.getItem('smart_ordering_business_id');
      if (s && s.trim()) return s.trim();
    }
    if (typeof localStorage !== 'undefined') {
      const l = localStorage.getItem('smart_ordering_business_id');
      if (l && l.trim()) return l.trim();
    }
  } catch { }
  return null;
}

export function getStoredLocationId() {
  try {
    const urlLoc = getUrlLocationId();
    if (urlLoc) {
      setStoredLocationId(urlLoc);
      return urlLoc;
    }
    if (typeof sessionStorage !== 'undefined') {
      return normalizePositiveIntId(sessionStorage.getItem('smart_ordering_location_id'));
    }
  } catch { }
  return null;
}

export function setStoredLocationId(locId, { respectUrlLock = false } = {}) {
  try {
    const clean = normalizePositiveIntId(locId);
    if (!clean) return;
    if (respectUrlLock) {
      const urlLoc = getUrlLocationId();
      if (urlLoc && urlLoc !== clean) return;
    }
    if (typeof sessionStorage !== 'undefined') {
      sessionStorage.setItem('smart_ordering_location_id', clean);
    }
    // Never share location_id in cross-tab localStorage so multiple branches don't bleed
    if (typeof localStorage !== 'undefined') {
      localStorage.removeItem('smart_ordering_location_id');
    }
  } catch { }
}

function appendContextParams(params, businessId = null, locationId = null) {
  const effectiveBiz = businessId || getStoredBusinessId();
  const effectiveLoc = normalizePositiveIntId(locationId) || getStoredLocationId();
  if (effectiveBiz) params.set('business_id', String(effectiveBiz).trim());
  if (effectiveLoc) params.set('location_id', String(effectiveLoc).trim());
  return { effectiveBiz, effectiveLoc };
}

async function apiRequest(endpoint, options = {}) {
  let url = endpoint.startsWith('http') ? endpoint : `${API_BASE}${endpoint}`;
  const storedBizId = options.businessId || getStoredBusinessId();
  const storedLocId = normalizePositiveIntId(options.locationId) || getStoredLocationId();

  // 1. Ensure business_id and location_id are in URL query parameters when available
  if (storedBizId && !url.includes('business_id=') && !url.includes('businessId=')) {
    const sep = url.includes('?') ? '&' : '?';
    url = `${url}${sep}business_id=${encodeURIComponent(storedBizId)}`;
  }
  if (storedLocId && !url.includes('location_id=') && !url.includes('locationId=')) {
    const sep = url.includes('?') ? '&' : '?';
    url = `${url}${sep}location_id=${encodeURIComponent(storedLocId)}`;
  }

  // 2. Ensure business_id and location_id are in JSON body payload for POST/PUT/PATCH
  let body = options.body;
  if ((storedBizId || storedLocId) && body && typeof body === 'string') {
    try {
      const parsed = JSON.parse(body);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        if (storedBizId && !parsed.business_id && !parsed.businessId) {
          parsed.business_id = storedBizId;
        }
        if (storedLocId && !parsed.location_id && !parsed.locationId) {
          parsed.location_id = Number(storedLocId);
        }
        body = JSON.stringify(parsed);
      }
    } catch { }
  }

  // 3. Ensure business_id & location_id are in request headers
  const headers = {
    'Accept': 'application/json',
    'ngrok-skip-browser-warning': 'true',
    'bypass-tunnel-reminder': 'true',
    ...(storedBizId ? { 'x-business-id': storedBizId } : {}),
    ...(storedLocId ? { 'x-location-id': storedLocId } : {}),
    ...(options.headers || {}),
  };

  const { businessId: _omitBiz, locationId: _omitLoc, ...fetchOptions } = options;

  const res = await fetch(url, {
    ...fetchOptions,
    body,
    headers,
  });

  const contentType = res.headers.get('content-type') || '';
  if (contentType.includes('application/json')) {
    const data = await res.json();
    if (!res.ok && data && typeof data === 'object') {
      if (data.success === undefined) data.success = false;
      if (data.status === undefined) data.status = res.status;
    }
    return data;
  }

  const text = await res.text();
  if (!res.ok) {
    return {
      success: false,
      message: text ? text.slice(0, 150) : `HTTP ${res.status} (${res.statusText || 'Server Error'})`,
      status: res.status,
    };
  }

  try {
    return JSON.parse(text);
  } catch {
    return { success: true, raw: text };
  }
}

export async function fetchCustomerSettings(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/customer/settings${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchSyncSettings(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/settings/sync${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchCartConfig(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/smart-order/cart-config${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchRecommendedProducts(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/smart-order/recommended-products${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchTaxSettings(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/settings/tax${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchTableDetails(tableId, businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  const data = await apiRequest(`/api/tables/${tableId}${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
  const locId = normalizePositiveIntId(data?.table?.location_id ?? data?.location_id);
  const urlLoc = getUrlLocationId() || effectiveLoc;
  if (urlLoc && locId && urlLoc !== locId) {
    return {
      success: false,
      status: 403,
      message: 'Table does not belong to the requested business location.',
    };
  }
  if (locId && !urlLoc) {
    setStoredLocationId(locId, { respectUrlLock: true });
  }
  return data;
}

export async function validateDynamicQr(qrToken, tableId = null, businessId = null, locationId = null) {
  const params = new URLSearchParams();
  if (qrToken) params.set('token', String(qrToken).trim());
  if (tableId) params.set('tableId', String(tableId).trim());
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const data = await apiRequest(`/api/smart-order/validate-qr?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
  const locId = normalizePositiveIntId(data?.location_id ?? data?.table?.location_id);
  const urlLoc = getUrlLocationId() || effectiveLoc;
  if (urlLoc && locId && urlLoc !== locId) {
    return {
      success: false,
      valid: false,
      expired: false,
      code: 'QR_TOKEN_LOCATION_MISMATCH',
      status: 403,
      message: 'QR code does not belong to this location.',
    };
  }
  if (locId && !urlLoc) {
    setStoredLocationId(locId, { respectUrlLock: true });
  }
  return data;
}

export async function fetchActiveTableOrder(tableId, businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/orders/active-table/${tableId}${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchCategories(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  params.set('status', 'Active');
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  return apiRequest(`/api/categories?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchDisplayAssets(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/smart-order/display-assets${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchHeadlineConfig(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  const qs = params.toString();
  return apiRequest(`/api/smart-order/config${qs ? `?${qs}` : ''}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchPaymentMethods(businessId = null, locationId = null) {
  const params = new URLSearchParams();
  params.set('enabled_only', 'true');
  params.set('channel', 'smart_ordering');
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  return apiRequest(`/api/payment-methods?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function fetchProducts({ page = 1, limit = 20, categoryId = 'all', businessId = null, locationId = null }) {
  const params = new URLSearchParams();
  params.set('page', String(page));
  params.set('limit', String(limit));
  if (categoryId !== 'all') {
    params.set('category_id', String(categoryId));
  }
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  return apiRequest(`/api/smart-order/products?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function searchProducts(query, businessId = null, locationId = null) {
  const params = new URLSearchParams();
  params.set('q', String(query || ''));
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);
  return apiRequest(`/api/smart-order/products/search?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
  });
}

export async function submitTableOrder(tableId, payload, token = '') {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const effectiveLoc = normalizePositiveIntId(payload.location_id ?? payload.locationId) || getStoredLocationId();
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
    ...(effectiveLoc ? { location_id: Number(effectiveLoc) } : {}),
  };

  return apiRequest(`/api/orders/append-table/${tableId}`, {
    method: 'POST',
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(effectiveLoc ? { 'x-location-id': effectiveLoc } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function submitTakeawayOrder(payload, token = '') {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const effectiveLoc = normalizePositiveIntId(payload.location_id ?? payload.locationId) || getStoredLocationId();
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
    ...(effectiveLoc ? { location_id: Number(effectiveLoc) } : {}),
  };

  return apiRequest('/api/orders/takeaway', {
    method: 'POST',
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(effectiveLoc ? { 'x-location-id': effectiveLoc } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function customerRegister(payload) {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const effectiveLoc = normalizePositiveIntId(payload.location_id ?? payload.locationId) || getStoredLocationId();
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/register', {
    method: 'POST',
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function customerLogin(payload) {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const effectiveLoc = normalizePositiveIntId(payload.location_id ?? payload.locationId) || getStoredLocationId();
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/login', {
    method: 'POST',
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function updateCustomerProfile(payload, token = '') {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const effectiveLoc = normalizePositiveIntId(payload.location_id ?? payload.locationId) || getStoredLocationId();
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/profile', {
    method: 'PUT',
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function fetchCustomerOrders({ limit = 10, cursor = null, search = '', businessId = null, locationId = null } = {}, token = '') {
  const params = new URLSearchParams();
  params.set('limit', String(limit));
  if (cursor) {
    params.set('cursor', String(cursor));
  }
  if (search && String(search).trim()) {
    params.set('search', String(search).trim());
  }
  const { effectiveBiz, effectiveLoc } = appendContextParams(params, businessId, locationId);

  const storedToken = token || (typeof localStorage !== 'undefined' ? localStorage.getItem('smart_ordering_token') : '');

  return apiRequest(`/api/customer/orders?${params.toString()}`, {
    businessId: effectiveBiz,
    locationId: effectiveLoc,
    headers: {
      ...(storedToken ? { Authorization: `Bearer ${storedToken}` } : {}),
    },
  });
}


