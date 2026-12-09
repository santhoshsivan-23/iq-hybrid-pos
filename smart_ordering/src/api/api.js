function resolveDefaultApiBase() {
  if (import.meta.env.VITE_API_URL) {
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

export function getStoredBusinessId() {
  try {
    if (typeof window !== 'undefined' && window.location && window.location.search) {
      const params = new URLSearchParams(window.location.search);
      const urlBiz = params.get('business_id') || params.get('businessId') || params.get('bizId');
      if (urlBiz && urlBiz.trim()) {
        const clean = urlBiz.trim();
        try {
          sessionStorage.setItem('smart_ordering_business_id', clean);
          localStorage.setItem('smart_ordering_business_id', clean);
        } catch { }
        return clean;
      }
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
    if (typeof window !== 'undefined' && window.location && window.location.search) {
      const params = new URLSearchParams(window.location.search);
      const urlLoc = params.get('location_id') || params.get('locationId') || params.get('locId');
      if (urlLoc && /^\d+$/.test(urlLoc.trim()) && Number(urlLoc.trim()) > 0) {
        const clean = urlLoc.trim();
        setStoredLocationId(clean);
        return clean;
      }
    }
    if (typeof sessionStorage !== 'undefined') {
      const s = sessionStorage.getItem('smart_ordering_location_id');
      if (s && /^\d+$/.test(s.trim())) return s.trim();
    }
    if (typeof localStorage !== 'undefined') {
      const l = localStorage.getItem('smart_ordering_location_id');
      if (l && /^\d+$/.test(l.trim())) return l.trim();
    }
  } catch { }
  return null;
}

export function setStoredLocationId(locId) {
  try {
    if (!locId || !/^\d+$/.test(String(locId).trim())) return;
    const clean = String(locId).trim();
    if (typeof sessionStorage !== 'undefined') sessionStorage.setItem('smart_ordering_location_id', clean);
    if (typeof localStorage !== 'undefined') localStorage.setItem('smart_ordering_location_id', clean);
  } catch { }
}

async function apiRequest(endpoint, options = {}) {
  let url = endpoint.startsWith('http') ? endpoint : `${API_BASE}${endpoint}`;
  const storedBizId = getStoredBusinessId();
  const storedLocId = getStoredLocationId();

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

  const res = await fetch(url, {
    ...options,
    body,
    headers,
  });

  const contentType = res.headers.get('content-type') || '';
  if (contentType.includes('application/json')) {
    const data = await res.json();
    if (!res.ok && data && data.success === undefined) {
      data.success = false;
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

export async function fetchCustomerSettings(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/customer/settings${query}`);
}

export async function fetchSyncSettings(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/settings/sync${query}`);
}

export async function fetchCartConfig(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/smart-order/cart-config${query}`);
}

export async function fetchRecommendedProducts(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/smart-order/recommended-products${query}`);
}

export async function fetchTaxSettings(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/settings/tax${query}`);
}

export async function fetchTableDetails(tableId, businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  const data = await apiRequest(`/api/tables/${tableId}${query}`);
  const locId = data?.table?.location_id ?? data?.location_id;
  if (locId) setStoredLocationId(locId);
  return data;
}

export async function validateDynamicQr(qrToken, tableId = null, businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const params = new URLSearchParams();
  if (qrToken) params.set('token', String(qrToken).trim());
  if (tableId) params.set('tableId', String(tableId).trim());
  if (biz) params.set('business_id', String(biz).trim());
  const data = await apiRequest(`/api/smart-order/validate-qr?${params.toString()}`);
  const locId = data?.location_id ?? data?.table?.location_id;
  if (locId) setStoredLocationId(locId);
  return data;
}

export async function fetchActiveTableOrder(tableId, businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/orders/active-table/${tableId}${query}`);
}

export async function fetchCategories(businessId = null) {
  const effectiveBiz = businessId || getStoredBusinessId();
  let url = '/api/categories?status=Active';
  if (effectiveBiz) {
    url += `&business_id=${encodeURIComponent(effectiveBiz)}`;
  }
  return apiRequest(url);
}

export async function fetchDisplayAssets(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/smart-order/display-assets${query}`);
}

export async function fetchHeadlineConfig(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `?business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/smart-order/config${query}`);
}

export async function fetchPaymentMethods(businessId = null) {
  const biz = businessId || getStoredBusinessId();
  const query = biz ? `&business_id=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/payment-methods?enabled_only=true&channel=smart_ordering${query}`);
}

export async function fetchProducts({ page = 1, limit = 20, categoryId = 'all', businessId = null }) {
  const effectiveBiz = businessId || getStoredBusinessId();
  let url = `/api/smart-order/products?page=${page}&limit=${limit}`;
  if (categoryId !== 'all') {
    url += `&category_id=${categoryId}`;
  }
  if (effectiveBiz) {
    url += `&business_id=${encodeURIComponent(effectiveBiz)}`;
  }
  return apiRequest(url);
}

export async function searchProducts(query, businessId = null) {
  const effectiveBiz = businessId || getStoredBusinessId();
  let url = `/api/smart-order/products/search?q=${encodeURIComponent(query)}`;
  if (effectiveBiz) {
    url += `&business_id=${encodeURIComponent(effectiveBiz)}`;
  }
  return apiRequest(url);
}

export async function submitTableOrder(tableId, payload, token = '') {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest(`/api/orders/append-table/${tableId}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function submitTakeawayOrder(payload, token = '') {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/orders/takeaway', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function customerRegister(payload) {
  const storedBiz = getStoredBusinessId();
  const effectiveBiz = payload.business_id || payload.businessId || storedBiz;
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/register', {
    method: 'POST',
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
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/login', {
    method: 'POST',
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
  const mergedPayload = {
    ...payload,
    ...(effectiveBiz ? { business_id: effectiveBiz } : {}),
  };

  return apiRequest('/api/customer/profile', {
    method: 'PUT',
    headers: {
      'Content-Type': 'application/json',
      ...(effectiveBiz ? { 'x-business-id': effectiveBiz } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(mergedPayload),
  });
}

export async function fetchCustomerOrders({ limit = 10, cursor = null, search = '', businessId = null } = {}, token = '') {
  const effectiveBiz = businessId || getStoredBusinessId();
  let url = `/api/customer/orders?limit=${limit}`;
  if (cursor) {
    url += `&cursor=${cursor}`;
  }
  if (search && String(search).trim()) {
    url += `&search=${encodeURIComponent(String(search).trim())}`;
  }
  if (effectiveBiz) {
    url += `&business_id=${encodeURIComponent(effectiveBiz)}`;
  }

  const storedToken = token || (typeof localStorage !== 'undefined' ? localStorage.getItem('smart_ordering_token') : '');

  return apiRequest(url, {
    headers: {
      ...(storedToken ? { Authorization: `Bearer ${storedToken}` } : {}),
    },
  });
}


