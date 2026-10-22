import React, { useState, useEffect } from 'react';
import { Link } from 'react-router-dom';
import {
  Building2,
  ShieldCheck,
  Search,
  Mail,
  Calendar,
  CheckCircle,
  XCircle,
  Clock,
} from 'lucide-react';
import { collection, getDocs, doc, updateDoc, serverTimestamp } from 'firebase/firestore';
import { db } from '@/config/firebase';

interface BusinessTenant {
  id: string;
  customerId: string;
  businessName: string;
  ownerName: string;
  email: string;
  phone: string;
  status: 'Pending' | 'Accepted' | 'Rejected';
  expirationDate?: string;
  renewalRequested?: boolean;
}

export const SuperAdminDashboard: React.FC = () => {
  const [tenants, setTenants] = useState<BusinessTenant[]>([]);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);

  const loadTenants = async () => {
    try {
      const snap = await getDocs(collection(db, 'pos_customers'));
      const list = snap.docs.map((d) => ({
        id: d.id,
        ...d.data(),
      } as BusinessTenant));

      // Fallback sample tenant if Firestore is freshly initialized
      if (list.length === 0) {
        setTenants([
          {
            id: 'C100',
            customerId: 'C100',
            businessName: 'The Royal Bistro',
            ownerName: 'Admin Owner',
            email: 'admin@bistro.com',
            phone: '9876543210',
            status: 'Accepted',
            expirationDate: '2028-12-31',
          },
        ]);
      } else {
        setTenants(list);
      }
      setLoading(false);
    } catch (err) {
      console.error('Failed to load tenants:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadTenants();
  }, []);

  const handleToggleStatus = async (tenant: BusinessTenant) => {
    const nextStatus = tenant.status === 'Accepted' ? 'Rejected' : 'Accepted';
    setTenants((prev) =>
      prev.map((t) => (t.id === tenant.id ? { ...t, status: nextStatus } : t))
    );

    try {
      await updateDoc(doc(db, 'pos_customers', tenant.id), {
        status: nextStatus,
        updated_at: serverTimestamp(),
      });
    } catch (err) {
      console.error('Error updating status:', err);
    }
  };

  const filtered = tenants.filter((t) => {
    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return (
      t.businessName.toLowerCase().includes(s) ||
      t.ownerName.toLowerCase().includes(s) ||
      t.email.toLowerCase().includes(s) ||
      t.customerId.toLowerCase().includes(s)
    );
  });

  const activeCount = tenants.filter((t) => t.status === 'Accepted').length;

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Super Admin Portal</h1>
          <p className="admin-page-subtitle">
            Global management of registered restaurant businesses, licenses, and tenant configurations.
          </p>
        </div>

        <Link to="/admin/email-settings" className="admin-btn admin-btn-primary">
          <Mail size={16} />
          <span>Global Email Settings</span>
        </Link>
      </div>

      {/* Stats Row */}
      <div className="admin-stat-row">
        <div className="admin-stat-card">
          <span className="admin-stat-label">Total Restaurant Tenants</span>
          <span className="admin-stat-value">{tenants.length}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Active Licenses</span>
          <span className="admin-stat-value" style={{ color: '#059669' }}>{activeCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Pending / Suspended</span>
          <span className="admin-stat-value" style={{ color: '#dc2626' }}>{tenants.length - activeCount}</span>
        </div>
      </div>

      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Building2 size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Restaurant Businesses ({tenants.length})</h2>
          </div>

          <div style={{ position: 'relative', width: '240px' }}>
            <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
            <input
              type="text"
              placeholder="Search business, owner…"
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
                <th>Customer ID</th>
                <th>Business Name</th>
                <th>Owner & Contact</th>
                <th>License Expiry</th>
                <th>Status</th>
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
                    No registered restaurant businesses found.
                  </td>
                </tr>
              ) : (
                filtered.map((t) => (
                  <tr key={t.id}>
                    <td>
                      <span className="code-chip">{t.customerId || t.id}</span>
                    </td>
                    <td>
                      <span style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                        {t.businessName}
                      </span>
                    </td>
                    <td>
                      <div style={{ fontWeight: 600 }}>{t.ownerName}</div>
                      <div style={{ fontSize: '12px', color: 'var(--text-muted)' }}>{t.email} · {t.phone}</div>
                    </td>
                    <td>
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: '5px' }}>
                        <Calendar size={13} style={{ color: 'var(--text-muted)' }} />
                        <span>{t.expirationDate || 'Never'}</span>
                      </div>
                    </td>
                    <td>
                      <button
                        onClick={() => handleToggleStatus(t)}
                        className={`badge-pill badge-${t.status === 'Accepted' ? 'success' : 'danger'}`}
                        style={{ border: 'none', cursor: 'pointer' }}
                        title="Click to toggle Active / Suspended status"
                      >
                        {t.status === 'Accepted' ? 'Active' : 'Suspended'}
                      </button>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <Link
                        to={`/admin/email-settings?businessId=${t.id}`}
                        className="admin-btn admin-btn-secondary admin-btn-sm"
                        style={{ textDecoration: 'none' }}
                      >
                        <Mail size={13} />
                        <span>Email Config</span>
                      </Link>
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

export default SuperAdminDashboard;
