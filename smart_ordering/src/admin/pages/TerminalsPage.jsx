import React, { useEffect, useMemo, useState } from 'react';
import {
  FiAward,
  FiCalendar,
  FiCheckCircle,
  FiEdit2,
  FiHash,
  FiLayers,
  FiList,
  FiMonitor,
  FiPauseCircle,
  FiPlayCircle,
  FiPlus,
  FiSave,
  FiSearch,
  FiTrash2,
  FiX,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminModal, AdminSelect, LocationBadges, LocationPicker, formatDate, useAdminFeedback } from '../adminUi';
import './TerminalsPage.css';

export default function TerminalsPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [terminals, setTerminals] = useState([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [form, setForm] = useState({
    location_id: null,
    terminal_name: '',
    terminal_code: '',
    terminal_type: 'Sub',
    status: 'Active',
  });
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const load = async () => {
    setLoading(true);
    try {
      const payload = await AdminApi.get('/api/terminals');
      setTerminals(payload.terminals || []);
    } catch (err) {
      toast(err.message || 'Could not load terminals.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [locVersion]);

  const stats = useMemo(() => {
    const active = terminals.filter((t) => t.status === 'Active').length;
    const primary = terminals.filter((t) => t.terminal_type === 'Primary').length;
    return {
      total: terminals.length,
      active,
      primary: primary ? 1 : 0,
      sub: terminals.length - primary,
    };
  }, [terminals]);

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return terminals;
    return terminals.filter(
      (t) =>
        t.terminal_name.toLowerCase().includes(q) ||
        t.terminal_code.toLowerCase().includes(q),
    );
  }, [terminals, search]);

  const openCreate = () => {
    setEditingId(null);
    setFormErr('');
    setForm({
      location_id: writeLocationId || null,
      terminal_name: '',
      terminal_code: '',
      terminal_type: 'Sub',
      status: 'Active',
    });
    setModalOpen(true);
  };

  const openEdit = (t) => {
    setEditingId(t.id);
    setFormErr('');
    setForm({
      location_id: t.location_id || writeLocationId || null,
      terminal_name: t.terminal_name || '',
      terminal_code: t.terminal_code || '',
      terminal_type: t.terminal_type || 'Sub',
      status: t.status || 'Active',
    });
    setModalOpen(true);
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const locId = form.location_id || writeLocationId;
    if (!locId) return setFormErr('Please select a business location.');
    const body = {
      location_id: Number(locId),
      terminal_name: form.terminal_name.trim(),
      terminal_code: form.terminal_code.trim(),
      terminal_type: form.terminal_type,
      status: form.status,
    };
    if (!body.terminal_name) return setFormErr('Terminal name is required.');
    if (!body.terminal_code) return setFormErr('Terminal code is required.');

    const reqOpts = { locationId: locId };
    setSaving(true);
    try {
      const res = editingId
        ? await AdminApi.put(`/api/terminals/${editingId}`, body, reqOpts)
        : await AdminApi.post('/api/terminals', body, reqOpts);
      setModalOpen(false);
      toast(res.message || 'Terminal saved.', 'success');
      await load();
    } catch (err) {
      setFormErr(err.message || 'Failed to save terminal.');
    } finally {
      setSaving(false);
    }
  };

  const handleToggle = async (t) => {
    const next = t.status === 'Active' ? 'Inactive' : 'Active';
    const ok = await confirm({
      title: next === 'Active' ? 'Activate Terminal?' : 'Deactivate Terminal?',
      itemName: `${t.terminal_name} (${t.terminal_code})`,
      message:
        next === 'Active'
          ? 'Staff will be able to select this terminal again when signing in.'
          : 'This terminal will stop appearing on the terminal selection screen. Existing orders are not affected.',
      confirmLabel: next === 'Active' ? 'Activate' : 'Deactivate',
      danger: next === 'Inactive',
    });
    if (!ok) return;
    try {
      const res = await AdminApi.patch(
        `/api/terminals/${t.id}/status`,
        { status: next },
        t.location_id ? { locationId: t.location_id } : undefined
      );
      toast(res.message || 'Terminal updated.', 'success');
      await load();
    } catch (err) {
      toast(err.message || 'Failed to update terminal.', 'error');
    }
  };

  const handleDelete = async (t) => {
    const ok = await confirm({
      title: 'Delete Terminal?',
      itemName: `${t.terminal_name} (${t.terminal_code})`,
      message: 'Permanently delete this terminal? This action cannot be undone.',
      confirmLabel: 'Delete Terminal',
      danger: true,
    });
    if (!ok) return;
    try {
      const res = await AdminApi.del(
        `/api/terminals/${t.id}`,
        t.location_id ? { locationId: t.location_id } : undefined
      );
      toast(res.message || 'Terminal deleted.', 'success');
      await load();
    } catch (err) {
      toast(err.message || 'Failed to delete terminal.', 'error');
    }
  };

  const otherPrimaryExists = terminals.some(
    (t) =>
      t.terminal_type === 'Primary' &&
      t.id !== editingId &&
      (!form.location_id || Number(t.location_id) === Number(form.location_id))
  );

  return (
    <div className="trm-page">
      <header className="trm-header">
        <div className="trm-header-left">
          <div className="trm-header-icon">
            <FiMonitor />
          </div>
          <div>
            <h1>Terminal Management</h1>
            <p>One Primary terminal handles printing and live orders; Sub terminals create them.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
          <FiPlus />
          <span>Add Terminal</span>
        </button>
      </header>

      <section className="trm-stats-grid">
        <div className="trm-stat-card green">
          <div className="trm-stat-icon">
            <FiMonitor />
          </div>
          <div>
            <p>Total Terminals</p>
            <h2 style={{ color: '#159b37' }}>{stats.total}</h2>
          </div>
        </div>

        <div className="trm-stat-card blue">
          <div className="trm-stat-icon">
            <FiCheckCircle />
          </div>
          <div>
            <p>Active Terminals</p>
            <h2 style={{ color: '#1674d4' }}>{stats.active}</h2>
          </div>
        </div>

        <div className="trm-stat-card purple">
          <div className="trm-stat-icon">
            <FiAward />
          </div>
          <div>
            <p>Primary Terminal</p>
            <h2 style={{ color: '#853bd6' }}>{stats.primary}</h2>
          </div>
        </div>

        <div className="trm-stat-card orange">
          <div className="trm-stat-icon">
            <FiLayers />
          </div>
          <div>
            <p>Sub Terminals</p>
            <h2 style={{ color: '#e8790a' }}>{stats.sub}</h2>
          </div>
        </div>
      </section>

      <section className="trm-main-card">
        <div className="trm-card-header">
          <div className="trm-card-title">
            <div className="trm-card-title-icon">
              <FiList />
            </div>
            <h2>All Terminals</h2>
          </div>
          <div className="trm-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="trm-search-input"
              placeholder="Search terminal name or code..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        <div className="trm-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading terminals…</div>
          ) : !terminals.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No terminals yet</h4>
              <p>Add a Primary terminal for receipt &amp; kitchen printing, then Sub terminals for extra stations.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
                <FiPlus /> Add Terminal
              </button>
            </div>
          ) : !visible.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No terminal name or code matches &ldquo;{search}&rdquo;.
            </div>
          ) : (
            <table className="trm-table">
              <thead>
                <tr>
                  <th>Terminal</th>
                  <th>Location</th>
                  <th>Code</th>
                  <th>Type</th>
                  <th>Status</th>
                  <th>Created</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {visible.map((t) => (
                  <tr key={t.id}>
                    <td>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 13 }}>
                        <div className="trm-avatar">
                          <FiMonitor />
                        </div>
                        <div>
                          <div style={{ fontWeight: 700, fontSize: 14.5, color: '#15203a' }}>{t.terminal_name}</div>
                          <div style={{ fontSize: 12, color: '#8290a8', marginTop: 3 }}>
                            Added by {t.created_by_username || 'unknown'}
                          </div>
                        </div>
                      </div>
                    </td>
                    <td>
                      <LocationBadges item={t} maxVisible={1} />
                    </td>
                    <td>
                      <span className="trm-code">{t.terminal_code}</span>
                    </td>
                    <td>
                      <span className={`adm-badge ${t.terminal_type === 'Primary' ? 'adm-badge-blue' : 'adm-badge-gray'}`}>
                        {t.terminal_type === 'Primary' ? <FiAward size={12} /> : <FiLayers size={12} />}
                        {t.terminal_type}
                      </span>
                    </td>
                    <td>
                      <span className={`adm-badge ${t.status === 'Active' ? 'adm-badge-green' : 'adm-badge-red'}`}>
                        <span className="adm-status-dot" />
                        {t.status}
                      </span>
                    </td>
                    <td>
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 7, color: '#34435e', fontSize: 13 }}>
                        <FiCalendar color="#7c8ba4" /> {formatDate(t.created_at)}
                      </span>
                    </td>
                    <td>
                      <div className="adm-act-group">
                        <button type="button" className="adm-act-btn edit" onClick={() => openEdit(t)}>
                          <FiEdit2 /> Edit
                        </button>
                        <button
                          type="button"
                          className={`adm-act-btn ${t.status === 'Active' ? 'deactivate' : 'activate'}`}
                          onClick={() => handleToggle(t)}
                        >
                          {t.status === 'Active' ? <FiPauseCircle /> : <FiPlayCircle />}
                          {t.status === 'Active' ? 'Deactivate' : 'Activate'}
                        </button>
                        <button type="button" className="adm-act-btn delete" onClick={() => handleDelete(t)}>
                          <FiTrash2 /> Delete
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>

        <div style={{ padding: '12px 14px', borderTop: '1px solid #edf0f5', display: 'flex', justifyContent: 'space-between', flexWrap: 'wrap', gap: 6, fontSize: 12, color: '#8491a7' }}>
          <span>Showing {visible.length} terminals</span>
          <span>Total Terminals: {terminals.length}</span>
        </div>
      </section>

      {/* ADD / EDIT TERMINAL MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title={editingId ? 'Edit Terminal' : 'Add Terminal'}
        subtitle="Define POS station identity and whether it serves as the Primary print hub."
        icon={<FiMonitor />}
        iconColor="green"
        size="sm"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSave}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Save Changes' : 'Save Terminal'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <div className="adm-modal-section">
            <LocationPicker
              mode="single"
              selectedId={form.location_id}
              onChange={(val) => setForm((p) => ({ ...p, location_id: val ? Number(val) : null }))}
              label="Business Location *"
              hint="Assign this terminal to one location. Only 1 Primary terminal is allowed per location."
            />
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiMonitor /> Terminal Identity
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="trm-name"><FiMonitor /> Terminal Name *</label>
              <input
                id="trm-name"
                className="adm-input"
                placeholder="Front Counter"
                maxLength={100}
                value={form.terminal_name}
                onChange={(e) => setForm((p) => ({ ...p, terminal_name: e.target.value }))}
                required
              />
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label" htmlFor="trm-code"><FiHash /> Terminal Code *</label>
              <input
                id="trm-code"
                className="adm-input"
                placeholder="POS-01"
                maxLength={50}
                value={form.terminal_code}
                onChange={(e) => setForm((p) => ({ ...p, terminal_code: e.target.value }))}
                required
              />
              <span className="adm-hint">Saved in uppercase. Must be unique within your business.</span>
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiLayers /> Role &amp; Status
            </div>

            <div className="trm-modal-pair-grid">
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="trm-type"><FiLayers /> Terminal Type</label>
                <AdminSelect
                  id="trm-type"
                  value={form.terminal_type}
                  onChange={(val) => setForm((p) => ({ ...p, terminal_type: val }))}
                  options={[
                    { value: 'Sub', label: 'Sub Terminal' },
                    { value: 'Primary', label: 'Primary Terminal' },
                  ]}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="trm-status"><FiCheckCircle /> Status</label>
                <AdminSelect
                  id="trm-status"
                  value={form.status}
                  onChange={(val) => setForm((p) => ({ ...p, status: val }))}
                  options={[
                    { value: 'Active', label: 'Active' },
                    { value: 'Inactive', label: 'Inactive' },
                  ]}
                />
              </div>
            </div>

            <div style={{ marginTop: 10, fontSize: 12, lineHeight: 1.45 }}>
              {form.terminal_type === 'Primary' && otherPrimaryExists ? (
                <span style={{ color: '#b91c1c', fontWeight: 600 }}>
                  A Primary terminal already exists. Change or remove it before assigning another.
                </span>
              ) : form.terminal_type === 'Primary' ? (
                <span style={{ color: '#6b7280' }}>
                  Primary handles receipt printing, kitchen printing and live order alerts.
                </span>
              ) : (
                <span style={{ color: '#6b7280' }}>
                  Sub terminals create and send orders. Used by extra cashier stations and the Mobile POS.
                </span>
              )}
            </div>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
