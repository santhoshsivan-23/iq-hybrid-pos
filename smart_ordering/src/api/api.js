// export const API_BASE = import.meta.env.VITE_API_URL || 'http://localhost:5000';

// export const API_BASE = import.meta.env.VITE_API_URL || 'https://eleni-unjoyous-nonprovocatively.ngrok-free.dev';
export const API_BASE = import.meta.env.VITE_API_URL || 'https://unissued-facecloth-stole.ngrok-free.dev';
export function resolveImageUrl(imageUrl) {
  if (!imageUrl || typeof imageUrl !== 'string') return null;
  const trimmed = imageUrl.trim();
  if (!trimmed) return null;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://') || trimmed.startsWith('data:')) {
    return trimmed;
  }
  const cleanPath = trimmed.startsWith('/') ? trimmed : `/${trimmed}`;
  return `${API_BASE}${cleanPath}`;
}

async function apiRequest(endpoint, options = {}) {
  const url = endpoint.startsWith('http') ? endpoint : `${API_BASE}${endpoint}`;
  const headers = {
    'Accept': 'application/json',
    'ngrok-skip-browser-warning': 'true',
    'bypass-tunnel-reminder': 'true',
    ...(options.headers || {}),
  };

  const res = await fetch(url, {
    ...options,
    headers,
  });

  return res.json();
}

export async function fetchCustomerSettings() {
  return apiRequest('/api/customer/settings');
}

export async function fetchTaxSettings() {
  return apiRequest('/api/settings/tax');
}

export async function fetchTableDetails(tableId) {
  return apiRequest(`/api/tables/${tableId}`);
}

export async function fetchActiveTableOrder(tableId) {
  return apiRequest(`/api/orders/active-table/${tableId}`);
}

export async function fetchCategories() {
  return apiRequest('/api/categories?status=Active');
}

export async function fetchPaymentMethods() {
  return apiRequest('/api/payment-methods?enabled_only=true');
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
  return apiRequest(`/api/orders/append-table/${tableId}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(payload),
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

