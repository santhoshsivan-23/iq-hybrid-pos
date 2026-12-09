import React, { useEffect, useMemo, useState } from 'react';
import {
  FiCheckCircle,
  FiDollarSign,
  FiEdit2,
  FiFolder,
  FiHash,
  FiLayers,
  FiPackage,
  FiPauseCircle,
  FiPercent,
  FiPlayCircle,
  FiPlus,
  FiSave,
  FiSearch,
  FiTrash2,
  FiX,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  AdminSelect,
  EditingLocationBanner,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './UsersPage.css';

function emptyDraft(defaultLocIds = []) {
  return {
    name: '',
    target_type: 'Product',
    commission_type: 'Percentage',
    minimum_units: '0',
    minimum_order_amount: '0',
    commission_value: '',
    status: 'Active',
    product_ids: [],
    category_ids: [],
    location_ids: defaultLocIds,
  };
}

export default function CommissionGroupsPage({ businessId }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [groups, setGroups] = useState([]);
  const [products, setProducts] = useState([]);
  const [categories, setCategories] = useState([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingLoc, setEditingLoc] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [draft, setDraft] = useState(() => emptyDraft());
  const [pickerSearch, setPickerSearch] = useState('');
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const loadAll = async () => {
    setLoading(true);
    try {
      const [gRes, pRes, cRes] = await Promise.all([
        AdminApi.get(`/api/sales-commission/groups${bizQuery}`),
        AdminApi.get(`/api/products?limit=500${businessId ? `&business_id=${encodeURIComponent(businessId)}` : ''}`),
        AdminApi.get(`/api/categories?limit=500${businessId ? `&business_id=${encodeURIComponent(businessId)}` : ''}`),
      ]);
      setGroups(gRes?.groups || []);
      setProducts(pRes?.products || []);
      setCategories(cRes?.categories || []);
    } catch (err) {
      toast(err.message || 'Could not load commission groups.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadAll();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const filteredGroups = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return groups;
    return groups.filter(
      (g) =>
        (g.name || '').toLowerCase().includes(q) ||
        (g.target_type || '').toLowerCase().includes(q) ||
        (g.products || []).some((p) => (p.name || '').toLowerCase().includes(q)) ||
        (g.categories || []).some((c) => (c.name || '').toLowerCase().includes(q))
    );
  }, [groups, search]);

  const filteredPickerItems = useMemo(() => {
    const q = pickerSearch.trim().toLowerCase();
    const list = draft.target_type === 'Product' ? products : categories;
    if (!q) return list;
    return list.filter((item) => (item.name || '').toLowerCase().includes(q));
  }, [draft.target_type, pickerSearch, products, categories]);

  const openCreate = () => {
    setEditingId(null);
    setEditingLoc(null);
    setUpdateMaster(false);
    setDraft(emptyDraft(writeLocationId ? [writeLocationId] : []));
    setPickerSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const openEditFormForLocation = (g, loc = null) => {
    const eff = loc ? getEffectiveValuesForLocation(g, loc.id) : g;
    setEditingId(g.id);
    setEditingLoc(loc || null);
    setUpdateMaster(false);
    setDraft({
      name: g.name || '',
      target_type: g.target_type || 'Product',
      commission_type: eff.commission_type || g.commission_type || 'Percentage',
      minimum_units: String(eff.minimum_units ?? g.minimum_units ?? 0),
      minimum_order_amount: String(
        eff.minimum_amount ?? eff.minimum_order_amount ?? g.minimum_amount ?? g.minimum_order_amount ?? 0
      ),
      commission_value: String(eff.commission_value ?? g.commission_value ?? 0),
      status: eff.status || 'Active',
      product_ids: Array.isArray(g.product_ids) ? g.product_ids : [],
      category_ids: Array.isArray(g.category_ids) ? g.category_ids : [],
      location_ids: Array.isArray(g.location_ids)
        ? g.location_ids
        : g.location_id
          ? [g.location_id]
          : writeLocationId
            ? [writeLocationId]
            : [],
    });
    setPickerSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const openEdit = (g) => {
    setLocEditTarget(g);
  };

  const toggleTargetSelection = (id) => {
    const key = draft.target_type === 'Product' ? 'product_ids' : 'category_ids';
    setDraft((prev) => {
      const exists = prev[key].includes(id);
      return {
        ...prev,
        [key]: exists ? prev[key].filter((x) => x !== id) : [...prev[key], id],
      };
    });
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');

    const isMasterAllowed = !editingLoc || updateMaster;
    const trimmedName = draft.name.trim();
    if (isMasterAllowed && !trimmedName) return setFormErr('Commission group name is required.');

    const minUnitsRaw = String(draft.minimum_units ?? '').trim();
    const minUnits = minUnitsRaw === '' ? 0 : Number(minUnitsRaw);
    const minAmt = parseFloat(draft.minimum_order_amount || '0');
    const val = parseFloat(draft.commission_value);
    if (!Number.isFinite(minUnits) || Math.floor(minUnits) !== minUnits || minUnits < 0) {
      return setFormErr('Minimum units must be a whole number of 0 or greater.');
    }
    if (!Number.isFinite(minAmt) || minAmt < 0) {
      return setFormErr('Minimum amount must be 0 or greater.');
    }
    if (!Number.isFinite(val) || val < 0) {
      return setFormErr('Please enter a valid commission amount/percentage.');
    }
    if (draft.commission_type === 'Percentage' && val > 100) {
      return setFormErr('Commission percentage cannot exceed 100%.');
    }

    if (isMasterAllowed && draft.target_type === 'Product' && draft.product_ids.length === 0) {
      return setFormErr('Select at least one product for this commission group.');
    }
    if (isMasterAllowed && draft.target_type === 'Category' && draft.category_ids.length === 0) {
      return setFormErr('Select at least one category for this commission group.');
    }

    let selectedLocIds = Array.isArray(draft.location_ids) ? draft.location_ids : [];
    if (!editingLoc && selectedLocIds.length === 0) {
      if (writeLocationId) selectedLocIds = [writeLocationId];
      else return setFormErr('Please select at least one business location.');
    }

    let body;
    let reqOpts;
    if (editingId && editingLoc) {
      body = {
        edit_scope: 'location',
        location_id: editingLoc.id,
        commission_type: draft.commission_type,
        minimum_units: minUnits,
        minimum_amount: minAmt,
        minimum_order_amount: minAmt,
        commission_value: val,
        status: draft.status,
      };
      if (isMasterAllowed) {
        body.update_master = true;
        body.name = trimmedName;
        body.target_type = draft.target_type;
        body.product_ids = draft.target_type === 'Product' ? draft.product_ids : [];
        body.category_ids = draft.target_type === 'Category' ? draft.category_ids : [];
      }
      reqOpts = { locationId: editingLoc.id };
    } else {
      body = {
        business_id: businessId,
        location_ids: selectedLocIds,
        location_id: selectedLocIds[0],
        name: trimmedName,
        target_type: draft.target_type,
        commission_type: draft.commission_type,
        minimum_units: minUnits,
        minimum_amount: minAmt,
        minimum_order_amount: minAmt,
        commission_value: val,
        status: draft.status,
        product_ids: draft.target_type === 'Product' ? draft.product_ids : [],
        category_ids: draft.target_type === 'Category' ? draft.category_ids : [],
      };
      reqOpts =
        selectedLocIds.length > 1
          ? { locationId: 'all' }
          : selectedLocIds[0]
            ? { locationId: selectedLocIds[0] }
            : undefined;
    }

    setSaving(true);
    try {
      const res = editingId
        ? await AdminApi.put(`/api/sales-commission/groups/${editingId}${bizQuery}`, body, reqOpts)
        : await AdminApi.post(`/api/sales-commission/groups${bizQuery}`, body, reqOpts);
      setModalOpen(false);
      setEditingLoc(null);
      toast(res.message || 'Commission group saved.', 'success');
      await loadAll();
    } catch (err) {
      setFormErr(err.message || 'Failed to save commission group.');
    } finally {
      setSaving(false);
    }
  };

  const getGroupLocOpts = (g) => {
    const gLocId = g.location_id || (Array.isArray(g.location_ids) && g.location_ids[0]);
    return gLocId ? { locationId: gLocId } : undefined;
  };

  const handleToggleStatus = async (g) => {
    const next = g.status === 'Active' ? 'Inactive' : 'Active';
    try {
      const res = await AdminApi.patch(
        `/api/sales-commission/groups/${g.id}/status${bizQuery}`,
        { status: next },
        getGroupLocOpts(g)
      );
      toast(res.message || `Group marked ${next}.`, 'success');
      await loadAll();
    } catch (err) {
      toast(err.message || 'Failed to update status.', 'error');
    }
  };

  const handleDelete = async (g) => {
    const ok = await confirm({
      title: 'Delete Commission Group?',
      itemName: g.name,
      message: 'Future orders will fall back cleanly without affecting completed historical commissions.',
      confirmLabel: 'Delete Group',
      danger: true,
    });
    if (!ok) return;
    try {
      const res = await AdminApi.del(
        `/api/sales-commission/groups/${g.id}${bizQuery}`,
        getGroupLocOpts(g)
      );
      toast(res.message || 'Commission group deleted.', 'success');
      await loadAll();
    } catch (err) {
      toast(err.message || 'Failed to delete commission group.', 'error');
    }
  };

  return (
    <div className="usr-page">
      <header className="usr-header">
        <div className="usr-header-left">
          <div className="usr-header-icon">
            <FiLayers />
          </div>
          <div>
            <h1>Commission Groups</h1>
            <p>Assign Product-based or Category-based commission rules with custom rates and thresholds.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
          <FiPlus />
          <span>Add Commission Group</span>
        </button>
      </header>

      <section className="usr-main-card">
        <div className="usr-card-header">
          <div className="usr-card-title">
            <div className="usr-card-title-icon">
              <FiLayers />
            </div>
            <h2>All Commission Groups ({groups.length})</h2>
          </div>

          <div className="usr-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="usr-search-input"
              placeholder="Search groups, products, categories..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        <div className="usr-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
              Loading commission groups…
            </div>
          ) : filteredGroups.length === 0 ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No commission groups configured</h4>
              <p>Create Product-based or Category-based commission groups to override staff commission rates.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
                <FiPlus /> Add Commission Group
              </button>
            </div>
          ) : (
            <table className="usr-table">
              <thead>
                <tr>
                  <th>Group Name</th>
                  <th>Scope</th>
                  <th>Commission</th>
                  <th>Min. Units</th>
                  <th>Min. Amount</th>
                  <th>Assigned Items</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filteredGroups.map((g) => {
                  const isProd = g.target_type === 'Product';
                  const assignedList = isProd ? g.products || [] : g.categories || [];
                  return (
                    <tr key={g.id}>
                      <td>
                        <div style={{ fontWeight: 700, fontSize: 14, color: '#17213b' }}>{g.name}</div>
                        {(g.locations || g.location_ids) ? (
                          <div style={{ marginTop: 4 }}>
                            <LocationBadges item={g} maxVisible={2} />
                          </div>
                        ) : null}
                      </td>
                      <td>
                        <span className={`adm-badge ${isProd ? 'adm-badge-amber' : 'adm-badge-gray'}`}>
                          {isProd ? <FiPackage size={12} /> : <FiFolder size={12} />}
                          {g.target_type}
                        </span>
                      </td>
                      <td>
                        <strong>
                          {g.commission_type === 'Percentage'
                            ? `${Number(g.commission_value).toFixed(2)}%`
                            : `${Number(g.commission_value).toFixed(2)} (Fixed / unit)`}
                        </strong>
                      </td>
                      <td>{Number(g.minimum_units || 0)}</td>
                      <td>{Number(g.minimum_amount ?? g.minimum_order_amount ?? 0).toFixed(2)}</td>
                      <td>
                        <span style={{ fontSize: 12.5, color: '#475569' }}>
                          {assignedList.length === 0
                            ? 'None'
                            : assignedList
                                .slice(0, 3)
                                .map((x) => x.name)
                                .join(', ') + (assignedList.length > 3 ? ` +${assignedList.length - 3} more` : '')}
                        </span>
                      </td>
                      <td>
                        <span className={`adm-badge ${g.status === 'Active' ? 'adm-badge-green' : 'adm-badge-red'}`}>
                          <span className="adm-status-dot" />
                          {g.status}
                        </span>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          <button type="button" className="adm-act-btn edit" onClick={() => openEdit(g)}>
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className={`adm-act-btn ${g.status === 'Active' ? 'deactivate' : 'activate'}`}
                            onClick={() => handleToggleStatus(g)}
                          >
                            {g.status === 'Active' ? <FiPauseCircle /> : <FiPlayCircle />}
                            {g.status === 'Active' ? 'Deactivate' : 'Activate'}
                          </button>
                          <button type="button" className="adm-act-btn delete" onClick={() => handleDelete(g)}>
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
      </section>

      <AdminModal
        open={modalOpen}
        onClose={() => {
          setModalOpen(false);
          setEditingLoc(null);
        }}
        title={
          editingId
            ? `Edit Commission Group${editingLoc ? ` — ${editingLoc.name}` : ''}`
            : 'Add Commission Group'
        }
        subtitle="Configure Product-based or Category-based commission rules."
        icon={<FiLayers />}
        iconColor="purple"
        size="md"
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => {
                setModalOpen(false);
                setEditingLoc(null);
              }}
            >
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSave}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Save Changes' : 'Create Group'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <EditingLocationBanner location={editingLoc} />

          {editingLoc ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master group name & assigned products/categories across all locations"
              />
            </div>
          ) : (
            <div className="adm-modal-section">
              <LocationPicker
                mode="multi"
                selectedIds={draft.location_ids}
                onChange={(ids) => setDraft((p) => ({ ...p, location_ids: ids }))}
                label="Assign to Locations *"
                hint="Select every location where this commission group applies."
              />
            </div>
          )}

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiLayers /> Group Details
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="cg-name">Commission Group Name *</label>
              <input
                id="cg-name"
                className="adm-input"
                placeholder="e.g., Signature Beverages 10%"
                disabled={Boolean(editingLoc) && !updateMaster}
                value={draft.name}
                onChange={(e) => setDraft((p) => ({ ...p, name: e.target.value }))}
                required
              />
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div className="adm-field">
                <label className="adm-label" htmlFor="cg-target">Rule Target *</label>
                <AdminSelect
                  id="cg-target"
                  value={draft.target_type}
                  disabled={Boolean(editingLoc) && !updateMaster}
                  onChange={(val) => {
                    setPickerSearch('');
                    setDraft((p) => ({ ...p, target_type: val }));
                  }}
                  options={[
                    { value: 'Product', label: 'Product-based' },
                    { value: 'Category', label: 'Category-based' },
                  ]}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="cg-type">Commission Type *</label>
                <AdminSelect
                  id="cg-type"
                  value={draft.commission_type}
                  onChange={(val) => setDraft((p) => ({ ...p, commission_type: val }))}
                  options={[
                    { value: 'Percentage', label: 'Percentage (%)' },
                    { value: 'Fixed', label: 'Fixed Amount (per unit)' },
                  ]}
                />
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div className="adm-field">
                <label className="adm-label" htmlFor="cg-val">
                  {draft.commission_type === 'Percentage' ? (
                    <>
                      <FiPercent /> Commission Percentage (%) *
                    </>
                  ) : (
                    <>
                      <FiDollarSign /> Commission Amount (per unit) *
                    </>
                  )}
                </label>
                <input
                  id="cg-val"
                  type="number"
                  min="0"
                  max={draft.commission_type === 'Percentage' ? '100' : undefined}
                  step="0.01"
                  className="adm-input"
                  placeholder="e.g., 10"
                  value={draft.commission_value}
                  onChange={(e) => setDraft((p) => ({ ...p, commission_value: e.target.value }))}
                  required
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="cg-min-units">
                  <FiHash /> Minimum Units (Optional)
                </label>
                <input
                  id="cg-min-units"
                  type="number"
                  min="0"
                  step="1"
                  className="adm-input"
                  placeholder="0"
                  value={draft.minimum_units}
                  onChange={(e) => setDraft((p) => ({ ...p, minimum_units: e.target.value }))}
                />
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cg-min">
                  <FiDollarSign /> Minimum Amount (Optional)
                </label>
                <input
                  id="cg-min"
                  type="number"
                  min="0"
                  step="0.01"
                  className="adm-input"
                  placeholder="0.00"
                  value={draft.minimum_order_amount}
                  onChange={(e) => setDraft((p) => ({ ...p, minimum_order_amount: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cg-status">
                  <FiCheckCircle /> Status
                </label>
                <AdminSelect
                  id="cg-status"
                  value={draft.status}
                  onChange={(val) => setDraft((p) => ({ ...p, status: val }))}
                  options={[
                    { value: 'Active', label: 'Active' },
                    { value: 'Inactive', label: 'Inactive' },
                  ]}
                />
              </div>
            </div>
            <div style={{ fontSize: 12, color: '#64748b', marginTop: 8 }}>
              Both <strong>Minimum Units</strong> and <strong>Minimum Amount</strong> must be met across matching items. Product groups are evaluated first; non-qualifying items remain eligible for Category groups.
            </div>
          </div>

          <div
            className="adm-modal-section"
            style={{
              marginBottom: 0,
              ...(editingLoc && !updateMaster ? { opacity: 0.55, pointerEvents: 'none' } : {}),
            }}
          >
            <div className="adm-modal-section-title">
              {draft.target_type === 'Product' ? <FiPackage /> : <FiFolder />}{' '}
              {draft.target_type === 'Product'
                ? `Select Products (${draft.product_ids.length} selected)`
                : `Select Categories (${draft.category_ids.length} selected)`}
            </div>

            <div className="adm-field">
              <input
                type="text"
                className="adm-input"
                placeholder={
                  draft.target_type === 'Product' ? 'Filter products…' : 'Filter categories…'
                }
                value={pickerSearch}
                onChange={(e) => setPickerSearch(e.target.value)}
              />
            </div>

            <div
              style={{
                maxHeight: 220,
                overflowY: 'auto',
                border: '1px solid #e2e8f0',
                borderRadius: 10,
                padding: 8,
                background: '#fff',
              }}
            >
              {filteredPickerItems.length === 0 ? (
                <div style={{ padding: 16, textAlign: 'center', color: '#64748b', fontSize: 13 }}>
                  No {draft.target_type === 'Product' ? 'products' : 'categories'} found.
                </div>
              ) : (
                filteredPickerItems.map((item) => {
                  const selectedIds =
                    draft.target_type === 'Product' ? draft.product_ids : draft.category_ids;
                  const checked = selectedIds.includes(item.id);
                  return (
                    <label
                      key={item.id}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 10,
                        padding: '8px 10px',
                        borderRadius: 8,
                        cursor: 'pointer',
                        background: checked ? '#eff6ff' : 'transparent',
                      }}
                    >
                      <span style={{ display: 'flex', alignItems: 'center', gap: 10, fontSize: 13.5 }}>
                        <input
                          type="checkbox"
                          checked={checked}
                          onChange={() => toggleTargetSelection(item.id)}
                        />
                        <span style={{ fontWeight: checked ? 600 : 500, color: '#0f172a' }}>
                          {item.name}
                        </span>
                      </span>
                      {draft.target_type === 'Product' && item.price != null ? (
                        <span style={{ fontSize: 12, color: '#64748b' }}>
                          {Number(item.price).toFixed(2)}
                        </span>
                      ) : null}
                    </label>
                  );
                })
              )}
            </div>
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit Commission Group — ${locEditTarget.name || ''}` : ''}
        record={locEditTarget}
        fields={[
          { name: 'commission_type', label: 'Commission Type', type: 'select', options: ['Percentage', 'Fixed'], defaultValue: 'Percentage' },
          { name: 'commission_value', label: 'Commission Value', type: 'number', min: 0, step: '0.01', defaultValue: 0 },
          { name: 'minimum_units', label: 'Minimum Units', type: 'number', min: 0, step: 1, defaultValue: 0 },
          { name: 'minimum_order_amount', label: 'Minimum Order Amount', type: 'number', min: 0, step: '0.01', defaultValue: 0 },
          { name: 'status', label: 'Status', type: 'select', options: ['Active', 'Inactive'], defaultValue: 'Active' },
        ]}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return {
            commission_type: eff.commission_type || 'Percentage',
            commission_value: eff.commission_value != null ? eff.commission_value : 0,
            minimum_units: eff.minimum_units != null ? eff.minimum_units : 0,
            minimum_order_amount:
              eff.minimum_order_amount != null
                ? eff.minimum_order_amount
                : eff.minimum_amount != null
                  ? eff.minimum_amount
                  : 0,
            status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
          };
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          const valStr =
            eff.commission_type === 'Percentage' ? `${eff.commission_value}%` : `₹${eff.commission_value}`;
          return `${valStr} · Min Units: ${eff.minimum_units || 0} · ${eff.status || 'Active'}`;
        }}
        validateCustomValues={(vals, loc) => {
          const v = Number(vals.commission_value);
          if (!Number.isFinite(v) || v < 0) return `${loc.name}: Commission value must be >= 0.`;
          if (vals.commission_type === 'Percentage' && v > 100) {
            return `${loc.name}: Commission percentage cannot exceed 100%.`;
          }
          return null;
        }}
        onSelectLocation={(loc) => {
          const g = locEditTarget;
          setLocEditTarget(null);
          openEditFormForLocation(g, loc);
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const g = locEditTarget;
          await AdminApi.put(`/api/sales-commission/groups/${g.id}${bizQuery}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: assignments,
          });
          toast('Commission group assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await loadAll();
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
