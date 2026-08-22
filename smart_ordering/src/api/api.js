// export const API_BASE = import.meta.env.VITE_API_URL || 'http://localhost:5000';

export const API_BASE = import.meta.env.VITE_API_URL || 'https://eleni-unjoyous-nonprovocatively.ngrok-free.dev';

export async function fetchCustomerSettings() {
  const res = await fetch(`${API_BASE}/api/customer/settings`);
  return res.json();
}

export async function fetchTaxSettings() {
  const res = await fetch(`${API_BASE}/api/settings/tax`);
  return res.json();
}

export async function fetchTableDetails(tableId) {
  const res = await fetch(`${API_BASE}/api/tables/${tableId}`);
  return res.json();
}

export async function fetchActiveTableOrder(tableId) {
  const res = await fetch(`${API_BASE}/api/orders/active-table/${tableId}`);
  return res.json();
}

export async function fetchCategories() {
  const res = await fetch(`${API_BASE}/api/categories?status=Active`);
  return res.json();
}

export async function fetchPaymentMethods() {
  const res = await fetch(`${API_BASE}/api/payment-methods?enabled_only=true`);
  return res.json();
}

export async function fetchProducts({ page = 1, limit = 20, categoryId = 'all' }) {
  let url = `${API_BASE}/api/smart-order/products?page=${page}&limit=${limit}`;
  if (categoryId !== 'all') {
    url += `&category_id=${categoryId}`;
  }
  const res = await fetch(url);
  return res.json();
}

export async function searchProducts(query) {
  const url = `${API_BASE}/api/smart-order/products/search?q=${encodeURIComponent(query)}`;
  const res = await fetch(url);
  return res.json();
}

export async function submitTableOrder(tableId, payload, token = '') {
  const res = await fetch(`${API_BASE}/api/orders/append-table/${tableId}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: token ? `Bearer ${token}` : '',
    },
    body: JSON.stringify(payload),
  });
  return res.json();
}

export async function customerRegister(payload) {
  const res = await fetch(`${API_BASE}/api/customer/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  return res.json();
}

export async function customerLogin(payload) {
  const res = await fetch(`${API_BASE}/api/customer/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  return res.json();
}
