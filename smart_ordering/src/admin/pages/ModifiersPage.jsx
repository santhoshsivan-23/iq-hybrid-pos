import React, { useEffect, useState } from 'react';
import {
  FiSliders,
  FiPlus,
  FiSearch,
  FiEdit2,
  FiTrash2,
  FiCheckCircle,
  FiPauseCircle,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  AdminPagination,
  AdminSelect,
  EditingLocationBanner,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  formatMoney,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './ModifiersPage.css';

function emptyModifierDraft(defaultLocIds = []) {
  return {
    name: '',
    price: '0.00',
    status: 'Active',
    location_ids: defaultLocIds,
  };
}

export default function ModifiersPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [modifiers, setModifiers] = useState([]);
  const [stats, setStats] = useState({ total: 0, active: 0, inactive: 0 });
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  // Add / Edit modal
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingLoc, setEditingLoc] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [draft, setDraft] = useState(() => emptyModifierDraft());
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const loadModifiers = async (targetPage = page, targetSearch = search, targetStatus = statusFilter) => {
    setLoading(true);
    try {
      const qs = new URLSearchParams({
        page: String(targetPage),
        limit: String(limit),
      });
      if (targetSearch.trim()) qs.set('search', targetSearch.trim());
      if (targetStatus) qs.set('status', targetStatus);

      const res = await AdminApi.get(`/api/modifiers?${qs.toString()}`);
      setModifiers(res.modifiers || []);
      setTotal(res.total || 0);
      setTotalPages(res.totalPages || 1);
      if (res.stats) setStats(res.stats);
    } catch (err) {
      toast(err.message || 'Could not load modifiers.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    setPage(1);
    loadModifiers(1, search, statusFilter);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [locVersion]);

  const openModifierFormModal = (mod = null, locationObj = null) => {
    setEditingLoc(locationObj || null);
    setUpdateMaster(false);
    setFormErr('');
    if (mod) {
      const eff = locationObj ? getEffectiveValuesForLocation(mod, locationObj.id) : mod;
      setEditingId(mod.id);
      setDraft({
        name: eff.name || mod.name || '',
        price: Number(eff.price ?? mod.price ?? 0).toFixed(2),
        status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
        location_ids: Array.isArray(mod.location_ids)
          ? mod.location_ids
          : mod.location_id
            ? [mod.location_id]
            : writeLocationId
              ? [writeLocationId]
              : [],
      });
    } else {
      setEditingId(null);
      setDraft(emptyModifierDraft(writeLocationId ? [writeLocationId] : []));
    }
    setModalOpen(true);
  };

  const openCreateModal = () => {
    openModifierFormModal(null, null);
  };

  const openEditModal = (mod) => {
    setLocEditTarget(mod);
  };

  const handleSave = async (e) => {
    e.preventDefault();
    const cleanName = String(draft.name || '').trim();
    const numericPrice = Number(draft.price);
    const isMasterAllowed = !editingLoc || updateMaster;

    if (isMasterAllowed && !cleanName) {
      setFormErr('Modifier Name is required.');
      return;
    }
    if (draft.price === '' || !Number.isFinite(numericPrice) || numericPrice < 0) {
      setFormErr('Modifier Price must be a valid non-negative number.');
      return;
    }
    if (!editingLoc && (!Array.isArray(draft.location_ids) || draft.location_ids.length === 0)) {
      setFormErr('Select at least one business location.');
      return;
    }

    setSaving(true);
    setFormErr('');
    try {
      let payload;
      let reqOpts;
      if (editingId && editingLoc) {
        payload = {
          edit_scope: 'location',
          location_id: editingLoc.id,
          price: Number(numericPrice.toFixed(2)),
          status: draft.status === 'Inactive' ? 'Inactive' : 'Active',
        };
        if (isMasterAllowed) {
          payload.update_master = true;
          payload.name = cleanName;
        }
        reqOpts = { locationId: editingLoc.id };
      } else {
        payload = {
          name: cleanName,
          price: Number(numericPrice.toFixed(2)),
          status: draft.status === 'Inactive' ? 'Inactive' : 'Active',
          location_ids: draft.location_ids,
        };
      }
      if (editingId) {
        await AdminApi.put(`/api/modifiers/${editingId}`, payload, reqOpts);
        toast('Modifier updated successfully.', 'success');
      } else {
        await AdminApi.post('/api/modifiers', payload);
        toast('Modifier created successfully.', 'success');
      }
      setModalOpen(false);
      await loadModifiers(editingId ? page : 1, search, statusFilter);
    } catch (err) {
      setFormErr(err.message || 'Failed to save modifier.');
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (mod) => {
    const usedCount = Number(mod.modifier_set_count || 0);
    const detail = usedCount > 0
      ? `It is currently linked to ${usedCount} Modifier Set(s) and will be unlinked cleanly. Past orders and reports remain completely intact.`
      : 'Past orders and reports remain completely intact.';

    const ok = await confirm({
      title: `Delete "${mod.name}"?`,
      message: detail,
      confirmText: 'Delete Modifier',
      danger: true,
    });
    if (!ok) return;

    try {
      await AdminApi.del(`/api/modifiers/${mod.id}`);
      toast('Modifier deleted successfully.', 'success');
      await loadModifiers(page, search, statusFilter);
    } catch (err) {
      toast(err.message || 'Failed to delete modifier.', 'error');
    }
  };

  return (
    <div className="mod-page">
      <div className="mod-header">
        <div className="mod-header-left">
          <div className="mod-header-icon">
            <FiSliders />
          </div>
          <div>
            <h1>Add Modifier</h1>
            <p>Manage reusable add-ons independently and assign them to Modifier Sets.</p>
          </div>
        </div>
        <button type="button" className="am-btn am-btn-primary" onClick={openCreateModal}>
          <FiPlus /> Add Modifier
        </button>
      </div>

      <div className="mod-stats-grid">
        <div className="mod-stat-card">
          <div>
            <p>Total Modifiers</p>
            <h2>{stats.total}</h2>
          </div>
          <div className="mod-stat-icon blue"><FiSliders /></div>
        </div>
        <div className="mod-stat-card">
          <div>
            <p>Active</p>
            <h2 style={{ color: '#16a34a' }}>{stats.active}</h2>
          </div>
          <div className="mod-stat-icon green"><FiCheckCircle /></div>
        </div>
        <div className="mod-stat-card">
          <div>
            <p>Inactive</p>
            <h2 style={{ color: '#64748b' }}>{stats.inactive}</h2>
          </div>
          <div className="mod-stat-icon slate"><FiPauseCircle /></div>
        </div>
      </div>

      <div className="mod-toolbar">
        <div className="mod-search-wrap">
          <FiSearch />
          <input
            type="text"
            className="mod-search-input"
            placeholder="Search modifiers by name…"
            value={search}
            onChange={(e) => {
              const val = e.target.value;
              setSearch(val);
              setPage(1);
              loadModifiers(1, val, statusFilter);
            }}
          />
        </div>

        <AdminSelect
          value={statusFilter}
          onChange={(val) => {
            setStatusFilter(val);
            setPage(1);
            loadModifiers(1, search, val);
          }}
          style={{ minWidth: 160 }}
          options={[
            { value: '', label: 'All Statuses' },
            { value: 'Active', label: 'Active Only' },
            { value: 'Inactive', label: 'Inactive Only' },
          ]}
        />
      </div>

      <div className="mod-card">
        {loading ? (
          <div className="mod-empty">Loading modifiers…</div>
        ) : modifiers.length === 0 ? (
          <div className="mod-empty">
            No modifiers found. Click <strong>+ Add Modifier</strong> to create one (e.g., Extra Cheese, Bacon, Extra Patty).
          </div>
        ) : (
          <>
            <table className="mod-table">
              <thead>
                <tr>
                  <th>Modifier Name</th>
                  <th>Additional Price</th>
                  <th>Used In Sets</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {modifiers.map((mod) => (
                  <tr key={mod.id}>
                    <td>
                      <strong>{mod.name}</strong>
                      {(mod.locations || mod.location_ids) ? (
                        <div style={{ marginTop: 4 }}>
                          <LocationBadges item={mod} maxVisible={2} />
                        </div>
                      ) : null}
                    </td>
                    <td>
                      <span className="mod-chip price-chip">+{formatMoney(mod.price)}</span>
                    </td>
                    <td>{mod.modifier_set_count || 0} set(s)</td>
                    <td>
                      <span className={`mod-badge ${mod.status === 'Active' ? 'active' : 'inactive'}`}>
                        {mod.status}
                      </span>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: 6 }}>
                        <button
                          type="button"
                          className="adm-act-btn edit"
                          onClick={() => openEditModal(mod)}
                          title="Edit Modifier"
                        >
                          <FiEdit2 /> Edit
                        </button>
                        <button
                          type="button"
                          className="adm-act-btn delete"
                          onClick={() => handleDelete(mod)}
                          title="Delete Modifier"
                        >
                          <FiTrash2 /> Delete
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>

            <AdminPagination
              page={page}
              totalPages={totalPages}
              total={total}
              pageSize={limit}
              itemLabel="modifiers"
              onPageChange={(nextPage) => {
                setPage(nextPage);
                loadModifiers(nextPage, search, statusFilter);
              }}
            />
          </>
        )}
      </div>

      <AdminModal
        open={modalOpen}
        onClose={() => !saving && setModalOpen(false)}
        title={
          editingId
            ? `Edit Modifier${editingLoc ? ` — ${editingLoc.name}` : ''}`
            : 'Add Modifier'
        }
        subtitle="Modifiers can be reused across multiple Modifier Sets."
        icon={<FiSliders />}
        iconColor="blue"
        size="sm"
        footer={(
          <>
            <button
              type="button"
              className="am-btn am-btn-secondary"
              onClick={() => setModalOpen(false)}
              disabled={saving}
            >
              Cancel
            </button>
            <button
              type="submit"
              form="modifier-form"
              className="am-btn am-btn-primary"
              disabled={saving}
            >
              {saving ? 'Saving…' : editingId ? 'Save Changes' : 'Create Modifier'}
            </button>
          </>
        )}
      >
        <form id="modifier-form" onSubmit={handleSave}>
          {formErr ? <div className="mod-error-box">{formErr}</div> : null}

          <EditingLocationBanner location={editingLoc} />

          {editingLoc ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master name across all locations"
              />
            </div>
          ) : (
            <div style={{ marginBottom: 14 }}>
              <LocationPicker
                mode="multi"
                includeInactive={Boolean(editingId)}
                selectedIds={draft.location_ids}
                onChange={(ids) => setDraft((p) => ({ ...p, location_ids: ids }))}
                label="Visible in Locations *"
              />
            </div>
          )}

          <div className="am-form-group" style={{ marginBottom: 14 }}>
            <label className="am-label">Modifier Name *</label>
            <input
              type="text"
              className="am-input"
              placeholder="e.g., Extra Cheese"
              maxLength={150}
              disabled={Boolean(editingLoc) && !updateMaster}
              value={draft.name}
              onChange={(e) => setDraft((p) => ({ ...p, name: e.target.value }))}
              autoFocus={!editingLoc}
            />
          </div>

          <div className="am-form-group" style={{ marginBottom: 14 }}>
            <label className="am-label">Modifier Price *</label>
            <input
              type="number"
              className="am-input"
              step="0.01"
              min="0"
              placeholder="0.00"
              value={draft.price}
              onChange={(e) => setDraft((p) => ({ ...p, price: e.target.value }))}
            />
          </div>

          <div className="am-form-group">
            <label className="am-label">Status</label>
            <AdminSelect
              value={draft.status}
              onChange={(val) => setDraft((p) => ({ ...p, status: val }))}
              options={[
                { value: 'Active', label: 'Active' },
                { value: 'Inactive', label: 'Inactive' },
              ]}
            />
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit Modifier — ${locEditTarget.name || ''}` : ''}
        record={locEditTarget}
        fields={[
          { name: 'price', label: 'Price', type: 'number', min: 0, step: '0.01', defaultValue: 0 },
          { name: 'status', label: 'Status', type: 'select', options: ['Active', 'Inactive'], defaultValue: 'Active' },
        ]}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return {
            price: Number(eff.price || 0).toFixed(2),
            status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
          };
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          return `₹${Number(eff.price || 0).toFixed(2)} · ${eff.status || 'Active'}`;
        }}
        validateCustomValues={(vals, loc) => {
          const p = Number(vals.price);
          if (!Number.isFinite(p) || p < 0) return `${loc.name}: Modifier Price must be a valid non-negative number.`;
          return null;
        }}
        onSelectLocation={async (loc) => {
          const rec = locEditTarget;
          setLocEditTarget(null);
          try {
            const res = await AdminApi.get(`/api/modifiers/${rec.id}`, { locationId: loc.id });
            openModifierFormModal(res?.modifier || rec, loc);
          } catch {
            openModifierFormModal(rec, loc);
          }
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const rec = locEditTarget;
          await AdminApi.put(`/api/modifiers/${rec.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: assignments,
          });
          toast('Modifier assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await loadModifiers(page, search, statusFilter);
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
