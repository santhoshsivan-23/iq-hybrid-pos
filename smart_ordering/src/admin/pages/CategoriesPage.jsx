import React, { useEffect, useState } from 'react';
import {
  FiCheckCircle,
  FiEdit2,
  FiFileText,
  FiFolder,
  FiLayers,
  FiPauseCircle,
  FiPlus,
  FiSave,
  FiSearch,
  FiTag,
  FiTrash2,
  FiX,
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
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './CategoriesPage.css';

export default function CategoriesPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [categories, setCategories] = useState([]);
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingLocation, setEditingLocation] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [form, setForm] = useState({
    name: '',
    description: '',
    status: 'Active',
    display_order: '0',
    location_ids: [],
  });
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const load = async (targetPage = page, targetSearch = search) => {
    setLoading(true);
    try {
      let url = `/api/categories?page=${targetPage}&limit=${limit}`;
      if (targetSearch.trim()) url += `&search=${encodeURIComponent(targetSearch.trim())}`;
      const payload = await AdminApi.get(url);
      setCategories(payload.categories || []);
      const pg = payload.pagination || {};
      setTotal(pg.total || 0);
      setTotalPages(pg.totalPages || 1);
    } catch (err) {
      toast(err.message || 'Could not load categories.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const t = setTimeout(() => {
      load(page, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, search, locVersion]);

  const openCategoryFormModal = (cat = null, locationObj = null) => {
    setFormErr('');
    setEditingLocation(locationObj || null);
    setUpdateMaster(false);
    if (cat) {
      const eff = locationObj ? getEffectiveValuesForLocation(cat, locationObj.id) : cat;
      setEditingId(cat.id);
      setForm({
        name: eff.name || cat.name || '',
        description: eff.description ?? cat.description ?? '',
        status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
        display_order: String(eff.display_order ?? 0),
        location_ids: Array.isArray(cat.location_ids)
          ? cat.location_ids
          : cat.location_id
            ? [cat.location_id]
            : writeLocationId
              ? [writeLocationId]
              : [],
      });
    } else {
      setEditingId(null);
      setForm({
        name: '',
        description: '',
        status: 'Active',
        display_order: '0',
        location_ids: writeLocationId ? [writeLocationId] : [],
      });
    }
    setModalOpen(true);
  };

  const openModal = (cat = null) => {
    if (!cat) {
      openCategoryFormModal(null, null);
      return;
    }
    setLocEditTarget(cat);
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const isMasterAllowed = !editingLocation || updateMaster;
    if (isMasterAllowed && !form.name.trim()) return setFormErr('Category name is required.');
    if (!editingLocation && (!Array.isArray(form.location_ids) || form.location_ids.length === 0)) {
      return setFormErr('Select at least one business location.');
    }

    const parsedOrder = Math.max(0, parseInt(form.display_order, 10) || 0);
    let body;
    let reqOpts;
    if (editingId && editingLocation) {
      body = {
        edit_scope: 'location',
        location_id: editingLocation.id,
        status: form.status === 'Inactive' ? 'Inactive' : 'Active',
        display_order: parsedOrder,
      };
      if (isMasterAllowed) {
        body.update_master = true;
        body.name = form.name.trim();
        body.description = form.description.trim() || null;
      }
      reqOpts = { locationId: editingLocation.id };
    } else {
      body = {
        name: form.name.trim(),
        description: form.description.trim() || null,
        status: form.status === 'Inactive' ? 'Inactive' : 'Active',
        display_order: parsedOrder,
        location_ids: form.location_ids,
      };
    }

    setSaving(true);
    try {
      if (editingId) {
        await AdminApi.put(`/api/categories/${editingId}`, body, reqOpts);
        toast('Category updated.', 'success');
      } else {
        await AdminApi.post('/api/categories', body);
        toast('Category created.', 'success');
      }
      setModalOpen(false);
      await load(page, search);
    } catch (err) {
      setFormErr(err.message || 'Failed to save category.');
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (cat) => {
    const ok = await confirm({
      title: 'Delete Category?',
      itemName: cat.name,
      message: 'Products filed under this category keep their record but lose this category assignment. This cannot be undone.',
      confirmLabel: 'Delete Category',
      danger: true,
    });
    if (!ok) return;
    try {
      await AdminApi.del(`/api/categories/${cat.id}`);
      toast('Category deleted.', 'success');
      await load(page, search);
    } catch (err) {
      toast(err.message || 'Failed to delete category.', 'error');
    }
  };

  const activeCount = categories.filter((c) => c.status !== 'Inactive').length;
  const inactiveCount = categories.length - activeCount;

  return (
    <div className="cat-page">
      <header className="cat-header">
        <div className="cat-header-left">
          <div className="cat-header-icon">
            <FiFolder />
          </div>
          <div>
            <h1>Category Management</h1>
            <p>Create and organize menu categories to manage your restaurant&apos;s POS efficiently.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={() => openModal(null)}>
          <FiPlus />
          <span>Add Category</span>
        </button>
      </header>

      <section className="cat-stats-grid">
        <div className="cat-stat-card">
          <div>
            <p>Total Categories</p>
            <h2>{total}</h2>
          </div>
          <div className="cat-stat-icon green">
            <FiLayers />
          </div>
        </div>
        <div className="cat-stat-card">
          <div>
            <p>Active</p>
            <h2 style={{ color: '#15933e' }}>{activeCount}</h2>
          </div>
          <div className="cat-stat-icon blue">
            <FiCheckCircle />
          </div>
        </div>
        <div className="cat-stat-card">
          <div>
            <p>Inactive</p>
            <h2 style={{ color: '#ed8700' }}>{inactiveCount}</h2>
          </div>
          <div className="cat-stat-icon orange">
            <FiPauseCircle />
          </div>
        </div>
      </section>

      <section className="cat-main-card">
        <div className="cat-card-header">
          <div className="cat-card-title">
            <div className="cat-card-title-icon">
              <FiLayers />
            </div>
            <span>All Categories</span>
          </div>
          <div className="cat-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="cat-search-input"
              placeholder="Search category or description..."
              value={search}
              onChange={(e) => {
                setSearch(e.target.value);
                setPage(1);
              }}
            />
          </div>
        </div>

        <div className="cat-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading categories…</div>
          ) : total === 0 && !search ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No categories yet. Categories group the menu in the POS — click <strong>Add Category</strong> to start.
            </div>
          ) : !categories.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No categories match your search.
            </div>
          ) : (
            <table className="cat-table">
              <thead>
                <tr>
                  <th style={{ width: '30%' }}>Name</th>
                  <th style={{ width: '36%' }}>Description</th>
                  <th style={{ width: '18%' }}>Status</th>
                  <th style={{ width: '16%', textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {categories.map((c, idx) => {
                  const isActive = c.status !== 'Inactive';
                  return (
                    <tr key={c.id}>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                          <div className={`cat-icon-box t${idx % 5}`}>
                            <FiTag />
                          </div>
                          <div>
                            <strong style={{ fontSize: 14, color: '#111827' }}>{c.name}</strong>
                            {(c.locations || c.location_ids) ? (
                              <div style={{ marginTop: 4 }}>
                                <LocationBadges item={c} maxVisible={2} />
                              </div>
                            ) : null}
                          </div>
                        </div>
                      </td>
                      <td>
                        <span style={{ color: '#475569' }}>{c.description || '—'}</span>
                      </td>
                      <td>
                        <span className={`adm-badge ${isActive ? 'adm-badge-green' : 'adm-badge-red'}`}>
                          <span className="adm-status-dot" />
                          {isActive ? 'Active' : 'Inactive'}
                        </span>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openModal(c)}
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDelete(c)}
                          >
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

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={total}
          limit={limit}
          label="categories"
          onPageChange={setPage}
        />
      </section>

      {/* ADD / EDIT CATEGORY MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title={
          editingId
            ? `Edit Category${editingLocation ? ` — ${editingLocation.name}` : ''}`
            : 'Add Category'
        }
        subtitle="Categories appear on POS menu tabs immediately after saving."
        icon={<FiFolder />}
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
              <span>{saving ? 'Saving…' : editingId ? 'Save Changes' : 'Save Category'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <EditingLocationBanner location={editingLocation} />

          {editingLocation ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master name & description across all locations"
              />
            </div>
          ) : (
            <div className="adm-modal-section">
              <LocationPicker
                mode="multi"
                includeInactive={Boolean(editingId)}
                selectedIds={form.location_ids}
                onChange={(ids) => setForm((p) => ({ ...p, location_ids: ids }))}
                label="Visible in Locations *"
              />
            </div>
          )}

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiFolder /> Category Details
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="cat-form-name">
                <FiTag /> Category Name *
              </label>
              <input
                id="cat-form-name"
                className="adm-input"
                placeholder="e.g. Fast Food, Beverages"
                value={form.name}
                disabled={Boolean(editingLocation) && !updateMaster}
                onChange={(e) => setForm((p) => ({ ...p, name: e.target.value }))}
                required
              />
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="cat-form-desc">
                <FiFileText /> Description
              </label>
              <input
                id="cat-form-desc"
                className="adm-input"
                placeholder="Short description for staff"
                value={form.description}
                disabled={Boolean(editingLocation) && !updateMaster}
                onChange={(e) => setForm((p) => ({ ...p, description: e.target.value }))}
              />
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cat-form-status">
                  <FiCheckCircle /> Status
                </label>
                <AdminSelect
                  id="cat-form-status"
                  value={form.status}
                  onChange={(val) => setForm((p) => ({ ...p, status: val }))}
                  options={[
                    { value: 'Active', label: 'Active' },
                    { value: 'Inactive', label: 'Inactive' },
                  ]}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cat-form-order">
                  Display Order
                </label>
                <input
                  id="cat-form-order"
                  className="adm-input"
                  type="number"
                  min="0"
                  step="1"
                  value={form.display_order}
                  onChange={(e) => setForm((p) => ({ ...p, display_order: e.target.value }))}
                />
              </div>
            </div>
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit Category — ${locEditTarget.name || ''}` : ''}
        record={locEditTarget}
        fields={[
          { name: 'status', label: 'Status', type: 'select', options: ['Active', 'Inactive'], defaultValue: 'Active' },
          { name: 'display_order', label: 'Display Order', type: 'number', min: 0, step: 1, defaultValue: 0 },
        ]}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          const st = eff.status || 'Active';
          const ord = eff.display_order !== undefined && eff.display_order !== null ? eff.display_order : 0;
          return `${st} · Display Order: ${ord}`;
        }}
        onSelectLocation={async (loc) => {
          const rec = locEditTarget;
          setLocEditTarget(null);
          try {
            const res = await AdminApi.get(`/api/categories/${rec.id}`, { locationId: loc.id });
            openCategoryFormModal(res?.category || rec, loc);
          } catch {
            openCategoryFormModal(rec, loc);
          }
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const rec = locEditTarget;
          await AdminApi.put(`/api/categories/${rec.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: assignments,
          });
          toast('Category assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await load(page, search);
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
