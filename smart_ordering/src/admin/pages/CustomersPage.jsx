import React, { useEffect, useState } from 'react';
import {
  FiCheck,
  FiCopy,
  FiCreditCard,
  FiLink,
  FiLock,
  FiPhone,
  FiSave,
  FiSearch,
  FiSettings,
  FiShoppingCart,
  FiTrash2,
  FiUserCheck,
  FiUsers,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminPagination, useAdminFeedback } from '../adminUi';
import './CustomersPage.css';

export default function CustomersPage({ businessId, onNavigate }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion } = useAdminLocation();

  const [requirePassword, setRequirePassword] = useState(false);
  const [enableDelivery, setEnableDelivery] = useState(false);
  const [baseUrl, setBaseUrl] = useState('http://localhost:5173');
  const [savingSettings, setSavingSettings] = useState(false);
  const [copiedSignup, setCopiedSignup] = useState(false);

  const [customers, setCustomers] = useState([]);
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  const signupUrl = `${(baseUrl || 'http://localhost:5173').replace(/\/+$/, '')}/?signup${
    businessId ? `&business_id=${encodeURIComponent(businessId)}` : ''
  }`;

  const loadSettings = async () => {
    try {
      const res = await AdminApi.get('/api/settings');
      const s = res.settings || {};
      setRequirePassword(s.register_with_password === 'true' || s.register_with_password === '1');
      setEnableDelivery(s.enable_delivery_module === 'true' || s.enable_delivery_module === '1');
      setBaseUrl(s.smart_ordering_base_url || 'http://localhost:5173');
    } catch {
      // ignore
    }
  };

  const persistSettings = async (nextPass, nextDelivery, nextBaseUrl) => {
    setSavingSettings(true);
    try {
      const cleanBase = (nextBaseUrl || '').trim() || 'http://localhost:5173';
      await Promise.all([
        AdminApi.post('/api/settings', {
          setting_key: 'register_with_password',
          setting_value: nextPass ? 'true' : 'false',
        }),
        AdminApi.post('/api/settings', {
          setting_key: 'smart_ordering_base_url',
          setting_value: cleanBase,
        }),
        AdminApi.post('/api/settings', {
          setting_key: 'enable_delivery_module',
          setting_value: nextDelivery ? 'true' : 'false',
        }),
      ]);
      toast('Settings saved successfully! Smart ordering authentication updated.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save settings.', 'error');
    } finally {
      setSavingSettings(false);
    }
  };

  const loadCustomers = async (targetPage = page, targetSearch = search) => {
    setLoading(true);
    try {
      let url = `/api/customers/all?page=${targetPage}&limit=${limit}`;
      if (businessId) url += `&business_id=${encodeURIComponent(businessId)}`;
      if (targetSearch.trim()) url += `&search=${encodeURIComponent(targetSearch.trim())}`;
      const payload = await AdminApi.get(url);
      setCustomers(payload.customers || []);
      const pg = payload.pagination || {};
      setTotal(pg.total ?? (payload.customers || []).length);
      setTotalPages(pg.totalPages || 1);
    } catch (err) {
      toast(err.message || 'Failed to load customers.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadSettings();
    loadCustomers(1, '');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  useEffect(() => {
    const t = setTimeout(() => {
      loadCustomers(page, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, search, locVersion]);

  const handleDeleteCustomer = async (c) => {
    const ok = await confirm({
      title: 'Delete Customer',
      message: `Are you sure you want to delete customer "${c.name}" (ID #${c.id})? This cannot be undone.`,
      confirmLabel: 'Delete Customer',
      danger: true,
    });
    if (!ok) return;
    try {
      await AdminApi.del(`/api/customers/${c.id}`);
      toast('Customer deleted.', 'success');
      setPage(1);
      loadCustomers(1, search);
    } catch (err) {
      toast(`Failed to delete customer: ${err.message || 'Unknown error'}`, 'error');
    }
  };

  const withPass = customers.filter((c) => c.has_password).length;
  const phoneOnly = customers.length - withPass;

  return (
    <div className="cus-page">
      <header className="cus-header">
        <div className="cus-header-left">
          <div className="cus-header-icon">
            <FiUsers />
          </div>
          <div>
            <h1>Customers &amp; Smart Ordering</h1>
            <p>Manage dine-in customers and configure authentication security settings.</p>
          </div>
        </div>
        <button
          type="button"
          className="adm-btn adm-btn-primary"
          onClick={() => onNavigate('customer-credits')}
        >
          <FiCreditCard />
          <span>View Credits</span>
        </button>
      </header>

      {/* SMART ORDERING SETTINGS */}
      <section className="cus-card">
        <div className="cus-card-header">
          <div className="cus-card-header-left">
            <div className="cus-section-icon">
              <FiSettings />
            </div>
            <h2>Smart Ordering Settings</h2>
          </div>
          <span className="cus-header-badge">{requirePassword ? 'Password Required' : 'Phone Only'}</span>
        </div>

        <div className="cus-settings-body">
          <div className="cus-setting-row">
            <div className="cus-setting-left">
              <div className="cus-setting-icon">
                <FiLock />
              </div>
              <div>
                <h3>Register with Password (Enable / Disable)</h3>
                <p>
                  <strong>Enabled:</strong> Customers are required to set a password during registration (Name, Phone
                  Number, Password) and must provide password to log in.
                </p>
                <p>
                  <strong>Disabled:</strong> Customers register with Name and Phone Number only. Sign-in is phone-based
                  with instant lookup.
                </p>
              </div>
            </div>
            <label className="adm-switch">
              <input
                type="checkbox"
                checked={requirePassword}
                onChange={(e) => {
                  const next = e.target.checked;
                  setRequirePassword(next);
                  persistSettings(next, enableDelivery, baseUrl);
                }}
              />
              <span className="adm-switch-slider" />
            </label>
          </div>

          <div className="cus-setting-row">
            <div className="cus-setting-left">
              <div className="cus-setting-icon blue">
                <FiShoppingCart />
              </div>
              <div>
                <h3>Smart Ordering / Delivery Module (Enable / Disable)</h3>
                <p>
                  <strong>Enabled:</strong> Customer-facing Smart Ordering web app is active. Table sockets connect in
                  real time for instant order and status updates.
                </p>
                <p>
                  <strong>Disabled (default):</strong> All customer table sockets are blocked. Only staff POS, KDS, and
                  ODS connections remain active.
                </p>
              </div>
            </div>
            <label className="adm-switch">
              <input
                type="checkbox"
                checked={enableDelivery}
                onChange={(e) => {
                  const next = e.target.checked;
                  setEnableDelivery(next);
                  persistSettings(requirePassword, next, baseUrl);
                }}
              />
              <span className="adm-switch-slider" />
            </label>
          </div>

          <div className="cus-url-section">
            <div className="cus-url-group">
              <label className="cus-url-label" htmlFor="cus-base-url">
                <FiLink color="#15933e" /> Smart Ordering App Web Base URL
              </label>
              <div className="cus-url-row">
                <input
                  id="cus-base-url"
                  type="text"
                  className="adm-input"
                  value={baseUrl}
                  onChange={(e) => setBaseUrl(e.target.value)}
                />
                <button
                  type="button"
                  className="adm-btn adm-btn-primary"
                  disabled={savingSettings}
                  onClick={() => persistSettings(requirePassword, enableDelivery, baseUrl)}
                >
                  <FiSave /> {savingSettings ? 'Saving…' : 'Save Settings'}
                </button>
              </div>
              <p className="adm-hint">
                The customer Web App URL encoded into Table QR codes (e.g., http://localhost:5173).
              </p>
            </div>

            <div className="cus-url-group">
              <label className="cus-url-label" htmlFor="cus-signup-url">
                <FiUsers color="#15933e" /> Customer Registration / Signup URL
              </label>
              <div className="cus-url-row">
                <input
                  id="cus-signup-url"
                  type="text"
                  className="adm-input"
                  value={signupUrl}
                  readOnly
                  style={{ background: '#f8fafc' }}
                />
                <button
                  type="button"
                  className="adm-btn adm-btn-secondary"
                  onClick={() => {
                    navigator.clipboard.writeText(signupUrl).then(() => {
                      setCopiedSignup(true);
                      toast('Customer signup link copied to clipboard.', 'success');
                      setTimeout(() => setCopiedSignup(false), 1800);
                    });
                  }}
                >
                  {copiedSignup ? <FiCheck /> : <FiCopy />} {copiedSignup ? 'Copied!' : 'Copy Signup Link'}
                </button>
              </div>
              <p className="adm-hint">
                Direct link for customers to sign up under your business. Contains your dynamic business_id.
              </p>
            </div>
          </div>
        </div>
      </section>

      {/* STATS */}
      <section className="cus-stats-grid">
        <div className="cus-stat-card">
          <div>
            <p>Total Customers</p>
            <h2>{total}</h2>
          </div>
          <div className="cus-stat-icon green">
            <FiUsers />
          </div>
        </div>
        <div className="cus-stat-card">
          <div>
            <p>Password Protected</p>
            <h2 style={{ color: '#15933e' }}>{withPass}</h2>
          </div>
          <div className="cus-stat-icon blue">
            <FiUserCheck />
          </div>
        </div>
        <div className="cus-stat-card">
          <div>
            <p>Phone Only</p>
            <h2 style={{ color: '#ea7900' }}>{phoneOnly}</h2>
          </div>
          <div className="cus-stat-icon orange">
            <FiPhone />
          </div>
        </div>
      </section>

      {/* DIRECTORY */}
      <section className="cus-card">
        <div className="cus-card-header">
          <div className="cus-card-header-left">
            <div className="cus-section-icon">
              <FiUsers />
            </div>
            <h2>Customer Directory</h2>
          </div>
          <div className="cus-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="cus-search-input"
              placeholder="Search customer name or phone..."
              value={search}
              onChange={(e) => {
                setSearch(e.target.value);
                setPage(1);
              }}
            />
          </div>
        </div>

        <div className="cus-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading customers…</div>
          ) : !customers.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <strong>No customers found</strong>
              <p style={{ marginTop: 4, fontSize: 13 }}>
                {search
                  ? 'Try adjusting your search filter.'
                  : 'Customers who register or sign in via Smart Ordering will appear here.'}
              </p>
            </div>
          ) : (
            <table className="cus-table">
              <thead>
                <tr>
                  <th>ID</th>
                  <th>Customer Name</th>
                  <th>Phone Number</th>
                  <th>Credits Balance</th>
                  <th>Security</th>
                  <th>Registered Date</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {customers.map((c) => {
                  const creditsVal = parseFloat(c.credits || 0);
                  const dateStr = c.created_at
                    ? new Date(c.created_at).toLocaleDateString(undefined, {
                        year: 'numeric',
                        month: 'short',
                        day: 'numeric',
                        hour: '2-digit',
                        minute: '2-digit',
                      })
                    : '—';
                  return (
                    <tr key={c.id}>
                      <td>
                        <strong>#{c.id}</strong>
                      </td>
                      <td>
                        <strong style={{ color: '#111827' }}>{c.name}</strong>
                      </td>
                      <td>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                          <FiPhone size={12} color="#15933e" /> {c.phone}
                        </span>
                      </td>
                      <td>
                        <strong style={{ color: '#15933e' }}>₹{creditsVal.toFixed(2)}</strong>
                      </td>
                      <td>
                        <span className={`adm-badge ${c.has_password ? 'adm-badge-blue' : 'adm-badge-gray'}`}>
                          {c.has_password ? 'Password Set' : 'Phone Verified'}
                        </span>
                      </td>
                      <td>
                        <span style={{ color: '#64748b', fontSize: 12 }}>{dateStr}</span>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn view"
                            onClick={() => onNavigate('customer-credits', { search: c.phone })}
                          >
                            <FiCreditCard /> Credits
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDeleteCustomer(c)}
                          >
                            <FiTrash2 /> Delete
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={total}
          limit={limit}
          label="customers"
          onPageChange={setPage}
        />
      </section>
    </div>
  );
}
