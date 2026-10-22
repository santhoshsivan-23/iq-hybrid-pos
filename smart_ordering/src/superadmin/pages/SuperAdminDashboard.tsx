import React, { useState, useEffect } from 'react';
import { Link } from 'react-router-dom';
import {
  Building2,
  ShieldCheck,
  Search,
  Mail,
  CheckCircle,
  XCircle,
  Clock,
  RefreshCw,
  Monitor,
  ShoppingBag,
  DollarSign,
  ArrowUpRight,
  Sliders,
} from 'lucide-react';
import {
  superAdminService,
  BusinessSummary,
  DashboardOverviewMetrics,
} from '@/services/superAdminService';

export const SuperAdminDashboard: React.FC = () => {
  const [metrics, setMetrics] = useState<DashboardOverviewMetrics>({
    total_businesses: 0,
    active_businesses: 0,
    inactive_businesses: 0,
    recent_businesses: 0,
    total_terminals: 0,
    total_orders: 0,
    total_revenue: 0,
  });
  const [businesses, setBusinesses] = useState<BusinessSummary[]>([]);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);

  const loadData = async () => {
    try {
      const [m, b] = await Promise.all([
        superAdminService.getDashboardOverview(),
        superAdminService.getBusinesses(),
      ]);
      setMetrics(m);
      setBusinesses(b);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load super admin dashboard data:', err);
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
      {/* Top Action Bar */}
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
            System Platform Overview
          </h1>
          <p style={{ fontSize: '13px', color: '#94a3b8', margin: '4px 0 0 0' }}>
            Multi-tenant control center, aggregated KPIs, and centralized configurations
          </p>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <button
            onClick={handleRefresh}
            disabled={refreshing}
            className="sa-btn sa-btn-secondary"
          >
            <RefreshCw size={15} className={refreshing ? 'animate-spin' : ''} />
            <span>{refreshing ? 'Refreshing...' : 'Refresh'}</span>
          </button>

          <Link
            to="/superadmin/email-settings"
            className="sa-btn sa-btn-primary"
          >
            <Mail size={16} />
            <span>Central Email Settings</span>
          </Link>
        </div>
      </div>

      {/* KPI Metrics Grid */}
      <div className="sa-metrics-grid">
        <div className="sa-metric-card">
          <div className="sa-metric-icon" style={{ background: 'rgba(99, 102, 241, 0.15)', color: '#818cf8' }}>
            <Building2 size={26} />
          </div>
          <div>
            <div className="sa-metric-value">{metrics.total_businesses}</div>
            <div className="sa-metric-label">Total Businesses</div>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon" style={{ background: 'rgba(16, 185, 129, 0.15)', color: '#34d399' }}>
            <CheckCircle size={26} />
          </div>
          <div>
            <div className="sa-metric-value">{metrics.active_businesses}</div>
            <div className="sa-metric-label">Active Tenants</div>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon" style={{ background: 'rgba(59, 130, 246, 0.15)', color: '#60a5fa' }}>
            <Monitor size={26} />
          </div>
          <div>
            <div className="sa-metric-value">{metrics.total_terminals}</div>
            <div className="sa-metric-label">Connected Terminals</div>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon" style={{ background: 'rgba(239, 68, 68, 0.15)', color: '#f87171' }}>
            <ShoppingBag size={26} />
          </div>
          <div>
            <div className="sa-metric-value">{metrics.total_orders}</div>
            <div className="sa-metric-label">Total Orders Rung</div>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon" style={{ background: 'rgba(245, 158, 11, 0.15)', color: '#fbbf24' }}>
            <DollarSign size={26} />
          </div>
          <div>
            <div className="sa-metric-value">
              ${Number(metrics.total_revenue || 0).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
            </div>
            <div className="sa-metric-label">Platform Gross Sales</div>
          </div>
        </div>
      </div>

      {/* Business Tenants Section */}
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
          <div>
            <h3 style={{ fontSize: '17px', fontWeight: 800, color: '#ffffff', margin: 0 }}>
              Registered Business Tenants
            </h3>
            <p style={{ fontSize: '12px', color: '#94a3b8', margin: '4px 0 0 0' }}>
              Manage licensing, status, and tenant permissions
            </p>
          </div>

          <div style={{ position: 'relative', width: '280px' }}>
            <Search size={16} style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
            <input
              type="text"
              placeholder="Search business, owner, ID..."
              className="sa-input"
              style={{ paddingLeft: '38px', paddingRight: '12px', height: '38px', fontSize: '13px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: '#94a3b8' }}>
            Loading platform tenants...
          </div>
        ) : filtered.length === 0 ? (
          <div style={{ padding: '40px', textAlign: 'center', color: '#94a3b8' }}>
            No business tenants found matching "{search}".
          </div>
        ) : (
          <div style={{ overflowX: 'auto' }}>
            <table className="sa-table">
              <thead>
                <tr>
                  <th>Business ID</th>
                  <th>Restaurant & Owner</th>
                  <th>Contact Info</th>
                  <th>Terminals</th>
                  <th>Orders</th>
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
                        <span style={{ fontWeight: 700, color: '#38bdf8' }}>
                          {b.total_terminals ?? b.terminal_count ?? 1} POS
                        </span>
                      </td>
                      <td>
                        <span style={{ fontWeight: 700, color: '#f59e0b' }}>
                          {b.total_orders ?? b.order_count ?? 0}
                        </span>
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
                            <span>Email</span>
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

export default SuperAdminDashboard;
