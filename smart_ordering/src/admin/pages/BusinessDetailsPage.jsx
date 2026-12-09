import React, { useEffect, useState } from 'react';
import {
  FiActivity,
  FiBarChart2,
  FiBox,
  FiBriefcase,
  FiCalendar,
  FiCheck,
  FiCheckCircle,
  FiClock,
  FiGrid,
  FiHash,
  FiLayers,
  FiMail,
  FiPercent,
  FiPhone,
  FiPrinter,
  FiSave,
  FiSmartphone,
  FiTag,
  FiUser,
  FiZap,
} from 'react-icons/fi';
import { MdQrCodeScanner } from 'react-icons/md';
import { AdminApi, AdminLocation, useAdminLocation } from '../adminApi';
import { formatDate, useAdminFeedback } from '../adminUi';
import './BusinessDetailsPage.css';

const MODULE_DEFINITIONS = [
  {
    key: 'module_dine_in',
    name: 'Dine-In',
    desc: 'Table layout, floor plan editor, table reservations, and dine-in kitchen ticket routing.',
    locked: false,
    icon: FiGrid,
  },
  {
    key: 'module_quick_sale',
    name: 'Quick Sale',
    desc: 'Express counter sales, instant bill settlement, and rapid-checkout workflow.',
    locked: true,
    icon: FiZap,
  },
  {
    key: 'module_analytics_dashboard',
    name: 'Analytics Dashboard',
    desc: 'Real-time sales tracking, revenue charts, bestsellers, and peak-hour performance metrics.',
    locked: false,
    icon: FiBarChart2,
  },
  {
    key: 'module_printers',
    name: 'Printers',
    desc: 'Hardware printer discovery, receipt printers, and kitchen KOT printer configuration.',
    locked: false,
    icon: FiPrinter,
  },
  {
    key: 'module_barcode',
    name: 'Barcode Scanner',
    desc: 'Barcode scanning for quick item search, stock scanning, and order ticket lookup.',
    locked: false,
    icon: MdQrCodeScanner,
  },
  {
    key: 'module_email_configuration',
    name: 'Email Configuration',
    desc: 'Automated digital receipt dispatch and analytical report email delivery.',
    locked: false,
    icon: FiMail,
  },
  {
    key: 'module_stock_management',
    name: 'Stock Management',
    desc: 'Inventory level tracking, ingredient management, and low-stock threshold notifications.',
    locked: false,
    icon: FiBox,
  },
  {
    key: 'module_smart_ordering',
    name: 'Smart Ordering',
    desc: 'Table QR code ordering, customer self-service menu, and real-time smart order dispatching.',
    locked: false,
    icon: FiSmartphone,
  },
  {
    key: 'module_sales_commission',
    name: 'Sales Commission',
    desc: 'Staff sales commission dashboard, rule groups, and automated order commission tracking.',
    locked: false,
    icon: FiPercent,
  },
];

export default function BusinessDetailsPage() {
  const { toast } = useAdminFeedback();
  const {
    locations: globalLocations,
    writeLocationId,
    version: locVersion,
  } = useAdminLocation();
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [business, setBusiness] = useState(null);
  const [locations, setLocations] = useState([]);
  const [selectedLocationId, setSelectedLocationId] = useState('');
  const [expirationDate, setExpirationDate] = useState(null);
  const [superPermissions, setSuperPermissions] = useState({});
  const [selections, setSelections] = useState({});

  const loadDetails = async (locIdOverride = selectedLocationId || writeLocationId) => {
    setLoading(true);
    setError('');
    try {
      const locQuery = locIdOverride ? `?location_id=${encodeURIComponent(locIdOverride)}` : '';
      const res = await AdminApi.get(
        `/api/account/modules${locQuery}`,
        locIdOverride ? { locationId: locIdOverride } : undefined
      );
      setBusiness(res.business || null);
      if (res.location_id && !locIdOverride) {
        setSelectedLocationId(String(res.location_id));
      }
      setExpirationDate(res.expiration_date || res.business?.expiration_date || null);
      setSuperPermissions(res.super_admin_permissions || {});
      setSelections(res.customer_selections || {});
    } catch (err) {
      setError(err.message || 'Failed to load business details.');
      toast(err.message || 'Failed to load business details.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (globalLocations.length > 0) {
      setLocations(globalLocations);
    }
    const targetId = writeLocationId ? String(writeLocationId) : '';
    if (targetId) {
      setSelectedLocationId(targetId);
    }
    loadDetails(targetId);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [locVersion, writeLocationId, globalLocations.length]);

  const handleLocationChange = (nextLocId) => {
    setSelectedLocationId(nextLocId);
    if (nextLocId) {
      AdminLocation.setSelected(nextLocId);
    }
  };

  const handleToggle = (key, checked) => {
    setSelections((prev) => ({ ...prev, [key]: checked }));
  };

  const handleSave = async () => {
    setSaving(true);
    const payload = {
      ...(selectedLocationId ? { location_id: Number(selectedLocationId) } : {}),
    };
    MODULE_DEFINITIONS.forEach((mod) => {
      if (mod.locked) {
        payload[mod.key] = true;
      } else {
        const superPermitted = Boolean(superPermissions[mod.key]);
        payload[mod.key] = Boolean(superPermitted && selections[mod.key]);
      }
    });

    try {
      const res = await AdminApi.put(
        '/api/account/modules',
        payload,
        selectedLocationId ? { locationId: selectedLocationId } : undefined
      );
      setSuperPermissions(res.super_admin_permissions || superPermissions);
      setSelections(res.customer_selections || payload);
      toast('Module configuration saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save module configuration.', 'error');
    } finally {
      setSaving(false);
    }
  };

  const isStatusActive = String(business?.status || 'Active').toLowerCase() === 'active';
  const resolvedExp = business?.expiration_date || expirationDate || 'No Expiry Set';

  return (
    <div className="bd-page">
      <header className="bd-header">
        <div className="bd-header-left">
          <div className="bd-header-icon">
            <FiBriefcase />
          </div>
          <div>
            <h1>Business Details</h1>
            <p>View business profile information and configure active POS modules per location.</p>
          </div>
        </div>
        {locations.length > 0 ? (
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <label htmlFor="bd-location-select" style={{ fontSize: 13, fontWeight: 600, color: '#475569' }}>
              Location:
            </label>
            <select
              id="bd-location-select"
              value={selectedLocationId}
              onChange={(e) => handleLocationChange(e.target.value)}
              style={{
                padding: '8px 12px',
                borderRadius: 8,
                border: '1px solid #cbd5e1',
                background: '#ffffff',
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {locations.map((loc) => (
                <option key={loc.id} value={String(loc.id)}>
                  {loc.name} {loc.is_default ? '(Default)' : ''}
                </option>
              ))}
            </select>
          </div>
        ) : null}
      </header>

      {/* BUSINESS INFORMATION */}
      <section className="bd-card">
        <div className="bd-card-header">
          <div className="bd-card-title-wrap">
            <div className="bd-card-icon">
              <FiActivity />
            </div>
            <div>
              <h2>Business Information</h2>
              <p>Registered company profile and contact details.</p>
            </div>
          </div>
        </div>

        <div className="bd-info-body">
          <div className="bd-info-grid">
            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiHash />
                <span>Business ID</span>
              </div>
              <div className="bd-info-value">
                <span className="bd-id-badge">{business?.business_id || '—'}</span>
              </div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiBriefcase />
                <span>Company Name</span>
              </div>
              <div className="bd-info-value">{business?.company_name || '—'}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiUser />
                <span>Owner / Username</span>
              </div>
              <div className="bd-info-value">{business?.username || '—'}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiMail />
                <span>Email Address</span>
              </div>
              <div className="bd-info-value">{business?.email || '—'}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiPhone />
                <span>Phone Number</span>
              </div>
              <div className="bd-info-value">{business?.phone || '—'}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiTag />
                <span>Business Type</span>
              </div>
              <div className="bd-info-value">{business?.industry || 'Restaurant'}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiCheckCircle />
                <span>Account Status</span>
              </div>
              <div className="bd-info-value">
                <span className={`bd-status-badge ${isStatusActive ? 'bd-status-active' : 'bd-status-disabled'}`}>
                  {isStatusActive ? 'Active' : 'Inactive'}
                </span>
              </div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiCalendar />
                <span>Registration Date</span>
              </div>
              <div className="bd-info-value">{formatDate(business?.created_at)}</div>
            </div>

            <div className="bd-info-item">
              <div className="bd-info-label">
                <FiClock />
                <span>License Expiration Date</span>
              </div>
              <div className="bd-info-value">
                <span className="bd-status-badge bd-expiry-badge">{resolvedExp}</span>
              </div>
            </div>
          </div>
        </div>
      </section>

      {/* MODULE CONFIGURATION */}
      <section className="bd-card">
        <div className="bd-card-header">
          <div className="bd-card-title-wrap">
            <div className="bd-card-icon">
              <FiLayers />
            </div>
            <div>
              <h2>Module Configuration</h2>
              <p>
                Enable or disable POS modules for your business. Only modules permitted by Super Admin can be
                activated. Quick Sale is always active.
              </p>
            </div>
          </div>

          <button
            type="button"
            className="adm-btn adm-btn-primary"
            disabled={loading || saving}
            onClick={handleSave}
          >
            <FiSave />
            <span>{saving ? 'Saving…' : 'Save Configuration'}</span>
          </button>
        </div>

        <div className="bd-table-wrap">
          <table className="bd-table">
            <thead>
              <tr>
                <th style={{ width: '43%' }}>Module</th>
                <th style={{ width: '23%' }}>Super Admin Permission</th>
                <th style={{ width: '22%' }}>Status</th>
                <th style={{ width: '12%', textAlign: 'right' }}>Activation</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={4} style={{ textAlign: 'center', padding: 36, color: '#64748b' }}>
                    Loading module configuration…
                  </td>
                </tr>
              ) : error ? (
                <tr>
                  <td colSpan={4} style={{ textAlign: 'center', padding: 36, color: '#dc2626' }}>
                    {error}
                  </td>
                </tr>
              ) : (
                MODULE_DEFINITIONS.map((mod) => {
                  const Icon = mod.icon;
                  const superPermitted = mod.locked ? true : Boolean(superPermissions[mod.key]);
                  const isActive = mod.locked ? true : superPermitted && Boolean(selections[mod.key]);

                  return (
                    <tr key={mod.key}>
                      <td>
                        <div className="bd-module-info">
                          <div className={`bd-module-icon ${mod.locked ? 'blue' : ''}`}>
                            <Icon />
                          </div>
                          <div>
                            <div className="bd-module-name">
                              <span>{mod.name}</span>
                              {mod.locked ? <span className="bd-core-badge">Core</span> : null}
                            </div>
                            <div className="bd-module-desc">{mod.desc}</div>
                          </div>
                        </div>
                      </td>

                      <td>
                        {mod.locked ? (
                          <span className="bd-status-badge bd-always-permitted">Always Permitted</span>
                        ) : superPermitted ? (
                          <span className="bd-status-badge bd-status-active">
                            <FiCheck size={12} /> Permitted
                          </span>
                        ) : (
                          <span className="bd-status-badge bd-status-disabled">Disabled by Super Admin</span>
                        )}
                      </td>

                      <td>
                        {mod.locked ? (
                          <span className="bd-status-badge bd-status-active">Always Active</span>
                        ) : !superPermitted ? (
                          <span className="bd-status-badge bd-status-inactive">Unavailable</span>
                        ) : isActive ? (
                          <span className="bd-status-badge bd-status-active">Active</span>
                        ) : (
                          <span className="bd-status-badge bd-status-inactive">Inactive</span>
                        )}
                      </td>

                      <td style={{ textAlign: 'right' }}>
                        <label className="bd-toggle" title={mod.locked ? 'Quick Sale is always enabled.' : undefined}>
                          <input
                            type="checkbox"
                            checked={isActive}
                            disabled={mod.locked || !superPermitted}
                            onChange={(e) => handleToggle(mod.key, e.target.checked)}
                          />
                          <span className="bd-slider" />
                        </label>
                        {!superPermitted && !mod.locked ? (
                          <div className="bd-sub-hint">Contact Super Admin to enable</div>
                        ) : null}
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}
