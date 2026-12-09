import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  FaArrowsRotate,
  FaBarcode,
  FaBolt,
  FaBoxesStacked,
  FaCalendarCheck,
  FaCalendarPlus,
  FaChartPie,
  FaCheck,
  FaCircleCheck,
  FaCircleInfo,
  FaCirclePause,
  FaCircleXmark,
  FaCubesStacked,
  FaDesktop,
  FaEnvelope,
  FaEye,
  FaFloppyDisk,
  FaKey,
  FaLocationDot,
  FaLock,
  FaMagnifyingGlass,
  FaMobileScreenButton,
  FaPause,
  FaPercent,
  FaPlay,
  FaPrint,
  FaReceipt,
  FaRegFolderOpen,
  FaShieldHalved,
  FaStore,
  FaUtensils,
} from 'react-icons/fa6';
import { SuperAdminApi } from './superAdminApi';

const MODULE_ITEMS = [
  {
    key: 'module_dine_in',
    title: 'Dine-In Module',
    desc: 'Floor plan, table layout management, and dine-in order handling.',
    icon: FaUtensils,
    iconStyle: {
      background: 'rgba(245, 158, 11, 0.15)',
      color: '#f59e0b',
      borderColor: 'rgba(245, 158, 11, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_quick_sale',
    title: 'Quick Sale Module',
    desc: 'Core fast cash checkout and direct counter sale operations.',
    icon: FaBolt,
    iconStyle: {
      background: 'rgba(16, 185, 129, 0.15)',
      color: '#10b981',
      borderColor: 'rgba(16, 185, 129, 0.3)',
    },
    locked: true,
  },
  {
    key: 'module_analytics_dashboard',
    title: 'Analytics Dashboard',
    desc: 'Real-time revenue telemetry, metrics, hourly sales charts, and reporting.',
    icon: FaChartPie,
    iconStyle: {
      background: 'rgba(59, 130, 246, 0.15)',
      color: '#3b82f6',
      borderColor: 'rgba(59, 130, 246, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_printers',
    title: 'Printers Configuration',
    desc: 'Configure thermal receipt printers, kitchen printers, and printer routing.',
    icon: FaPrint,
    iconStyle: {
      background: 'rgba(139, 92, 246, 0.15)',
      color: '#8b5cf6',
      borderColor: 'rgba(139, 92, 246, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_barcode',
    title: 'Barcode Management',
    desc: 'Product barcode scanning, hardware barcode scanner support, and SKU lookup.',
    icon: FaBarcode,
    iconStyle: {
      background: 'rgba(236, 72, 153, 0.15)',
      color: '#ec4899',
      borderColor: 'rgba(236, 72, 153, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_email_configuration',
    title: 'Email Configuration',
    desc: 'Automated shift end Z-Report emails, OAuth sender settings, and alerts.',
    icon: FaEnvelope,
    iconStyle: {
      background: 'rgba(14, 165, 233, 0.15)',
      color: '#0ea5e9',
      borderColor: 'rgba(14, 165, 233, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_stock_management',
    title: 'Stock Management',
    desc: 'Inventory management, live stock deductions, and low stock warnings.',
    icon: FaBoxesStacked,
    iconStyle: {
      background: 'rgba(20, 184, 166, 0.15)',
      color: '#14b8a6',
      borderColor: 'rgba(20, 184, 166, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_smart_ordering',
    title: 'Smart Ordering',
    desc: 'Table QR ordering, customer self-service menu, and real-time smart order dispatching.',
    icon: FaMobileScreenButton,
    iconStyle: {
      background: 'rgba(16, 185, 129, 0.15)',
      color: '#10b981',
      borderColor: 'rgba(16, 185, 129, 0.3)',
    },
    locked: false,
  },
  {
    key: 'module_sales_commission',
    title: 'Sales Commission Module',
    desc: 'Staff sales commission dashboard, rule groups, and automated order commission tracking.',
    icon: FaPercent,
    iconStyle: {
      background: 'rgba(34, 197, 94, 0.15)',
      color: '#22c55e',
      borderColor: 'rgba(34, 197, 94, 0.3)',
    },
    locked: false,
  },
];

function extractModules(obj) {
  return {
    module_dine_in: Boolean(obj?.module_dine_in),
    module_quick_sale: true,
    module_analytics_dashboard: Boolean(obj?.module_analytics_dashboard),
    module_printers: Boolean(obj?.module_printers),
    module_barcode: Boolean(obj?.module_barcode),
    module_email_configuration: Boolean(obj?.module_email_configuration),
    module_stock_management: Boolean(obj?.module_stock_management),
    module_smart_ordering: Boolean(obj?.module_smart_ordering),
    module_sales_commission: Boolean(obj?.module_sales_commission),
  };
}

function renewalStatusPillClass(status) {
  switch (String(status || 'None').toLowerCase()) {
    case 'approved':
      return 'status-approved';
    case 'pending':
      return 'status-pending';
    case 'rejected':
      return 'status-rejected';
    default:
      return 'status-none';
  }
}

function formatLocationAddress(loc) {
  const parts = [loc?.address || loc?.addr_line1, loc?.addr_line2, loc?.city, loc?.state, loc?.postal_code, loc?.country]
    .map((s) => (s || '').trim())
    .filter(Boolean);
  return parts.length > 0 ? parts.join(', ') : '—';
}

function LocationConfigCard({ businessId, index, location, onLocationSynced, showToast }) {
  const [modules, setModules] = useState(() => extractModules(location));
  const [expDateInput, setExpDateInput] = useState(location.expiration_date || '');
  const [renewalDateInput, setRenewalDateInput] = useState(location.renewal_date || '');
  const [renewalStatusInput, setRenewalStatusInput] = useState(location.renewal_status || 'None');
  const [savingModules, setSavingModules] = useState(false);
  const [updatingField, setUpdatingField] = useState(null);

  useEffect(() => {
    setModules(extractModules(location));
    setExpDateInput(location.expiration_date || '');
    setRenewalDateInput(location.renewal_date || '');
    setRenewalStatusInput(location.renewal_status || 'None');
  }, [location]);

  const isLocActive = String(location.status || 'Active') === 'Active';

  const sendRenewalPatch = async (field, bodyPayload, successMessage) => {
    setUpdatingField(field);
    try {
      const data = await SuperAdminApi.patch(
        `/api/superadmin/businesses/${businessId}/locations/${location.id}/renewal`,
        bodyPayload
      );
      if (data.expiration_date !== undefined) setExpDateInput(data.expiration_date || '');
      if (data.renewal_date !== undefined) setRenewalDateInput(data.renewal_date || '');
      if (data.renewal_status !== undefined) setRenewalStatusInput(data.renewal_status || 'None');

      onLocationSynced(location.id, {
        expiration_date: data.expiration_date || null,
        renewal_date: data.renewal_date || null,
        renewal_status: data.renewal_status || 'None',
      });
      showToast(successMessage);
    } catch (err) {
      showToast(err.message || 'Failed to update license configuration.', 'error');
    } finally {
      setUpdatingField(null);
    }
  };

  const handleSaveLocationModules = async () => {
    const payload = { ...modules, module_quick_sale: true };
    setSavingModules(true);
    try {
      const res = await SuperAdminApi.patch(
        `/api/superadmin/businesses/${businessId}/locations/${location.id}/modules`,
        payload
      );
      onLocationSynced(location.id, payload);
      showToast(res.message || `Module configuration for "${location.name}" saved successfully!`);
    } catch (err) {
      showToast(err.message || 'Failed to save module configuration.', 'error');
    } finally {
      setSavingModules(false);
    }
  };

  return (
    <div className="sa-location-card">
      <div className="sa-location-card-header">
        <div className="sa-location-card-title-group">
          <div className="sa-location-card-icon">
            <FaLocationDot />
          </div>
          <div>
            <div className="sa-location-card-name">
              <span>
                {index + 1}. {location.name || `Location #${location.id}`}
              </span>
              {location.is_default ? (
                <span className="sa-location-default-badge">Default Location</span>
              ) : null}
            </div>
            <div style={{ fontSize: 11.5, color: 'var(--sa-text-muted)', marginTop: 2 }}>
              Code:{' '}
              <span className="sa-biz-id-tag" style={{ padding: '1px 5px', fontSize: 10.5 }}>
                {location.location_code || 'N/A'}
              </span>{' '}
              &bull; Location ID: #{location.id}
            </div>
          </div>
        </div>
        <span className={`sa-badge-pill ${isLocActive ? 'sa-badge-active' : 'sa-badge-inactive'}`}>
          {isLocActive ? <FaCircleCheck /> : <FaCircleXmark />}
          <span>{location.status || 'Active'}</span>
        </span>
      </div>

      <div className="sa-location-card-body">
        {/* 1. Location Information */}
        <div className="sa-location-subsection">
          <div className="sa-modal-section-title">
            <FaStore style={{ color: '#38bdf8' }} />
            <span>Location Information</span>
          </div>
          <div className="sa-biz-info-grid">
            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">Location Email</span>
              <span className="sa-biz-info-value">{location.email || '—'}</span>
            </div>
            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">Location Phone</span>
              <span className="sa-biz-info-value">{location.phone || '—'}</span>
            </div>
            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">Address / Region</span>
              <span className="sa-biz-info-value">{formatLocationAddress(location)}</span>
            </div>
            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">Timezone &amp; Totals</span>
              <span className="sa-biz-info-value">
                {location.timezone || 'UTC'} &bull;{' '}
                <span style={{ color: '#38bdf8' }}>{location.terminal_count || 0} Terminals</span>{' '}
                &bull;{' '}
                <span style={{ color: '#34d399' }}>{location.staff_count || 0} Staff</span>{' '}
                &bull;{' '}
                <span style={{ color: '#a78bfa' }}>{location.order_count || 0} Orders</span>
              </span>
            </div>
          </div>
        </div>

        {/* 2. License Configuration */}
        <div className="sa-location-subsection">
          <div className="sa-location-subsection-header">
            <div className="sa-modal-section-title">
              <FaKey style={{ color: '#f59e0b' }} />
              <span>License Configuration</span>
            </div>
            <span className={`sa-renewal-pill ${renewalStatusPillClass(location.renewal_status)}`}>
              Renewal: {location.renewal_status || 'None'}
            </span>
          </div>
          <div className="sa-biz-info-grid">
            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">License Expiration Date</span>
              <div className="sa-date-row">
                <input
                  type="date"
                  className="sa-date-input"
                  value={expDateInput}
                  onChange={(e) => setExpDateInput(e.target.value)}
                />
                <button
                  type="button"
                  className="sa-date-update-btn"
                  style={{ background: '#f59e0b' }}
                  disabled={updatingField !== null}
                  onClick={() => {
                    if (!expDateInput) {
                      showToast('Please select a valid expiration date.', 'error');
                      return;
                    }
                    sendRenewalPatch(
                      'exp',
                      { expiration_date: expDateInput },
                      'Location expiration date updated successfully!'
                    );
                  }}
                >
                  {updatingField === 'exp' ? (
                    <span className="sa-spinner" style={{ width: 12, height: 12, borderWidth: 1.5 }} />
                  ) : (
                    <>
                      <FaCalendarCheck />
                      <span>Update</span>
                    </>
                  )}
                </button>
              </div>
            </div>

            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">License Renewal Date</span>
              <div className="sa-date-row">
                <input
                  type="date"
                  className="sa-date-input"
                  value={renewalDateInput}
                  onChange={(e) => setRenewalDateInput(e.target.value)}
                />
                <button
                  type="button"
                  className="sa-date-update-btn"
                  style={{ background: '#6366f1' }}
                  disabled={updatingField !== null}
                  onClick={() => {
                    if (!renewalDateInput) {
                      showToast('Please select a valid renewal date.', 'error');
                      return;
                    }
                    sendRenewalPatch(
                      'renewal',
                      { renewal_date: renewalDateInput },
                      'Location renewal date updated successfully!'
                    );
                  }}
                >
                  {updatingField === 'renewal' ? (
                    <span className="sa-spinner" style={{ width: 12, height: 12, borderWidth: 1.5 }} />
                  ) : (
                    <>
                      <FaArrowsRotate />
                      <span>Update</span>
                    </>
                  )}
                </button>
              </div>
            </div>

            <div className="sa-biz-info-item">
              <span className="sa-biz-info-label">Renewal Status</span>
              <div className="sa-date-row">
                <select
                  className="sa-status-select"
                  value={renewalStatusInput}
                  onChange={(e) => setRenewalStatusInput(e.target.value)}
                >
                  <option value="None">None</option>
                  <option value="Pending">Pending</option>
                  <option value="Approved">Approved</option>
                  <option value="Rejected">Rejected</option>
                </select>
                <button
                  type="button"
                  className="sa-date-update-btn"
                  style={{ background: '#10b981' }}
                  disabled={updatingField !== null}
                  onClick={() =>
                    sendRenewalPatch(
                      'status',
                      { renewal_status: renewalStatusInput },
                      'Location renewal status updated successfully!'
                    )
                  }
                >
                  {updatingField === 'status' ? (
                    <span className="sa-spinner" style={{ width: 12, height: 12, borderWidth: 1.5 }} />
                  ) : (
                    <>
                      <FaCheck />
                      <span>Update</span>
                    </>
                  )}
                </button>
              </div>
            </div>
          </div>
        </div>

        {/* 3. POS Module Configuration */}
        <div className="sa-location-subsection">
          <div className="sa-location-subsection-header">
            <div>
              <div className="sa-modal-section-title">
                <FaCubesStacked style={{ color: '#10b981' }} />
                <span>POS Module Configuration</span>
              </div>
              <div className="sa-modal-section-desc">
                Enable or disable feature modules independently for {location.name || 'this location'}.
              </div>
            </div>
            <button
              type="button"
              className="sa-btn-save-modules"
              style={{ padding: '7px 14px', fontSize: 12.5 }}
              disabled={savingModules}
              onClick={handleSaveLocationModules}
            >
              {savingModules ? (
                <>
                  <span className="sa-spinner" style={{ width: 12, height: 12, borderWidth: 1.5 }} />{' '}
                  Saving...
                </>
              ) : (
                <>
                  <FaFloppyDisk />
                  <span>Save Modules</span>
                </>
              )}
            </button>
          </div>

          <div className="sa-module-config-list">
            {MODULE_ITEMS.map((mod) => {
              const Icon = mod.icon;
              const checked = mod.locked ? true : Boolean(modules[mod.key]);
              return (
                <div
                  key={mod.key}
                  className={`sa-module-config-card ${mod.locked ? 'is-locked' : ''}`}
                >
                  <div className="sa-mod-card-left">
                    <div className="sa-mod-icon-box" style={mod.iconStyle}>
                      <Icon />
                    </div>
                    <div>
                      <div className="sa-mod-title">
                        <span>{mod.title}</span>
                        {mod.locked ? (
                          <span className="sa-badge-locked">
                            <FaLock /> Locked &bull; Always Enabled
                          </span>
                        ) : null}
                      </div>
                      <div className="sa-mod-desc">{mod.desc}</div>
                    </div>
                  </div>
                  <label
                    className="sa-toggle-switch"
                    title={
                      mod.locked
                        ? 'Quick Sale must remain enabled and locked'
                        : `Toggle ${mod.title}`
                    }
                  >
                    <input
                      type="checkbox"
                      checked={checked}
                      disabled={mod.locked}
                      onChange={(e) =>
                        setModules((prev) => ({
                          ...prev,
                          [mod.key]: e.target.checked,
                        }))
                      }
                    />
                    <span className="sa-slider" />
                  </label>
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}

export default function SuperAdminDashboardPage({ showToast, confirmAction }) {
  const [overview, setOverview] = useState(null);
  const [businesses, setBusinesses] = useState([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [loadError, setLoadError] = useState('');
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('all');
  const [togglingId, setTogglingId] = useState(null);

  // Modal state
  const [modalBusiness, setModalBusiness] = useState(null);
  const [modalLocations, setModalLocations] = useState([]);
  const [loadingModalLocations, setLoadingModalLocations] = useState(false);

  const loadData = useCallback(async ({ isRefresh = false } = {}) => {
    if (isRefresh) setRefreshing(true);
    try {
      const [ovRes, bizRes] = await Promise.all([
        SuperAdminApi.get('/api/superadmin/overview'),
        SuperAdminApi.get('/api/superadmin/businesses'),
      ]);
      setLoadError('');
      if (ovRes?.overview) setOverview(ovRes.overview);
      if (Array.isArray(bizRes?.businesses)) {
        setBusinesses(bizRes.businesses);
      } else {
        setBusinesses([]);
        setLoadError('Failed to load businesses from server.');
      }
    } catch (err) {
      setLoadError(err.message || 'Could not connect to database server.');
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, []);

  useEffect(() => {
    let cancelled = false;
    Promise.all([
      SuperAdminApi.get('/api/superadmin/overview'),
      SuperAdminApi.get('/api/superadmin/businesses'),
    ])
      .then(([ovRes, bizRes]) => {
        if (cancelled) return;
        setLoadError('');
        if (ovRes?.overview) setOverview(ovRes.overview);
        if (Array.isArray(bizRes?.businesses)) {
          setBusinesses(bizRes.businesses);
        } else {
          setBusinesses([]);
          setLoadError('Failed to load businesses from server.');
        }
      })
      .catch((err) => {
        if (!cancelled) {
          setLoadError(err.message || 'Could not connect to database server.');
        }
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  // Escape closes Business Details modal
  useEffect(() => {
    if (!modalBusiness) return;
    const onKey = (e) => {
      if (e.key === 'Escape') {
        setModalBusiness(null);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [modalBusiness]);

  const filteredBusinesses = useMemo(() => {
    const query = search.trim().toLowerCase();
    return businesses.filter((b) => {
      const matchStatus =
        statusFilter === 'all' ||
        (b.status && b.status.toLowerCase() === statusFilter.toLowerCase());
      if (!matchStatus) return false;
      if (!query) return true;

      return (
        (b.company_name || '').toLowerCase().includes(query) ||
        (b.business_id || '').toLowerCase().includes(query) ||
        (b.owner_name || '').toLowerCase().includes(query) ||
        (b.email || '').toLowerCase().includes(query) ||
        (b.industry || '').toLowerCase().includes(query)
      );
    });
  }, [businesses, search, statusFilter]);

  const syncLocationInState = useCallback((bizId, locId, patch) => {
    const updateLocs = (list) =>
      Array.isArray(list)
        ? list.map((l) => (Number(l.id) === Number(locId) ? { ...l, ...patch } : l))
        : list;

    setBusinesses((prev) =>
      prev.map((item) =>
        String(item.id) === String(bizId)
          ? { ...item, locations: updateLocs(item.locations) }
          : item
      )
    );
    setModalLocations((prev) => updateLocs(prev));
    setModalBusiness((prev) =>
      prev && String(prev.id) === String(bizId)
        ? { ...prev, locations: updateLocs(prev.locations) }
        : prev
    );
  }, []);

  const openDetailsModal = async (biz) => {
    setModalBusiness(biz);
    const cachedLocs = Array.isArray(biz.locations) ? biz.locations : [];
    setModalLocations(cachedLocs);
    setLoadingModalLocations(!Array.isArray(biz.locations));

    try {
      const res = await SuperAdminApi.get(`/api/superadmin/businesses/${biz.id}`);
      if (res?.business) {
        const freshLocs = Array.isArray(res.locations)
          ? res.locations
          : res.business.locations || [];
        const freshBiz = { ...res.business, locations: freshLocs };
        setBusinesses((prev) =>
          prev.map((item) => (String(item.id) === String(biz.id) ? { ...item, ...freshBiz } : item))
        );
        setModalBusiness(freshBiz);
        setModalLocations(freshLocs);
      }
    } catch {
      // Keep cached row data if background re-fetch fails
    } finally {
      setLoadingModalLocations(false);
    }
  };

  const handleToggleStatus = async (biz) => {
    const nextStatus = biz.status === 'Active' ? 'Inactive' : 'Active';
    const name = biz.company_name || biz.business_id;
    const confirmed = await confirmAction({
      title: `${nextStatus === 'Active' ? 'Activate' : 'Deactivate'} Business?`,
      message: `Are you sure you want to set status of "${name}" to ${nextStatus}?`,
      confirmLabel: nextStatus === 'Active' ? 'Activate' : 'Deactivate',
      danger: nextStatus === 'Inactive',
    });
    if (!confirmed) return;

    setTogglingId(biz.id);
    try {
      await SuperAdminApi.patch(`/api/superadmin/businesses/${biz.id}/status`, {
        status: nextStatus,
      });
      await loadData();
      showToast(`Status of "${name}" updated to ${nextStatus}.`);
    } catch (err) {
      showToast(err.message || 'Failed to update business status.', 'error');
    } finally {
      setTogglingId(null);
    }
  };

  return (
    <>
      <div className="sa-page-title-row">
        <h1 className="sa-page-title">Platform Business Directory</h1>
        <p className="sa-page-subtitle">
          Real-time management, live telemetry, and business module configuration across all onboarded restaurants
        </p>
      </div>

      {/* Live Metric Cards */}
      <div className="sa-metrics-grid">
        <div className="sa-metric-card">
          <div className="sa-metric-icon-box sa-icon-emerald">
            <FaStore />
          </div>
          <div className="sa-metric-info">
            <span className="sa-metric-label">Total Businesses</span>
            <span className="sa-metric-value">
              {overview ? Number(overview.total_businesses || 0).toLocaleString() : '--'}
            </span>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon-box sa-icon-blue">
            <FaCircleCheck />
          </div>
          <div className="sa-metric-info">
            <span className="sa-metric-label">Active Businesses</span>
            <span className="sa-metric-value" style={{ color: '#34d399' }}>
              {overview ? Number(overview.active_businesses || 0).toLocaleString() : '--'}
            </span>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon-box sa-icon-amber">
            <FaCirclePause />
          </div>
          <div className="sa-metric-info">
            <span className="sa-metric-label">Inactive Businesses</span>
            <span className="sa-metric-value" style={{ color: '#f87171' }}>
              {overview ? Number(overview.inactive_businesses || 0).toLocaleString() : '--'}
            </span>
          </div>
        </div>

        <div className="sa-metric-card">
          <div className="sa-metric-icon-box sa-icon-purple">
            <FaCalendarPlus />
          </div>
          <div className="sa-metric-info">
            <span className="sa-metric-label">New (Last 30 Days)</span>
            <span className="sa-metric-value" style={{ color: '#a78bfa' }}>
              {overview ? Number(overview.recent_businesses || 0).toLocaleString() : '--'}
            </span>
          </div>
        </div>
      </div>

      {/* Businesses Data Table Card */}
      <div className="sa-table-card">
        <div className="sa-table-toolbar">
          <div className="sa-table-heading">
            <span>Registered Businesses Directory</span>
            <span className="sa-stat-pill">
              {loading
                ? 'Loading...'
                : `${filteredBusinesses.length} of ${businesses.length} businesses`}
            </span>
          </div>
          <div className="sa-table-actions">
            <div className="sa-search-input-box">
              <span className="sa-search-icon">
                <FaMagnifyingGlass />
              </span>
              <input
                type="text"
                className="sa-search-input"
                placeholder="Search by business, ID, email..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>

            <select
              className="sa-filter-select"
              value={statusFilter}
              onChange={(e) => setStatusFilter(e.target.value)}
            >
              <option value="all">All Statuses</option>
              <option value="Active">Active Only</option>
              <option value="Inactive">Inactive Only</option>
            </select>

            <button
              type="button"
              className="sa-btn-logout sa-btn-refresh"
              onClick={() => loadData({ isRefresh: true })}
              disabled={refreshing}
            >
              <FaArrowsRotate className={refreshing ? 'sa-spin' : ''} />
              <span>Refresh</span>
            </button>
          </div>
        </div>

        <div className="sa-table-responsive">
          <table className="sa-table">
            <thead>
              <tr>
                <th>Business ID</th>
                <th>Company / Business Name</th>
                <th>Industry / Type</th>
                <th>Owner &amp; Contact</th>
                <th style={{ textAlign: 'center' }}>Locations</th>
                <th style={{ textAlign: 'center' }}>Terminals</th>
                <th style={{ textAlign: 'center' }}>Orders</th>
                <th>Status</th>
                <th style={{ textAlign: 'center' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={9} className="sa-empty-state">
                    <span className="sa-spinner" />
                    <p style={{ marginTop: 12 }}>Loading live business directory...</p>
                  </td>
                </tr>
              ) : loadError ? (
                <tr>
                  <td colSpan={9} className="sa-empty-state">
                    <FaRegFolderOpen style={{ fontSize: 32, color: '#475569', marginBottom: 10 }} />
                    <div>{loadError}</div>
                  </td>
                </tr>
              ) : filteredBusinesses.length === 0 ? (
                <tr>
                  <td colSpan={9} className="sa-empty-state">
                    <FaRegFolderOpen style={{ fontSize: 32, color: '#475569', marginBottom: 10 }} />
                    <div>No businesses found matching criteria.</div>
                  </td>
                </tr>
              ) : (
                filteredBusinesses.map((b) => {
                  const isActive = b.status === 'Active';
                  const isToggling = String(togglingId) === String(b.id);
                  const locCount = Array.isArray(b.locations) ? b.locations.length : (b.location_count || 0);
                  return (
                    <tr key={b.id}>
                      <td>
                        <span className="sa-biz-id-tag">{b.business_id || 'N/A'}</span>
                      </td>
                      <td>
                        <div className="sa-biz-name-cell">
                          <FaStore style={{ color: '#64748b', fontSize: 13 }} />
                          <span>{b.company_name || 'Unnamed Business'}</span>
                        </div>
                      </td>
                      <td>
                        <span style={{ fontSize: 12.5, color: '#cbd5e1' }}>
                          {b.industry || 'General POS'}
                        </span>
                      </td>
                      <td>
                        <div>
                          <div style={{ fontWeight: 600, color: '#f8fafc' }}>
                            {b.owner_name || 'N/A'}
                          </div>
                          <div style={{ fontSize: 11.5, color: '#94a3b8', marginTop: 2 }}>
                            {b.email || ''}
                            {b.phone ? ` • ${b.phone}` : ''}
                          </div>
                        </div>
                      </td>
                      <td style={{ textAlign: 'center' }}>
                        <span
                          className="sa-stat-pill"
                          style={{ justifyContent: 'center', fontWeight: 700, color: '#34d399' }}
                        >
                          <FaLocationDot /> {locCount}
                        </span>
                      </td>
                      <td style={{ textAlign: 'center' }}>
                        <span
                          className="sa-stat-pill"
                          style={{ justifyContent: 'center', fontWeight: 700, color: '#38bdf8' }}
                        >
                          <FaDesktop /> {b.terminal_count || 0}
                        </span>
                      </td>
                      <td style={{ textAlign: 'center' }}>
                        <span
                          className="sa-stat-pill"
                          style={{ justifyContent: 'center', fontWeight: 700, color: '#a78bfa' }}
                        >
                          <FaReceipt /> {b.order_count || 0}
                        </span>
                      </td>
                      <td>
                        <span className={`sa-badge-pill ${isActive ? 'sa-badge-active' : 'sa-badge-inactive'}`}>
                          {isActive ? <FaCircleCheck /> : <FaCircleXmark />}
                          <span>{b.status || 'Unknown'}</span>
                        </span>
                      </td>
                      <td style={{ textAlign: 'center' }}>
                        <div className="sa-action-buttons-group">
                          <button
                            type="button"
                            className="sa-btn-view-details"
                            title="View complete business profile and configure modules"
                            onClick={() => openDetailsModal(b)}
                          >
                            <FaEye /> View Details
                          </button>

                          <button
                            type="button"
                            className={`sa-btn-action ${
                              isActive ? 'sa-btn-action-deactivate' : 'sa-btn-action-activate'
                            }`}
                            disabled={isToggling}
                            title="Change business account status"
                            onClick={() => handleToggleStatus(b)}
                          >
                            {isToggling ? (
                              <>
                                <span
                                  className="sa-spinner"
                                  style={{ width: 12, height: 12, borderWidth: 1.5 }}
                                />{' '}
                                Updating...
                              </>
                            ) : (
                              <>
                                {isActive ? <FaPause /> : <FaPlay />}
                                <span>{isActive ? 'Deactivate' : 'Activate'}</span>
                              </>
                            )}
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>
      </div>

      {/* Business Details & Module Configuration Modal */}
      {modalBusiness ? (
        <div
          className="sa-modal-overlay"
          onClick={(e) => {
            if (e.target === e.currentTarget) setModalBusiness(null);
          }}
        >
          <div className="sa-modal-card sa-modal-card-lg">
            <div className="sa-modal-header">
              <div className="sa-modal-title-box">
                <div className="sa-modal-icon">
                  <FaStore />
                </div>
                <div>
                  <div className="sa-modal-title">
                    {modalBusiness.company_name ||
                      modalBusiness.business_name ||
                      modalBusiness.business_id ||
                      'Business'}{' '}
                    — Details
                  </div>
                  <div className="sa-modal-subtitle">
                    Review business profile information and configure active POS modules
                  </div>
                </div>
              </div>
              <button
                type="button"
                className="sa-modal-close-btn"
                aria-label="Close dialog"
                onClick={() => setModalBusiness(null)}
              >
                &times;
              </button>
            </div>

            <div className="sa-modal-body">
              {/* Section 1: Business Information */}
              <div className="sa-modal-section-box">
                <div className="sa-modal-section-title">
                  <FaCircleInfo style={{ color: '#6366f1' }} />
                  <span>Business Information</span>
                </div>

                <div className="sa-biz-info-grid">
                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Business Name</span>
                    <span className="sa-biz-info-value">
                      {modalBusiness.company_name || modalBusiness.business_name || 'N/A'}
                    </span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Business ID</span>
                    <span className="sa-biz-info-value">
                      <span className="sa-biz-id-tag">{modalBusiness.business_id || 'N/A'}</span>
                    </span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Owner Name</span>
                    <span className="sa-biz-info-value">
                      {modalBusiness.owner_name || modalBusiness.username || 'N/A'}
                    </span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Email Address</span>
                    <span className="sa-biz-info-value">{modalBusiness.email || 'N/A'}</span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Phone Number</span>
                    <span className="sa-biz-info-value">{modalBusiness.phone || 'N/A'}</span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Business Status</span>
                    <span className="sa-biz-info-value">
                      <span
                        className={`sa-badge-pill ${
                          modalBusiness.status === 'Active' ? 'sa-badge-active' : 'sa-badge-inactive'
                        }`}
                      >
                        {modalBusiness.status === 'Active' ? <FaCircleCheck /> : <FaCircleXmark />}
                        <span>{modalBusiness.status || 'Unknown'}</span>
                      </span>
                    </span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Industry / Type</span>
                    <span className="sa-biz-info-value">
                      {modalBusiness.industry || modalBusiness.business_type || 'General POS'}
                    </span>
                  </div>

                  <div className="sa-biz-info-item">
                    <span className="sa-biz-info-label">Business Overview</span>
                    <span className="sa-biz-info-value">
                      <span style={{ color: '#34d399', fontWeight: 700 }}>
                        <FaLocationDot style={{ marginRight: 4 }} />
                        {modalLocations.length || modalBusiness.location_count || 0} Locations
                      </span>{' '}
                      &bull;{' '}
                      <span style={{ color: '#38bdf8', fontWeight: 700 }}>
                        <FaDesktop style={{ marginRight: 4 }} />
                        {modalBusiness.terminal_count || modalBusiness.total_terminals || 0} Terminals
                      </span>{' '}
                      &bull;{' '}
                      <span style={{ color: '#a78bfa', fontWeight: 700 }}>
                        <FaReceipt style={{ marginRight: 4 }} />
                        {modalBusiness.order_count || modalBusiness.total_orders || 0} Orders
                      </span>
                    </span>
                  </div>
                </div>
              </div>

              {/* Section 2+: Dynamic Per-Location Cards */}
              <div className="sa-location-cards-list">
                {loadingModalLocations ? (
                  <div className="sa-modal-section-box" style={{ textAlign: 'center', color: 'var(--sa-text-muted)' }}>
                    <span className="sa-spinner" />
                    <p style={{ marginTop: 10 }}>Loading location configurations...</p>
                  </div>
                ) : modalLocations.length === 0 ? (
                  <div className="sa-modal-section-box" style={{ textAlign: 'center', color: 'var(--sa-text-muted)' }}>
                    No locations registered for this business yet.
                  </div>
                ) : (
                  modalLocations.map((loc, idx) => (
                    <LocationConfigCard
                      key={loc.id}
                      businessId={modalBusiness.id}
                      index={idx}
                      location={loc}
                      showToast={showToast}
                      onLocationSynced={(locId, patch) =>
                        syncLocationInState(modalBusiness.id, locId, patch)
                      }
                    />
                  ))
                )}
              </div>
            </div>

            <div className="sa-modal-footer">
              <div className="sa-footer-left">
                <span style={{ fontSize: 12, color: 'var(--sa-text-dark)' }}>
                  <FaShieldHalved style={{ color: '#64748b', marginRight: 5 }} />
                  Each location maintains independent license dates and POS module settings.
                </span>
              </div>
              <div className="sa-footer-right">
                <button
                  type="button"
                  className="sa-btn-cancel-modal"
                  onClick={() => setModalBusiness(null)}
                >
                  Close
                </button>
              </div>
            </div>
          </div>
        </div>
      ) : null}
    </>
  );
}
