import React, { useEffect, useMemo, useState } from 'react';
import {
  FiLayers,
  FiPlus,
  FiSearch,
  FiEdit2,
  FiTrash2,
  FiX,
  FiCheckCircle,
  FiPauseCircle,
} from 'react-icons/fi';
import { AdminApi } from '../adminApi';
import {
  AdminModal,
  AdminPagination,
  AdminSelect,
  formatMoney,
  useAdminFeedback,
} from '../adminUi';
import './ModifiersPage.css';

function emptySetDraft() {
  return {
    name: '',
    status: 'Active',
    min_selection: '0',
    max_selection: '1',
    product_ids: [],
    modifier_ids: [],
  };
}

export default function ModifierSetsPage() {
  const { toast, confirm } = useAdminFeedback();

  const [sets, setSets] = useState([]);
  const [stats, setStats] = useState({ total: 0, active: 0, inactive: 0 });
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  // Master catalogs for the picker inside Add/Edit Modal
  const [allProducts, setAllProducts] = useState([]);
  const [allModifiers, setAllModifiers] = useState([]);

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [draft, setDraft] = useState(() => emptySetDraft());
  const [productSearch, setProductSearch] = useState('');
  const [modifierSearch, setModifierSearch] = useState('');
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const loadSets = async (targetPage = page, targetSearch = search, targetStatus = statusFilter) => {
    setLoading(true);
    try {
      const qs = new URLSearchParams({
        page: String(targetPage),
        limit: String(limit),
      });
      if (targetSearch.trim()) qs.set('search', targetSearch.trim());
      if (targetStatus) qs.set('status', targetStatus);

      const res = await AdminApi.get(`/api/modifier-sets?${qs.toString()}`);
      setSets(res.modifier_sets || []);
      setTotal(res.total || 0);
      setTotalPages(res.totalPages || 1);
      if (res.stats) setStats(res.stats);
    } catch (err) {
      toast(err.message || 'Could not load modifier sets.', 'error');
    } finally {
      setLoading(false);
    }
  };

  const loadPickersCatalog = async () => {
    try {
      const [prodRes, modRes] = await Promise.all([
        AdminApi.get('/api/products?all=true'),
        AdminApi.get('/api/modifiers?all=true'),
      ]);
      // Individual products (combos inherit modifier sets via their included items)
      const assignableProducts = (prodRes.products || []).filter(
        (p) => p.product_type !== 'combo'
      );
      setAllProducts(assignableProducts);
      setAllModifiers(modRes.modifiers || []);
    } catch (err) {
      toast(err.message || 'Could not load products or modifiers for selection.', 'error');
    }
  };

  useEffect(() => {
    loadSets(1, '', '');
    loadPickersCatalog();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const openCreateModal = async () => {
    await loadPickersCatalog();
    setEditingId(null);
    setDraft(emptySetDraft());
    setProductSearch('');
    setModifierSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const openEditModal = async (ms) => {
    await loadPickersCatalog();
    setEditingId(ms.id);
    setDraft({
      name: ms.name || '',
      status: ms.status === 'Inactive' ? 'Inactive' : 'Active',
      min_selection: String(ms.min_selection ?? 0),
      max_selection: String(ms.max_selection ?? 1),
      product_ids: Array.isArray(ms.product_ids) ? [...ms.product_ids] : [],
      modifier_ids: Array.isArray(ms.modifier_ids) ? [...ms.modifier_ids] : [],
    });
    setProductSearch('');
    setModifierSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const productById = useMemo(() => {
    const map = new Map();
    for (const p of allProducts) map.set(Number(p.id), p);
    return map;
  }, [allProducts]);

  const modifierById = useMemo(() => {
    const map = new Map();
    for (const m of allModifiers) map.set(Number(m.id), m);
    return map;
  }, [allModifiers]);

  const filteredProducts = useMemo(() => {
    const q = productSearch.trim().toLowerCase();
    if (!q) return allProducts;
    return allProducts.filter(
      (p) =>
        String(p.name || '').toLowerCase().includes(q) ||
        String(p.sku || '').toLowerCase().includes(q) ||
        String(p.category_name || '').toLowerCase().includes(q)
    );
  }, [allProducts, productSearch]);

  const filteredModifiers = useMemo(() => {
    const q = modifierSearch.trim().toLowerCase();
    if (!q) return allModifiers;
    return allModifiers.filter((m) => String(m.name || '').toLowerCase().includes(q));
  }, [allModifiers, modifierSearch]);

  const toggleProductId = (pid) => {
    const id = Number(pid);
    setDraft((prev) => {
      const exists = prev.product_ids.includes(id);
      return {
        ...prev,
        product_ids: exists
          ? prev.product_ids.filter((x) => x !== id)
          : [...prev.product_ids, id],
      };
    });
  };

  const toggleModifierId = (mid) => {
    const id = Number(mid);
    setDraft((prev) => {
      const exists = prev.modifier_ids.includes(id);
      return {
        ...prev,
        modifier_ids: exists
          ? prev.modifier_ids.filter((x) => x !== id)
          : [...prev.modifier_ids, id],
      };
    });
  };

  const handleSave = async (e) => {
    e.preventDefault();
    const cleanName = String(draft.name || '').trim();
    const minVal = Number(draft.min_selection);
    const maxVal = Number(draft.max_selection);

    if (!cleanName) {
      setFormErr('Modifier Set Name is required.');
      return;
    }
    if (!Number.isInteger(minVal) || minVal < 0) {
      setFormErr('Minimum Selection must be a whole number >= 0.');
      return;
    }
    if (!Number.isInteger(maxVal) || maxVal < 1) {
      setFormErr('Maximum Selection must be a whole number >= 1.');
      return;
    }
    if (minVal > maxVal) {
      setFormErr('Minimum Selection cannot be greater than Maximum Selection.');
      return;
    }
    if (draft.modifier_ids.length === 0) {
      setFormErr('Select at least 1 modifier for this Modifier Set.');
      return;
    }

    setSaving(true);
    setFormErr('');
    try {
      const payload = {
        name: cleanName,
        status: draft.status === 'Inactive' ? 'Inactive' : 'Active',
        min_selection: minVal,
        max_selection: maxVal,
        product_ids: draft.product_ids,
        modifier_ids: draft.modifier_ids,
      };
      if (editingId) {
        await AdminApi.put(`/api/modifier-sets/${editingId}`, payload);
        toast('Modifier Set updated successfully.', 'success');
      } else {
        await AdminApi.post('/api/modifier-sets', payload);
        toast('Modifier Set created successfully.', 'success');
      }
      setModalOpen(false);
      await loadSets(editingId ? page : 1, search, statusFilter);
    } catch (err) {
      setFormErr(err.message || 'Failed to save Modifier Set.');
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (ms) => {
    const linkedCount = (ms.products || []).length;
    const ok = await confirm({
      title: `Delete "${ms.name}"?`,
      message:
        linkedCount > 0
          ? `This Modifier Set is currently linked to ${linkedCount} product(s). Deleting it removes those product links for future orders while preserving all past orders and reports.`
          : 'Deleting this Modifier Set preserves all past orders and reports unchanged.',
      confirmText: 'Delete Modifier Set',
      danger: true,
    });
    if (!ok) return;

    try {
      await AdminApi.delete(`/api/modifier-sets/${ms.id}`);
      toast('Modifier Set deleted successfully.', 'success');
      await loadSets(page, search, statusFilter);
    } catch (err) {
      toast(err.message || 'Failed to delete Modifier Set.', 'error');
    }
  };

  return (
    <div className="mod-page">
      <div className="mod-header">
        <div className="mod-header-left">
          <div className="mod-header-icon teal">
            <FiLayers />
          </div>
          <div>
            <h1>Modifier Sets</h1>
            <p>Group modifiers, configure Min/Max limits, and link sets across multiple products.</p>
          </div>
        </div>
        <button type="button" className="am-btn am-btn-primary" onClick={openCreateModal}>
          <FiPlus /> Add Modifier Set
        </button>
      </div>

      <div className="mod-stats-grid">
        <div className="mod-stat-card">
          <div>
            <p>Total Sets</p>
            <h2>{stats.total}</h2>
          </div>
          <div className="mod-stat-icon blue"><FiLayers /></div>
        </div>
        <div className="mod-stat-card">
          <div>
            <p>Active Sets</p>
            <h2 style={{ color: '#16a34a' }}>{stats.active}</h2>
          </div>
          <div className="mod-stat-icon green"><FiCheckCircle /></div>
        </div>
        <div className="mod-stat-card">
          <div>
            <p>Inactive Sets</p>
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
            placeholder="Search by Modifier Set name, product, or modifier…"
            value={search}
            onChange={(e) => {
              const val = e.target.value;
              setSearch(val);
              setPage(1);
              loadSets(1, val, statusFilter);
            }}
          />
        </div>

        <AdminSelect
          value={statusFilter}
          onChange={(val) => {
            setStatusFilter(val);
            setPage(1);
            loadSets(1, search, val);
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
          <div className="mod-empty">Loading modifier sets…</div>
        ) : sets.length === 0 ? (
          <div className="mod-empty">
            No Modifier Sets found. Click <strong>+ Add Modifier Set</strong> to group modifiers and link them to products.
          </div>
        ) : (
          <>
            <table className="mod-table">
              <thead>
                <tr>
                  <th>Modifier Set Name</th>
                  <th>Min / Max Limits</th>
                  <th>Assigned Products</th>
                  <th>Modifiers Included</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {sets.map((ms) => {
                  const prods = ms.products || [];
                  const mods = ms.modifiers || [];
                  return (
                    <tr key={ms.id}>
                      <td><strong>{ms.name}</strong></td>
                      <td>
                        <span className="mod-badge limit">
                          Min {ms.min_selection} · Max {ms.max_selection}
                        </span>
                      </td>
                      <td>
                        {prods.length === 0 ? (
                          <span style={{ color: '#94a3b8', fontSize: 12 }}>No products linked</span>
                        ) : (
                          <div className="mod-chip-list">
                            {prods.slice(0, 4).map((p) => (
                              <span key={p.id} className="mod-chip">{p.name}</span>
                            ))}
                            {prods.length > 4 && (
                              <span className="mod-chip">+{prods.length - 4} more</span>
                            )}
                          </div>
                        )}
                      </td>
                      <td>
                        <div className="mod-chip-list">
                          {mods.slice(0, 4).map((m) => (
                            <span key={m.id} className="mod-chip price-chip">
                              {m.name} (+${formatMoney(m.price)})
                            </span>
                          ))}
                          {mods.length > 4 && (
                            <span className="mod-chip">+{mods.length - 4} more</span>
                          )}
                        </div>
                      </td>
                      <td>
                        <span className={`mod-badge ${ms.status === 'Active' ? 'active' : 'inactive'}`}>
                          {ms.status}
                        </span>
                      </td>
                      <td style={{ textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: 6 }}>
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openEditModal(ms)}
                            title="Edit Modifier Set"
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDelete(ms)}
                            title="Delete Modifier Set"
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

            <AdminPagination
              page={page}
              totalPages={totalPages}
              total={total}
              pageSize={limit}
              itemLabel="modifier sets"
              onPageChange={(nextPage) => {
                setPage(nextPage);
                loadSets(nextPage, search, statusFilter);
              }}
            />
          </>
        )}
      </div>

      <AdminModal
        open={modalOpen}
        onClose={() => !saving && setModalOpen(false)}
        title={editingId ? 'Edit Modifier Set' : 'Add Modifier Set'}
        subtitle="Configure selection rules, modifiers, and assigned products."
        icon={<FiLayers />}
        iconColor="green"
        size="lg"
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
              form="modifier-set-form"
              className="am-btn am-btn-primary"
              disabled={saving}
            >
              {saving ? 'Saving…' : editingId ? 'Save Changes' : 'Create Modifier Set'}
            </button>
          </>
        )}
      >
        <form id="modifier-set-form" onSubmit={handleSave}>
          {formErr ? <div className="mod-error-box">{formErr}</div> : null}

          {/* A. Basic Details */}
          <div className="am-form-grid" style={{ marginBottom: 14 }}>
            <div className="am-form-group">
              <label className="am-label">Modifier Set Name *</label>
              <input
                type="text"
                className="am-input"
                placeholder="e.g., Pizza Toppings, Burger Options"
                maxLength={150}
                value={draft.name}
                onChange={(e) => setDraft((p) => ({ ...p, name: e.target.value }))}
                autoFocus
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
          </div>

          {/* D. Selection Limits */}
          <div style={{ marginBottom: 16 }}>
            <div className="mod-limits-grid">
              <div className="am-form-group">
                <label className="am-label">Minimum Selection *</label>
                <input
                  type="number"
                  className="am-input"
                  min="0"
                  step="1"
                  value={draft.min_selection}
                  onChange={(e) => setDraft((p) => ({ ...p, min_selection: e.target.value }))}
                />
              </div>
              <div className="am-form-group">
                <label className="am-label">Maximum Selection *</label>
                <input
                  type="number"
                  className="am-input"
                  min="1"
                  step="1"
                  value={draft.max_selection}
                  onChange={(e) => setDraft((p) => ({ ...p, max_selection: e.target.value }))}
                />
              </div>
            </div>
            <div className="mod-hint-box">
              Set <strong>Min = 0</strong> for optional selection or <strong>Min &ge; 1</strong> for required selection.
              Limits control the total selected modifier quantity across this set (the same modifier can be selected multiple times up to Max).
            </div>
          </div>

          {/* B. Product Selection */}
          <div className="mod-selector-box" style={{ marginBottom: 16 }}>
            <div className="mod-selector-head">
              <div>
                <strong style={{ fontSize: 13.5 }}>Assign Products ({draft.product_ids.length} selected)</strong>
                <div style={{ fontSize: 11.5, color: '#64748b' }}>
                  Select one or multiple products that will display this Modifier Set on POS.
                </div>
              </div>
              {filteredProducts.length > 0 && (
                <div style={{ display: 'flex', gap: 6 }}>
                  <button
                    type="button"
                    className="adm-act-btn edit"
                    onClick={() =>
                      setDraft((p) => {
                        const next = new Set(p.product_ids);
                        for (const fp of filteredProducts) next.add(Number(fp.id));
                        return { ...p, product_ids: Array.from(next) };
                      })
                    }
                  >
                    Select Filtered
                  </button>
                  {draft.product_ids.length > 0 && (
                    <button
                      type="button"
                      className="adm-act-btn delete"
                      onClick={() => setDraft((p) => ({ ...p, product_ids: [] }))}
                    >
                      Clear All
                    </button>
                  )}
                </div>
              )}
            </div>

            {draft.product_ids.length > 0 && (
              <div className="mod-chip-list" style={{ maxWidth: '100%', marginBottom: 8 }}>
                {draft.product_ids.map((pid) => {
                  const prod = productById.get(Number(pid));
                  return (
                    <span
                      key={pid}
                      className="mod-chip removable"
                      onClick={() => toggleProductId(pid)}
                      title="Click to remove"
                    >
                      {prod ? prod.name : `Product #${pid}`}
                      <button type="button"><FiX /></button>
                    </span>
                  );
                })}
              </div>
            )}

            <div className="mod-search-wrap" style={{ minWidth: '100%' }}>
              <FiSearch />
              <input
                type="text"
                className="mod-search-input"
                placeholder="Search products by name, category, or SKU…"
                value={productSearch}
                onChange={(e) => setProductSearch(e.target.value)}
              />
            </div>

            <div className="mod-selector-list">
              {filteredProducts.length === 0 ? (
                <div style={{ padding: 14, textAlign: 'center', color: '#94a3b8', fontSize: 12.5 }}>
                  No matching products found.
                </div>
              ) : (
                filteredProducts.map((prod) => {
                  const checked = draft.product_ids.includes(Number(prod.id));
                  return (
                    <label key={prod.id} className={`mod-selector-row ${checked ? 'selected' : ''}`}>
                      <span className="mod-selector-row-left">
                        <input
                          type="checkbox"
                          checked={checked}
                          onChange={() => toggleProductId(prod.id)}
                        />
                        <span>
                          <span className="mod-selector-name">{prod.name}</span>
                          {prod.category_name ? (
                            <span className="mod-selector-meta"> · {prod.category_name}</span>
                          ) : null}
                        </span>
                      </span>
                      <span className="mod-selector-meta">${formatMoney(prod.price)}</span>
                    </label>
                  );
                })
              )}
            </div>
          </div>

          {/* C. Modifier Selection */}
          <div className="mod-selector-box">
            <div className="mod-selector-head">
              <div>
                <strong style={{ fontSize: 13.5 }}>Select Modifiers * ({draft.modifier_ids.length} selected)</strong>
                <div style={{ fontSize: 11.5, color: '#64748b' }}>
                  Pick individual modifiers with their additional prices for this set.
                </div>
              </div>
            </div>

            {draft.modifier_ids.length > 0 && (
              <div className="mod-chip-list" style={{ maxWidth: '100%', marginBottom: 8 }}>
                {draft.modifier_ids.map((mid) => {
                  const m = modifierById.get(Number(mid));
                  return (
                    <span
                      key={mid}
                      className="mod-chip price-chip"
                      style={{ cursor: 'pointer' }}
                      onClick={() => toggleModifierId(mid)}
                      title="Click to remove"
                    >
                      {m ? `${m.name} (+$${formatMoney(m.price)})` : `Modifier #${mid}`}
                      <button type="button"><FiX /></button>
                    </span>
                  );
                })}
              </div>
            )}

            <div className="mod-search-wrap" style={{ minWidth: '100%' }}>
              <FiSearch />
              <input
                type="text"
                className="mod-search-input"
                placeholder="Search modifiers by name…"
                value={modifierSearch}
                onChange={(e) => setModifierSearch(e.target.value)}
              />
            </div>

            <div className="mod-selector-list">
              {filteredModifiers.length === 0 ? (
                <div style={{ padding: 14, textAlign: 'center', color: '#94a3b8', fontSize: 12.5 }}>
                  No modifiers found. Create modifiers first in the Modifiers section.
                </div>
              ) : (
                filteredModifiers.map((m) => {
                  const checked = draft.modifier_ids.includes(Number(m.id));
                  return (
                    <label key={m.id} className={`mod-selector-row ${checked ? 'selected' : ''}`}>
                      <span className="mod-selector-row-left">
                        <input
                          type="checkbox"
                          checked={checked}
                          onChange={() => toggleModifierId(m.id)}
                        />
                        <span className="mod-selector-name">
                          {m.name}
                          {m.status === 'Inactive' ? (
                            <span className="mod-badge inactive" style={{ marginLeft: 6 }}>Inactive</span>
                          ) : null}
                        </span>
                      </span>
                      <span className="mod-chip price-chip">+${formatMoney(m.price)}</span>
                    </label>
                  );
                })
              )}
            </div>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
