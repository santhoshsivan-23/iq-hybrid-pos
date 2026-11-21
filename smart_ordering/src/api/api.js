export const API_BASE = import.meta.env.VITE_API_URL || 'http://localhost:5000';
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

async function apiRequest(endpoint, options = {}) {
  const url = endpoint.startsWith('http') ? endpoint : `${API_BASE}${endpoint}`;
  let storedBizId = null;
  try {
    if (typeof sessionStorage !== 'undefined') {
      storedBizId = sessionStorage.getItem('smart_ordering_business_id');
    }
  } catch { }

  const headers = {
    'Accept': 'application/json',
    'ngrok-skip-browser-warning': 'true',
    'bypass-tunnel-reminder': 'true',
    ...(storedBizId ? { 'x-business-id': storedBizId } : {}),
    ...(options.headers || {}),
  };

  const res = await fetch(url, {
    ...options,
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

export async function fetchCustomerSettings() {
  return apiRequest('/api/customer/settings');
}

export async function fetchSyncSettings() {
  return apiRequest('/api/settings/sync');
}

export async function fetchCartConfig() {
  return apiRequest('/api/smart-order/cart-config');
}

export async function fetchTaxSettings() {
  return apiRequest('/api/settings/tax');
}

export async function fetchTableDetails(tableId, businessId = null) {
  let biz = businessId;
  if (!biz) {
    try {
      if (typeof sessionStorage !== 'undefined') {
        biz = sessionStorage.getItem('smart_ordering_business_id');
      }
    } catch { }
  }
  const query = biz ? `?businessId=${encodeURIComponent(biz)}` : '';
  return apiRequest(`/api/tables/${tableId}${query}`);
}

export async function fetchActiveTableOrder(tableId) {
  return apiRequest(`/api/orders/active-table/${tableId}`);
}

export async function fetchCategories() {
  return apiRequest('/api/categories?status=Active');
}

export async function fetchDisplayAssets() {
  return apiRequest('/api/smart-order/display-assets');
}

export async function fetchHeadlineConfig() {
  return apiRequest('/api/smart-order/config');
}

export async function fetchPaymentMethods() {
  return apiRequest('/api/payment-methods?enabled_only=true&channel=smart_ordering');
}

export async function fetchProducts({ page = 1, limit = 20, categoryId = 'all' }) {
  let url = `/api/smart-order/products?page=${page}&limit=${limit}`;
  if (categoryId !== 'all') {
    url += `&category_id=${categoryId}`;
  }
  return apiRequest(url);
}

export async function searchProducts(query) {
  return apiRequest(`/api/smart-order/products/search?q=${encodeURIComponent(query)}`);
}

export async function submitTableOrder(tableId, payload, token = '') {
  let storedBiz = null;
  try {
    if (typeof sessionStorage !== 'undefined') {
      storedBiz = sessionStorage.getItem('smart_ordering_business_id');
    }
  } catch { }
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
  let storedBiz = null;
  try {
    if (typeof sessionStorage !== 'undefined') {
      storedBiz = sessionStorage.getItem('smart_ordering_business_id');
    }
  } catch { }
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
  return apiRequest('/api/customer/register', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
}

export async function customerLogin(payload) {
  return apiRequest('/api/customer/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
}

export async function updateCustomerProfile(payload, token = '') {
  return apiRequest('/api/customer/profile', {
    method: 'PUT',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(payload),
  });
}


