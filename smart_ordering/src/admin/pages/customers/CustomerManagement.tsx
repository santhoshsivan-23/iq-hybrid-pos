import React, { useState, useEffect } from 'react';
import {
  Users,
  Search,
  Trash2,
  Settings2,
  Save,
  CheckCircle,
  Shield,
  Smartphone,
  Truck,
  Globe,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { customerService } from '@/services/customerService';
import { Customer, CustomerSettings } from '@/types';
import { formatDateTime } from '@/shared/utils/formatters';

import { useBusiness } from '@/shared/context/BusinessContext';

export const CustomerManagement: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [customers, setCustomers] = useState<Customer[]>([]);
  const [settings, setSettings] = useState<CustomerSettings>({
    register_with_password: false,
    enable_delivery_module: false,
    base_url: '',
  });

  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const [savingSettings, setSavingSettings] = useState(false);
  const [feedback, setFeedback] = useState<{ message: string; type: 'success' | 'error' } | null>(null);

  const loadData = async () => {
    try {
      const [custList, sett] = await Promise.all([
        customerService.getCustomers(100, businessId),
        customerService.getCustomerSettings(businessId),
      ]);
      setCustomers(custList);
      setSettings(sett);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load customers:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [businessId]);

  const handleSaveSettings = async () => {
    setSavingSettings(true);
    setFeedback(null);
    try {
      await customerService.updateCustomerSettings(settings, businessId);
      setFeedback({ message: 'Settings saved successfully!', type: 'success' });
      setTimeout(() => setFeedback(null), 3500);
    } catch (err: any) {
      setFeedback({ message: err.message || 'Failed to update settings.', type: 'error' });
    } finally {
      setSavingSettings(false);
    }
  };

  const handleDeleteCustomer = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this customer account?')) {
      await customerService.deleteCustomer(id, businessId);
      await loadData();
    }
  };

  const filtered = customers.filter((c) => {
    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return (
      c.name.toLowerCase().includes(s) ||
      c.phone.toLowerCase().includes(s) ||
      (c.email && c.email.toLowerCase().includes(s))
    );
  });

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Customers & Smart Ordering Settings</h1>
          <p className="admin-page-subtitle">
            Manage registered dining guests and configure smart ordering authentication rules.
          </p>
        </div>
      </div>

      {/* Smart Ordering Settings Card */}
      <div className="admin-card" style={{ marginBottom: '28px', borderLeft: '4px solid var(--primary)' }}>
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Settings2 size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Customer Portal Configuration</h2>
          </div>
          <span className={`badge-pill badge-${settings.register_with_password ? 'primary' : 'neutral'}`}>
            {settings.register_with_password ? 'Password Required' : 'Phone Only Mode'}
          </span>
        </div>

        <div style={{ padding: '22px' }}>
          {feedback && (
            <div
              style={{
                padding: '12px 16px',
                borderRadius: '8px',
                marginBottom: '18px',
                fontSize: '13px',
                fontWeight: 600,
                background: feedback.type === 'success' ? '#ecfdf5' : '#fef2f2',
                color: feedback.type === 'success' ? '#047857' : '#b91c1c',
                border: `1px solid ${feedback.type === 'success' ? '#a7f3d0' : '#fecaca'}`,
              }}
            >
              {feedback.message}
            </div>
          )}

          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(280px, 1fr))', gap: '20px' }}>
            {/* Setting 1: Password Required Toggle */}
            <div style={{
              background: '#f8fafc',
              padding: '16px',
              borderRadius: '12px',
              border: '1px solid var(--border)',
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'space-between',
            }}>
              <div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '6px' }}>
                  <Shield size={16} style={{ color: 'var(--primary)' }} />
                  <h3 style={{ fontSize: '14.5px', fontWeight: 700, color: 'var(--text-main)' }}>
                    Require Password on Registration
                  </h3>
                </div>
                <p style={{ fontSize: '12.5px', color: 'var(--text-muted)', lineHeight: 1.5 }}>
                  When disabled, customers can start ordering immediately by simply providing their mobile number.
                </p>
              </div>

              <div style={{ marginTop: '14px', display: 'flex', alignItems: 'center', gap: '10px' }}>
                <input
                  type="checkbox"
                  id="reg-pass"
                  checked={settings.register_with_password}
                  onChange={(e) => setSettings({ ...settings, register_with_password: e.target.checked })}
                  style={{ width: '18px', height: '18px', accentColor: 'var(--primary)', cursor: 'pointer' }}
                />
                <label htmlFor="reg-pass" style={{ fontSize: '13px', fontWeight: 600, cursor: 'pointer' }}>
                  {settings.register_with_password ? 'Enabled (Password Required)' : 'Disabled (Instant Phone Order)'}
                </label>
              </div>
            </div>

            {/* Setting 2: Delivery Module Toggle */}
            <div style={{
              background: '#f8fafc',
              padding: '16px',
              borderRadius: '12px',
              border: '1px solid var(--border)',
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'space-between',
            }}>
              <div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '6px' }}>
                  <Truck size={16} style={{ color: 'var(--secondary)' }} />
                  <h3 style={{ fontSize: '14.5px', fontWeight: 700, color: 'var(--text-main)' }}>
                    Enable Delivery Module
                  </h3>
                </div>
                <p style={{ fontSize: '12.5px', color: 'var(--text-muted)', lineHeight: 1.5 }}>
                  Enables online food delivery ordering in addition to dine-in table QR ordering.
                </p>
              </div>

              <div style={{ marginTop: '14px', display: 'flex', alignItems: 'center', gap: '10px' }}>
                <input
                  type="checkbox"
                  id="delivery-module"
                  checked={settings.enable_delivery_module}
                  onChange={(e) => setSettings({ ...settings, enable_delivery_module: e.target.checked })}
                  style={{ width: '18px', height: '18px', accentColor: 'var(--primary)', cursor: 'pointer' }}
                />
                <label htmlFor="delivery-module" style={{ fontSize: '13px', fontWeight: 600, cursor: 'pointer' }}>
                  {settings.enable_delivery_module ? 'Active (Delivery Enabled)' : 'Dine-In Tables Only'}
                </label>
              </div>
            </div>

            {/* Setting 3: Base URL */}
            <div style={{
              background: '#f8fafc',
              padding: '16px',
              borderRadius: '12px',
              border: '1px solid var(--border)',
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'space-between',
            }}>
              <div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '6px' }}>
                  <Globe size={16} style={{ color: 'var(--accent)' }} />
                  <h3 style={{ fontSize: '14.5px', fontWeight: 700, color: 'var(--text-main)' }}>
                    Base Smart Ordering URL
                  </h3>
                </div>
                <p style={{ fontSize: '12.5px', color: 'var(--text-muted)', lineHeight: 1.5 }}>
                  Domain name embedded into generated table QR codes.
                </p>
              </div>

              <div style={{ marginTop: '10px' }}>
                <input
                  type="text"
                  placeholder="https://order.iqpos.com"
                  className="admin-input"
                  style={{ fontSize: '12.5px' }}
                  value={settings.base_url || ''}
                  onChange={(e) => setSettings({ ...settings, base_url: e.target.value })}
                />
              </div>
            </div>
          </div>

          <div style={{ marginTop: '20px', display: 'flex', justifyContent: 'flex-end' }}>
            <button
              onClick={handleSaveSettings}
              disabled={savingSettings}
              className="admin-btn admin-btn-primary"
            >
              <Save size={15} />
              <span>{savingSettings ? 'Saving…' : 'Save Settings'}</span>
            </button>
          </div>
        </div>
      </div>

      {/* Customers List Card */}
      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Users size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Registered Customers ({customers.length})</h2>
          </div>

          <div style={{ position: 'relative', width: '240px' }}>
            <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
            <input
              type="text"
              placeholder="Search phone, name…"
              className="admin-input"
              style={{ paddingLeft: '32px', fontSize: '12.5px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th>Customer Name</th>
                <th>Phone Number</th>
                <th>Email Address</th>
                <th>Total Orders</th>
                <th>Registered</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px' }}>
                    <div className="spinner-primary"></div>
                  </td>
                </tr>
              ) : filtered.length === 0 ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-muted)' }}>
                    No customer records found.
                  </td>
                </tr>
              ) : (
                filtered.map((c) => (
                  <tr key={c.id}>
                    <td>
                      <span style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                        {c.name}
                      </span>
                    </td>
                    <td>
                      <span className="code-chip">{c.phone}</span>
                    </td>
                    <td>{c.email || '—'}</td>
                    <td>
                      <span className="badge-pill badge-primary">
                        {c.total_orders || 1} Orders
                      </span>
                    </td>
                    <td>{formatDateTime(c.created_at)}</td>
                    <td style={{ textAlign: 'right' }}>
                      <button
                        onClick={() => handleDeleteCustomer(c.id)}
                        className="admin-btn admin-btn-secondary admin-btn-sm"
                        style={{ color: '#ef4444' }}
                        title="Delete customer record"
                      >
                        <Trash2 size={13} />
                      </button>
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};

export default CustomerManagement;
