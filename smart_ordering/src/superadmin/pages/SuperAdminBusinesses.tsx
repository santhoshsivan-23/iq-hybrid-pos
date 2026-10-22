import React, { useState, useEffect } from 'react';
import { Link } from 'react-router-dom';
import {
  Building2,
  Search,
  Mail,
  CheckCircle,
  XCircle,
  Calendar,
  Monitor,
  Users,
  RefreshCw,
  ExternalLink,
} from 'lucide-react';
import { superAdminService, BusinessSummary } from '@/services/superAdminService';

export const SuperAdminBusinesses: React.FC = () => {
  const [businesses, setBusinesses] = useState<BusinessSummary[]>([]);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<'All' | 'Active' | 'Inactive'>('All');
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);

  const loadData = async () => {
    try {
      const list = await superAdminService.getBusinesses();
      setBusinesses(list);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load businesses:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, []);

  const handleRefresh = async () => {
    setRefreshing(true);
    await loadData();
    setRefreshing(false);
  };

  const handleToggleStatus = async (b: BusinessSummary) => {
    const nextStatus = b.status === 'Active' || b.status === 'Accepted' ? 'Inactive' : 'Active';
    setBusinesses((prev) =>
      prev.map((item) => (item.id === b.id ? { ...item, status: nextStatus } : item))
    );
    try {
      await superAdminService.updateBusinessStatus(b.id, nextStatus);
    } catch (err) {
      console.error('Failed to update business status:', err);
    }
  };

  const filtered = businesses.filter((b) => {
    const matchesFilter =
      filter === 'All'
        ? true
        : filter === 'Active'
        ? b.status === 'Active' || b.status === 'Accepted'
        : b.status === 'Inactive' || b.status === 'Rejected';

    if (!matchesFilter) return false;

    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return (
      b.business_name?.toLowerCase().includes(s) ||
      b.owner_name?.toLowerCase().includes(s) ||
      b.email?.toLowerCase().includes(s) ||
      String(b.business_id).toLowerCase().includes(s)
    );
  });

  return (
    <div>
      <div style={{
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        flexWrap: 'wrap',
        gap: '16px',
        marginBottom: '28px',
      }}>
        <div>
          <h1 style={{ fontSize: '26px', fontWeight: 800, color: '#ffffff', letterSpacing: '-0.5px', margin: 0 }}>
            Business Tenant Directory
          </h1>
          <p style={{ fontSize: '13px', color: '#94a3b8', margin: '4px 0 0 0' }}>
            System-wide registry of all licensed restaurants and merchant accounts
          </p>
        </div>

        <button
          onClick={handleRefresh}
          disabled={refreshing}
          className="sa-btn sa-btn-secondary"
        >
          <RefreshCw size={15} className={refreshing ? 'animate-spin' : ''} />
          <span>{refreshing ? 'Refreshing...' : 'Refresh Directory'}</span>
        </button>
      </div>

      <div className="sa-card" style={{ padding: 0, overflow: 'hidden' }}>
        <div style={{
          padding: '20px 24px',
          borderBottom: '1px solid #1e293b',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          flexWrap: 'wrap',
          gap: '16px',
        }}>
          {/* Filter Pills */}
          <div style={{ display: 'flex', gap: '8px' }}>
            {(['All', 'Active', 'Inactive'] as const).map((tab) => (
              <button
                key={tab}
                onClick={() => setFilter(tab)}
                style={{
                  padding: '7px 14px',
                  borderRadius: '8px',
                  border: '1px solid',
                  borderColor: filter === tab ? '#ef4444' : '#1e293b',
                  background: filter === tab ? 'rgba(239, 68, 68, 0.15)' : '#0b1120',
                  color: filter === tab ? '#ef4444' : '#94a3b8',
                  fontSize: '12.5px',
                  fontWeight: 700,
                  cursor: 'pointer',
                  transition: 'all 0.2s',
                }}
              >
                {tab}
              </button>
            ))}
          </div>

          <div style={{ position: 'relative', width: '280px' }}>
            <Search size={16} style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
            <input
              type="text"
              placeholder="Search directory..."
              className="sa-input"
              style={{ paddingLeft: '38px', paddingRight: '12px', height: '38px', fontSize: '13px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: '#94a3b8' }}>
            Loading business directory...
          </div>
        ) : filtered.length === 0 ? (
          <div style={{ padding: '40px', textAlign: 'center', color: '#94a3b8' }}>
            No businesses found.
          </div>
        ) : (
          <div style={{ overflowX: 'auto' }}>
            <table className="sa-table">
              <thead>
                <tr>
                  <th>Business ID</th>
                  <th>Restaurant & Owner</th>
                  <th>Contact</th>
                  <th>License Expiry</th>
                  <th>Scale</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((b) => {
                  const isActive = b.status === 'Active' || b.status === 'Accepted';
                  return (
                    <tr key={b.id || b.business_id}>
                      <td>
                        <span style={{
                          fontFamily: 'monospace',
                          fontWeight: 700,
                          fontSize: '13px',
                          color: '#f8fafc',
                          background: 'rgba(255, 255, 255, 0.05)',
                          padding: '4px 8px',
                          borderRadius: '6px',
                          border: '1px solid #1e293b',
                        }}>
                          {b.business_id}
                        </span>
                      </td>
                      <td>
                        <div style={{ fontWeight: 700, color: '#ffffff', fontSize: '14px' }}>
                          {b.business_name}
                        </div>
                        <div style={{ fontSize: '12px', color: '#94a3b8', marginTop: '2px' }}>
                          Owner: {b.owner_name || 'N/A'}
                        </div>
                      </td>
                      <td>
                        <div style={{ fontSize: '13px', color: '#e2e8f0' }}>{b.email || '—'}</div>
                        <div style={{ fontSize: '12px', color: '#64748b', marginTop: '2px' }}>{b.phone || '—'}</div>
                      </td>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', color: '#cbd5e1', fontSize: '13px' }}>
                          <Calendar size={14} style={{ color: '#94a3b8' }} />
                          <span>{b.expiration_date || '2028-12-31'}</span>
                        </div>
                      </td>
                      <td>
                        <div style={{ display: 'flex', flexDirection: 'column', gap: '2px', fontSize: '12px' }}>
                          <span style={{ color: '#38bdf8', fontWeight: 600 }}>
                            {b.total_terminals ?? b.terminal_count ?? 1} Terminals
                          </span>
                          <span style={{ color: '#94a3b8' }}>
                            {b.total_staff ?? 1} Staff Users
                          </span>
                        </div>
                      </td>
                      <td>
                        <span className={`sa-badge ${isActive ? 'sa-badge-active' : 'sa-badge-inactive'}`}>
                          {isActive ? 'Active' : 'Inactive'}
                        </span>
                      </td>
                      <td style={{ textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: '8px' }}>
                          <button
                            onClick={() => handleToggleStatus(b)}
                            className={`sa-btn ${isActive ? 'sa-btn-secondary' : 'sa-btn-success'}`}
                            style={{ padding: '6px 12px', fontSize: '12px' }}
                          >
                            {isActive ? 'Deactivate' : 'Activate'}
                          </button>

                          <Link
                            to={`/superadmin/email-settings?businessId=${b.business_id}`}
                            className="sa-btn sa-btn-secondary"
                            style={{ padding: '6px 12px', fontSize: '12px' }}
                            title="Configure Email for this Business"
                          >
                            <Mail size={13} />
                            <span>Email Config</span>
                          </Link>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};

export default SuperAdminBusinesses;
