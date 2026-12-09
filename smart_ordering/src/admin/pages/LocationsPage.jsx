import React, { useEffect, useMemo, useState } from 'react';
import {
  FiCheckCircle,
  FiEdit2,
  FiMapPin,
  FiPauseCircle,
  FiPlus,
  FiSave,
  FiSearch,
  FiStar,
  FiTrash2,
} from 'react-icons/fi';
import { AdminApi, AdminLocation } from '../adminApi';
import { AdminModal, AdminSelect, useAdminFeedback } from '../adminUi';
import './TerminalsPage.css';

function formatAddress(loc) {
  const parts = [
    loc.addr_line1 || loc.address,
    loc.addr_line2,
    loc.city,
    loc.state,
    loc.postal_code,
    loc.country,
  ]
    .map((x) => (x || '').trim())
    .filter(Boolean);
  return parts.length ? parts.join(', ') : '—';
}

const EMPTY_FORM = {
  name: '',
  location_code: '',
  phone: '',
  email: '',
  addr_line1: '',
  addr_line2: '',
  city: '',
  state: '',
  postal_code: '',
  country: '',
  timezone: 'UTC',
  status: 'Active',
  is_default: false,
};

export default function LocationsPage() {
  const { toast, confirm } = useAdminFeedback();

  const [locations, setLocations] = useState([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingLoc, setEditingLoc] = useState(null);
  const [codeTouched, setCodeTouched] = useState(false);
  const [form, setForm] = useState(EMPTY_FORM);
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const loadLocations = async () => {
    setLoading(true);
    try {
      const data = await AdminApi.get('/api/locations', { skipLocationHeader: true });
      setLocations(Array.isArray(data.locations) ? data.locations : []);
    } catch (err) {
      toast(err.message || 'Could not load business locations.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadLocations();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const stats = useMemo(() => {
    const active = locations.filter((l) => l.status === 'Active');
    const def = locations.find((l) => l.is_default);
    return {
      total: locations.length,
      active: active.length,
      inactive: locations.length - active.length,
      defaultName: def ? def.name : '—',
    };
  }, [locations]);

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    return locations.filter((loc) => {
      if (statusFilter && loc.status !== statusFilter) return false;
      if (!q) return true;
      const hay = `${loc.name || ''} ${loc.location_code || ''} ${loc.city || ''} ${loc.address || ''} ${loc.phone || ''}`.toLowerCase();
      return hay.includes(q);
    });
  }, [locations, search, statusFilter]);

  const openCreate = () => {
    setEditingLoc(null);
    setCodeTouched(false);
    setFormErr('');
    setForm({
      ...EMPTY_FORM,
      is_default: locations.length === 0,
    });
    setModalOpen(true);
  };

  const openEdit = (loc) => {
    setEditingLoc(loc);
    setCodeTouched(true);
    setFormErr('');
    setForm({
      name: loc.name || '',
      location_code: loc.location_code || '',
      phone: loc.phone || '',
      email: loc.email || '',
      addr_line1: loc.addr_line1 || loc.address || '',
      addr_line2: loc.addr_line2 || '',
      city: loc.city || '',
      state: loc.state || '',
      postal_code: loc.postal_code || '',
      country: loc.country || '',
      timezone: loc.timezone || 'UTC',
      status: loc.status || 'Active',
      is_default: Boolean(loc.is_default),
    });
    setModalOpen(true);
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');

    const name = form.name.trim();
    const code = form.location_code.trim();
    if (!name) return setFormErr('Location name is required.');
    if (!code) return setFormErr('Location code is required.');

    const addr1 = form.addr_line1.trim();
    const addr2 = form.addr_line2.trim();
    const city = form.city.trim();

    const payload = {
      name,
      location_code: code.toUpperCase(),
      phone: form.phone.trim() || null,
      email: form.email.trim() || null,
      addr_line1: addr1 || null,
      addr_line2: addr2 || null,
      address: [addr1, addr2, city].filter(Boolean).join(', ') || null,
      city: city || null,
      state: form.state.trim() || null,
      postal_code: form.postal_code.trim() || null,
      country: form.country.trim() || null,
      timezone: form.timezone.trim() || 'UTC',
      status: form.status || 'Active',
      is_default: Boolean(form.is_default),
    };

    setSaving(true);
    try {
      if (editingLoc) {
        await AdminApi.put(`/api/locations/${editingLoc.id}`, payload);
      } else {
        await AdminApi.post('/api/locations', payload);
      }
      setModalOpen(false);
      toast(editingLoc ? 'Location updated successfully.' : 'Location created successfully.', 'success');
      await AdminLocation.refresh();
      await loadLocations();
    } catch (err) {
      setFormErr(err.message || 'Failed to save business location.');
    } finally {
      setSaving(false);
    }
  };

  const handleSetDefault = async (loc) => {
    try {
      await AdminApi.patch(`/api/locations/${loc.id}/default`, {});
      toast(`"${loc.name}" is now the default location.`, 'success');
      await AdminLocation.refresh();
      await loadLocations();
    } catch (err) {
      toast(err.message || 'Failed to update default location.', 'error');
    }
  };

  const handleToggleStatus = async (loc) => {
    const nextStatus = loc.status === 'Active' ? 'Inactive' : 'Active';
    try {
      await AdminApi.patch(`/api/locations/${loc.id}/status`, { status: nextStatus });
      toast(`Location "${loc.name}" marked ${nextStatus}.`, 'success');
      await AdminLocation.refresh();
      await loadLocations();
    } catch (err) {
      toast(err.message || 'Failed to update location status.', 'error');
    }
  };

  const handleDelete = async (loc) => {
    const ok = await confirm({
      title: 'Delete Location',
      itemName: `${loc.name} (${loc.location_code})`,
      message:
        'Delete this branch? Locations that have orders, shifts, terminals, printers, tables, or mapped records cannot be deleted.',
      confirmLabel: 'Delete Location',
      danger: true,
    });
    if (!ok) return;

    try {
      await AdminApi.del(`/api/locations/${loc.id}`);
      toast('Location deleted.', 'success');
      await AdminLocation.refresh();
      await loadLocations();
    } catch (err) {
      toast(err.message || 'Failed to delete location.', 'error');
    }
  };

  return (
    <div className="trm-page">
      <header className="trm-header">
        <div className="trm-header-left">
          <div className="trm-header-icon">
            <FiMapPin />
          </div>
          <div>
            <h1>Business Locations</h1>
            <p>Manage store branches and isolated outlets. Assign products, terminals, printers, and staff per branch.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
          <FiPlus />
          <span>Add Location</span>
        </button>
      </header>

      <section className="trm-stats-grid">
        <div className="trm-stat-card green">
          <div className="trm-stat-icon">
            <FiMapPin />
          </div>
          <div>
            <p>Total Locations</p>
            <h2 style={{ color: '#159b37' }}>{stats.total}</h2>
          </div>
        </div>

        <div className="trm-stat-card blue">
          <div className="trm-stat-icon">
            <FiCheckCircle />
          </div>
          <div>
            <p>Active Branches</p>
            <h2 style={{ color: '#1674d4' }}>{stats.active}</h2>
          </div>
        </div>

        <div className="trm-stat-card orange">
          <div className="trm-stat-icon">
            <FiPauseCircle />
          </div>
          <div>
            <p>Inactive Branches</p>
            <h2 style={{ color: '#e8790a' }}>{stats.inactive}</h2>
          </div>
        </div>

        <div className="trm-stat-card purple">
          <div className="trm-stat-icon">
            <FiStar />
          </div>
          <div>
            <p>Default Branch</p>
            <h2 style={{ color: '#853bd6', fontSize: 16, lineHeight: 1.25 }}>{stats.defaultName}</h2>
          </div>
        </div>
      </section>

      <section className="trm-main-card">
        <div className="trm-card-header" style={{ flexWrap: 'wrap', gap: 12 }}>
          <div className="trm-card-title">
            <div className="trm-card-title-icon">
              <FiMapPin />
            </div>
            <h2>All Business Locations</h2>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
            <div style={{ minWidth: 145 }}>
              <AdminSelect
                size="sm"
                value={statusFilter}
                onChange={setStatusFilter}
                options={[
                  { value: '', label: 'All Status' },
                  { value: 'Active', label: 'Active Only' },
                  { value: 'Inactive', label: 'Inactive Only' },
                ]}
              />
            </div>
            <div className="trm-search-wrap">
              <FiSearch />
              <input
                type="text"
                className="trm-search-input"
                placeholder="Search branch name, code, or city…"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        <div className="trm-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
              Loading locations…
            </div>
          ) : locations.length === 0 ? (
            <div style={{ padding: 40, textAlign: 'center' }}>
              <h3 style={{ margin: '0 0 6px', fontSize: 16 }}>No business locations yet</h3>
              <p style={{ color: '#64748b', margin: '0 0 14px', fontSize: 13.5 }}>
                Create your restaurant&apos;s first location to manage independent POS terminals, printers, menus, and staff.
              </p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
                + Add Location
              </button>
            </div>
          ) : visible.length === 0 ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
              No matching locations. Try a different search term or status filter.
            </div>
          ) : (
            <table className="trm-table">
              <thead>
                <tr>
                  <th>Branch / Address</th>
                  <th>Code</th>
                  <th>Contact</th>
                  <th>Resources</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {visible.map((loc) => (
                  <tr key={loc.id}>
                    <td>
                      <div style={{ fontWeight: 700, color: '#0f172a', display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                        <span>{loc.name}</span>
                        {loc.is_default ? (
                          <span className="loc-badge loc-badge-all">Default</span>
                        ) : null}
                      </div>
                      <div style={{ fontSize: 12, color: '#64748b', marginTop: 2 }}>
                        {formatAddress(loc)}
                      </div>
                    </td>
                    <td>
                      <span className="trm-code-chip">{loc.location_code}</span>
                    </td>
                    <td>
                      <div style={{ fontSize: 13 }}>{loc.phone || '—'}</div>
                      <div style={{ fontSize: 12, color: '#64748b' }}>{loc.email || 'No email'}</div>
                    </td>
                    <td>
                      <div style={{ fontSize: 12.5, fontWeight: 600, color: '#0f172a' }}>
                        {loc.terminals_count || 0} Terminals · {loc.tables_count || 0} Tables · {loc.staff_count || 0} Staff
                      </div>
                      <div style={{ fontSize: 11.5, color: '#64748b' }}>
                        TZ: {loc.timezone || 'UTC'}
                      </div>
                    </td>
                    <td>
                      <span
                        className={`trm-status-pill ${
                          loc.status === 'Active' ? 'active' : 'inactive'
                        }`}
                      >
                        <span className="trm-status-dot" />
                        {loc.status || 'Active'}
                      </span>
                    </td>
                    <td>
                      <div className="trm-actions">
                        <button
                          type="button"
                          className="trm-act-btn edit"
                          onClick={() => openEdit(loc)}
                        >
                          <FiEdit2 /> Edit
                        </button>
                        {!loc.is_default && loc.status === 'Active' ? (
                          <button
                            type="button"
                            className="trm-act-btn"
                            onClick={() => handleSetDefault(loc)}
                          >
                            Set Default
                          </button>
                        ) : null}
                        {!loc.is_default ? (
                          <button
                            type="button"
                            className="trm-act-btn"
                            onClick={() => handleToggleStatus(loc)}
                          >
                            {loc.status === 'Active' ? 'Deactivate' : 'Activate'}
                          </button>
                        ) : null}
                        {!loc.is_default ? (
                          <button
                            type="button"
                            className="trm-act-btn danger"
                            onClick={() => handleDelete(loc)}
                          >
                            <FiTrash2 /> Delete
                          </button>
                        ) : null}
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      </section>

      <AdminModal
        open={modalOpen}
        onClose={() => !saving && setModalOpen(false)}
        title={editingLoc ? 'Edit Business Location' : 'Add Business Location'}
        subtitle="Configure branch identity, contact info, timezone, and status."
        icon={<FiMapPin />}
        maxWidth={620}
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              disabled={saving}
              onClick={() => setModalOpen(false)}
            >
              Cancel
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-primary"
              disabled={saving}
              onClick={handleSave}
            >
              <FiSave />
              <span>{saving ? 'Saving…' : 'Save Location'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave} className="adm-form-stack">
          {formErr ? <div className="adm-alert error">{formErr}</div> : null}

          <div className="adm-form-row">
            <div className="adm-field">
              <label htmlFor="loc-name">Location Name *</label>
              <input
                id="loc-name"
                type="text"
                maxLength={150}
                placeholder="Downtown Flagship"
                value={form.name}
                onChange={(e) => {
                  const val = e.target.value;
                  setForm((prev) => {
                    const next = { ...prev, name: val };
                    if (!editingLoc && !codeTouched) {
                      next.location_code = val
                        .trim()
                        .toUpperCase()
                        .replace(/[^A-Z0-9]+/g, '-')
                        .replace(/^-|-$/g, '')
                        .slice(0, 12);
                    }
                    return next;
                  });
                }}
                required
              />
            </div>
            <div className="adm-field">
              <label htmlFor="loc-code">Location Code *</label>
              <input
                id="loc-code"
                type="text"
                maxLength={50}
                placeholder="DT-01"
                value={form.location_code}
                onChange={(e) => {
                  const val = e.target.value;
                  setCodeTouched(Boolean(val.trim()));
                  setForm((prev) => ({ ...prev, location_code: val }));
                }}
                required
              />
              <span className="adm-hint">Unique branch identifier (e.g. MAIN, DT-01).</span>
            </div>
          </div>

          <div className="adm-form-row">
            <div className="adm-field">
              <label htmlFor="loc-phone">Phone</label>
              <input
                id="loc-phone"
                type="text"
                maxLength={50}
                placeholder="+1 555-0199"
                value={form.phone}
                onChange={(e) => setForm((prev) => ({ ...prev, phone: e.target.value }))}
              />
            </div>
            <div className="adm-field">
              <label htmlFor="loc-email">Email</label>
              <input
                id="loc-email"
                type="email"
                maxLength={150}
                placeholder="branch@restaurant.com"
                value={form.email}
                onChange={(e) => setForm((prev) => ({ ...prev, email: e.target.value }))}
              />
            </div>
          </div>

          <div className="adm-field">
            <label htmlFor="loc-addr1">Address Line 1</label>
            <input
              id="loc-addr1"
              type="text"
              maxLength={255}
              placeholder="123 Market Street"
              value={form.addr_line1}
              onChange={(e) => setForm((prev) => ({ ...prev, addr_line1: e.target.value }))}
            />
          </div>

          <div className="adm-field">
            <label htmlFor="loc-addr2">Address Line 2</label>
            <input
              id="loc-addr2"
              type="text"
              maxLength={255}
              placeholder="Suite 100 / Mall Floor 2"
              value={form.addr_line2}
              onChange={(e) => setForm((prev) => ({ ...prev, addr_line2: e.target.value }))}
            />
          </div>

          <div className="adm-form-row">
            <div className="adm-field">
              <label htmlFor="loc-city">City</label>
              <input
                id="loc-city"
                type="text"
                maxLength={100}
                placeholder="City"
                value={form.city}
                onChange={(e) => setForm((prev) => ({ ...prev, city: e.target.value }))}
              />
            </div>
            <div className="adm-field">
              <label htmlFor="loc-state">State / Region</label>
              <input
                id="loc-state"
                type="text"
                maxLength={100}
                placeholder="State"
                value={form.state}
                onChange={(e) => setForm((prev) => ({ ...prev, state: e.target.value }))}
              />
            </div>
          </div>

          <div className="adm-form-row">
            <div className="adm-field">
              <label htmlFor="loc-postal">Postal Code</label>
              <input
                id="loc-postal"
                type="text"
                maxLength={30}
                placeholder="Postal / ZIP Code"
                value={form.postal_code}
                onChange={(e) => setForm((prev) => ({ ...prev, postal_code: e.target.value }))}
              />
            </div>
            <div className="adm-field">
              <label htmlFor="loc-country">Country</label>
              <input
                id="loc-country"
                type="text"
                maxLength={100}
                placeholder="Country"
                value={form.country}
                onChange={(e) => setForm((prev) => ({ ...prev, country: e.target.value }))}
              />
            </div>
          </div>

          <div className="adm-form-row">
            <div className="adm-field">
              <label htmlFor="loc-timezone">Timezone</label>
              <input
                id="loc-timezone"
                type="text"
                maxLength={100}
                placeholder="UTC or Asia/Kolkata"
                value={form.timezone}
                onChange={(e) => setForm((prev) => ({ ...prev, timezone: e.target.value }))}
              />
            </div>
            <div className="adm-field">
              <label>Status</label>
              <AdminSelect
                value={form.status}
                onChange={(val) => setForm((prev) => ({ ...prev, status: val }))}
                options={[
                  { value: 'Active', label: 'Active' },
                  { value: 'Inactive', label: 'Inactive' },
                ]}
              />
            </div>
          </div>

          <div className="adm-field" style={{ marginTop: 4 }}>
            <label
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 8,
                cursor: editingLoc?.is_default || locations.length === 0 ? 'default' : 'pointer',
                fontWeight: 600,
              }}
            >
              <input
                type="checkbox"
                style={{ width: 16, height: 16, accentColor: '#2563eb' }}
                checked={Boolean(form.is_default)}
                disabled={Boolean(editingLoc?.is_default) || (!editingLoc && locations.length === 0)}
                onChange={(e) => setForm((prev) => ({ ...prev, is_default: e.target.checked }))}
              />
              <span>Set as Default Business Location</span>
            </label>
            <span className="adm-hint">
              Legacy POS / QR requests without a specific location fall back to the Default Location.
            </span>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
