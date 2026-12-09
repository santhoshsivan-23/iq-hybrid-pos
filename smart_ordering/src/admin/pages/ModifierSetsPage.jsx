import React, { useCallback, useEffect, useRef, useState } from 'react';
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

function emptySetDraft(defaultLocIds = []) {
  return {
    name: '',
    status: 'Active',
    min_selection: '0',
    max_selection: '1',
    product_ids: [],
    modifier_ids: [],
    location_ids: defaultLocIds,
  };
}

function mergeItemsById(prev, items) {
  if (!Array.isArray(items) || items.length === 0) return prev;
  const next = new Map(prev);
  for (const item of items) {
    if (item && item.id != null) {
      next.set(Number(item.id), item);
    }
  }
  return next;
}

/**
 * Event-driven on-demand debounced search hook.
 * Only queries when input text is non-empty; clears results cleanly without
 * making network calls when blank or reset.
 */
function useOnDemandSearch({ fetchResults, onLoaded, debounceMs = 250 }) {
  const [query, setQuery] = useState('');
  const [results, setResults] = useState([]);
  const [searching, setSearching] = useState(false);
  const [error, setError] = useState('');
  const seqRef = useRef(0);
  const timerRef = useRef(null);

  const cancelPending = useCallback(() => {
    if (timerRef.current) {
      clearTimeout(timerRef.current);
      timerRef.current = null;
    }
    seqRef.current += 1;
  }, []);

  useEffect(() => cancelPending, [cancelPending]);

  const reset = useCallback(() => {
    cancelPending();
    setQuery('');
    setResults([]);
    setSearching(false);
    setError('');
  }, [cancelPending]);

  const onQueryChange = useCallback((nextValue) => {
    cancelPending();
    const raw = String(nextValue || '');
    setQuery(raw);

    const trimmed = raw.trim();
    if (!trimmed) {
      setResults([]);
      setSearching(false);
      setError('');
      return;
    }

    const currentSeq = seqRef.current;
    setSearching(true);
    setError('');

    timerRef.current = setTimeout(async () => {
      try {
        const items = await fetchResults(trimmed);
        if (seqRef.current !== currentSeq) return;
        const list = Array.isArray(items) ? items : [];
        setResults(list);
        if (list.length > 0 && typeof onLoaded === 'function') {
          onLoaded(list);
        }
      } catch (err) {
        if (seqRef.current !== currentSeq) return;
        setResults([]);
        setError(err?.message || 'Search failed. Please try again.');
      } finally {
        if (seqRef.current === currentSeq) {
          setSearching(false);
        }
      }
    }, debounceMs);
  }, [cancelPending, debounceMs, fetchResults, onLoaded]);

  return { query, results, searching, error, onQueryChange, reset };
}

function SelectorSearchBox({
  title,
  subtitle,
  selectedIds,
  itemCache,
  onToggleId,
  onSelectFiltered,
  onClearAll,
  searchValue,
  onSearchChange,
  searchPlaceholder,
  searching,
  searchError,
  results,
  emptyPrompt,
  searchingLabel,
  chipClassName,
  formatChipLabel,
  renderRowLeft,
  renderRowRight,
  marginBottom = 0,
}) {
  const hasQuery = String(searchValue || '').trim().length > 0;

  return (
    <div className="mod-selector-box" style={marginBottom ? { marginBottom } : undefined}>
      <div className="mod-selector-head">
        <div>
          <strong style={{ fontSize: 13.5 }}>{title}</strong>
          <div style={{ fontSize: 11.5, color: '#64748b' }}>{subtitle}</div>
        </div>
        {(results.length > 0 || selectedIds.length > 0) && (
          <div style={{ display: 'flex', gap: 6 }}>
            {results.length > 0 && (
              <button type="button" className="adm-act-btn edit" onClick={onSelectFiltered}>
                Select Filtered
              </button>
            )}
            {selectedIds.length > 0 && (
              <button type="button" className="adm-act-btn delete" onClick={onClearAll}>
                Clear All
              </button>
            )}
          </div>
        )}
      </div>

      {selectedIds.length > 0 && (
        <div className="mod-chip-list" style={{ maxWidth: '100%', marginBottom: 8 }}>
          {selectedIds.map((id) => {
            const cached = itemCache.get(Number(id));
            return (
              <span
                key={id}
                className={chipClassName}
                style={{ cursor: 'pointer' }}
                onClick={() => onToggleId(id)}
                title="Click to remove"
              >
                {formatChipLabel(cached, id)}
                <button type="button" aria-label="Remove item"><FiX /></button>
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
          placeholder={searchPlaceholder}
          value={searchValue}
          onChange={(e) => onSearchChange(e.target.value)}
        />
        {searchValue ? (
          <button
            type="button"
            className="mod-search-clear"
            onClick={() => onSearchChange('')}
            title="Clear search"
            aria-label="Clear search"
          >
            <FiX />
          </button>
        ) : null}
      </div>

      <div className="mod-selector-list">
        {!hasQuery ? (
          <div style={{ padding: 14, textAlign: 'center', color: '#94a3b8', fontSize: 12.5 }}>
            {emptyPrompt}
          </div>
        ) : searching ? (
          <div style={{ padding: 14, textAlign: 'center', color: '#64748b', fontSize: 12.5 }}>
            {searchingLabel}
          </div>
        ) : searchError ? (
          <div style={{ padding: 14, textAlign: 'center', color: '#b91c1c', fontSize: 12.5 }}>
            {searchError}
          </div>
        ) : results.length === 0 ? (
          <div style={{ padding: 14, textAlign: 'center', color: '#94a3b8', fontSize: 12.5 }}>
            No matches found for &ldquo;{searchValue.trim()}&rdquo;.
          </div>
        ) : (
          results.map((item) => {
            const checked = selectedIds.includes(Number(item.id));
            return (
              <label key={item.id} className={`mod-selector-row ${checked ? 'selected' : ''}`}>
                <span className="mod-selector-row-left">
                  <input
                    type="checkbox"
                    checked={checked}
                    onChange={() => onToggleId(item.id)}
                  />
                  {renderRowLeft(item)}
                </span>
                {renderRowRight(item)}
              </label>
            );
          })
        )}
      </div>
    </div>
  );
}

export default function ModifierSetsPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [sets, setSets] = useState([]);
  const [stats, setStats] = useState({ total: 0, active: 0, inactive: 0 });
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  // On-demand cache storing metadata only for items seen in edits or searches
  const [productCache, setProductCache] = useState(() => new Map());
  const [modifierCache, setModifierCache] = useState(() => new Map());

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingLoc, setEditingLoc] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [draft, setDraft] = useState(() => emptySetDraft());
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

  useEffect(() => {
    setPage(1);
    loadSets(1, search, statusFilter);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [locVersion]);

  const searchProducts = useCallback(async (trimmed) => {
    const qs = new URLSearchParams({
      search: trimmed,
      product_type_not: 'combo',
      limit: '100',
    });
    const res = await AdminApi.get(`/api/products?${qs.toString()}`);
    return (res.products || []).filter((p) => p.product_type !== 'combo');
  }, []);

  const searchModifiers = useCallback(async (trimmed) => {
    const qs = new URLSearchParams({
      search: trimmed,
      limit: '100',
    });
    const res = await AdminApi.get(`/api/modifiers?${qs.toString()}`);
    return res.modifiers || [];
  }, []);

  const handleProductsLoaded = useCallback((items) => {
    setProductCache((prev) => mergeItemsById(prev, items));
  }, []);

  const handleModifiersLoaded = useCallback((items) => {
    setModifierCache((prev) => mergeItemsById(prev, items));
  }, []);

  const {
    query: productSearch,
    results: filteredProducts,
    searching: searchingProducts,
    error: productSearchErr,
    onQueryChange: setProductSearch,
    reset: resetProductSearch,
  } = useOnDemandSearch({
    fetchResults: searchProducts,
    onLoaded: handleProductsLoaded,
  });

  const {
    query: modifierSearch,
    results: filteredModifiers,
    searching: searchingModifiers,
    error: modifierSearchErr,
    onQueryChange: setModifierSearch,
    reset: resetModifierSearch,
  } = useOnDemandSearch({
    fetchResults: searchModifiers,
    onLoaded: handleModifiersLoaded,
  });

  const closeModal = () => {
    setModalOpen(false);
    setEditingLoc(null);
    setUpdateMaster(false);
    resetProductSearch();
    resetModifierSearch();
  };

  const openCreateModal = () => {
    setEditingId(null);
    setEditingLoc(null);
    setUpdateMaster(false);
    setDraft(emptySetDraft(writeLocationId ? [writeLocationId] : []));
    resetProductSearch();
    resetModifierSearch();
    setFormErr('');
    setModalOpen(true);
  };

  const openSetFormForLocation = async (ms, loc = null) => {
    let source = ms;
    try {
      const res = await AdminApi.get(
        `/api/modifier-sets/${ms.id}`,
        loc ? { locationId: loc.id } : undefined
      );
      if (res && res.modifier_set) source = res.modifier_set;
    } catch {
      // Fall back to row payload already loaded on the table
    }

    if (Array.isArray(source.products) && source.products.length > 0) {
      setProductCache((prev) => mergeItemsById(prev, source.products));
    }
    if (Array.isArray(source.modifiers) && source.modifiers.length > 0) {
      setModifierCache((prev) => mergeItemsById(prev, source.modifiers));
    }

    const eff = loc ? getEffectiveValuesForLocation(source, loc.id) : source;
    setEditingId(source.id);
    setEditingLoc(loc || null);
    setUpdateMaster(false);
    setDraft({
      name: eff.name || source.name || '',
      status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
      min_selection: String(eff.min_selection ?? source.min_selection ?? 0),
      max_selection: String(eff.max_selection ?? source.max_selection ?? 1),
      product_ids: Array.isArray(source.product_ids)
        ? source.product_ids.map(Number).filter((n) => n > 0)
        : [],
      modifier_ids: Array.isArray(source.modifier_ids)
        ? source.modifier_ids.map(Number).filter((n) => n > 0)
        : [],
      location_ids: Array.isArray(source.location_ids)
        ? source.location_ids
        : source.location_id
          ? [source.location_id]
          : writeLocationId
            ? [writeLocationId]
            : [],
    });
    resetProductSearch();
    resetModifierSearch();
    setFormErr('');
    setModalOpen(true);
  };

  const openEditModal = (ms) => {
    setLocEditTarget(ms);
  };

  const toggleDraftId = (field, rawId) => {
    const id = Number(rawId);
    setDraft((prev) => {
      const current = prev[field] || [];
      const exists = current.includes(id);
      return {
        ...prev,
        [field]: exists ? current.filter((x) => x !== id) : [...current, id],
      };
    });
  };

  const selectAllFiltered = (field, items) => {
    if (!Array.isArray(items) || items.length === 0) return;
    setDraft((prev) => {
      const next = new Set(prev[field] || []);
      for (const item of items) {
        if (item && item.id != null) next.add(Number(item.id));
      }
      return { ...prev, [field]: Array.from(next) };
    });
  };

  const handleSave = async (e) => {
    e.preventDefault();
    const cleanName = String(draft.name || '').trim();
    const minRaw = String(draft.min_selection ?? '').trim();
    const maxRaw = String(draft.max_selection ?? '').trim();
    const minVal = Number(minRaw);
    const maxVal = Number(maxRaw);
    const isMasterAllowed = !editingLoc || updateMaster;

    if (isMasterAllowed && !cleanName) {
      setFormErr('Modifier Set Name is required.');
      return;
    }
    if (!minRaw || !Number.isInteger(minVal) || minVal < 0) {
      setFormErr('Minimum Selection must be a whole number >= 0.');
      return;
    }
    if (!maxRaw || !Number.isInteger(maxVal) || maxVal < 1) {
      setFormErr('Maximum Selection must be a whole number >= 1.');
      return;
    }
    if (minVal > maxVal) {
      setFormErr('Minimum Selection cannot be greater than Maximum Selection.');
      return;
    }
    if (isMasterAllowed && draft.modifier_ids.length === 0) {
      setFormErr('Select at least 1 modifier for this Modifier Set.');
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
          status: draft.status === 'Inactive' ? 'Inactive' : 'Active',
          min_selection: minVal,
          max_selection: maxVal,
        };
        if (isMasterAllowed) {
          payload.update_master = true;
          payload.name = cleanName;
          payload.product_ids = draft.product_ids;
          payload.modifier_ids = draft.modifier_ids;
        }
        reqOpts = { locationId: editingLoc.id };
      } else {
        payload = {
          name: cleanName,
          status: draft.status === 'Inactive' ? 'Inactive' : 'Active',
          min_selection: minVal,
          max_selection: maxVal,
          product_ids: draft.product_ids,
          modifier_ids: draft.modifier_ids,
          location_ids: draft.location_ids,
        };
      }
      if (editingId) {
        await AdminApi.put(`/api/modifier-sets/${editingId}`, payload, reqOpts);
        toast('Modifier Set updated successfully.', 'success');
      } else {
        await AdminApi.post('/api/modifier-sets', payload);
        toast('Modifier Set created successfully.', 'success');
      }
      closeModal();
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
      await AdminApi.del(`/api/modifier-sets/${ms.id}`);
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
            <h1>Modifier Set</h1>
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
                      <td>
                        <strong>{ms.name}</strong>
                        {(ms.locations || ms.location_ids) ? (
                          <div style={{ marginTop: 4 }}>
                            <LocationBadges item={ms} maxVisible={2} />
                          </div>
                        ) : null}
                      </td>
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
                              {m.name} (+{formatMoney(m.price)})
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
        onClose={() => !saving && closeModal()}
        title={
          editingId
            ? `Edit Modifier Set${editingLoc ? ` — ${editingLoc.name}` : ''}`
            : 'Add Modifier Set'
        }
        subtitle="Configure selection rules, modifiers, and assigned products."
        icon={<FiLayers />}
        iconColor="green"
        size="lg"
        footer={(
          <>
            <button
              type="button"
              className="am-btn am-btn-secondary"
              onClick={closeModal}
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

          <EditingLocationBanner location={editingLoc} />

          {editingLoc ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master name & product/modifier links across all locations"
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

          {/* A. Basic Details */}
          <div className="am-form-grid" style={{ marginBottom: 14 }}>
            <div className="am-form-group">
              <label className="am-label">Modifier Set Name *</label>
              <input
                type="text"
                className="am-input"
                placeholder="e.g., Pizza Toppings, Burger Options"
                maxLength={150}
                disabled={Boolean(editingLoc) && !updateMaster}
                value={draft.name}
                onChange={(e) => setDraft((p) => ({ ...p, name: e.target.value }))}
                autoFocus={!editingLoc}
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

          {/* B. Product Selection (on-demand search; never loads all products by default) */}
          <div style={editingLoc && !updateMaster ? { opacity: 0.55, pointerEvents: 'none' } : undefined}>
          <SelectorSearchBox
            title={`Assign Products (${draft.product_ids.length} selected)`}
            subtitle="Search products to assign them to this Modifier Set on POS."
            selectedIds={draft.product_ids}
            itemCache={productCache}
            onToggleId={(id) => toggleDraftId('product_ids', id)}
            onSelectFiltered={() => selectAllFiltered('product_ids', filteredProducts)}
            onClearAll={() => setDraft((p) => ({ ...p, product_ids: [] }))}
            searchValue={productSearch}
            onSearchChange={setProductSearch}
            searchPlaceholder="Search products by name, category, or SKU…"
            searching={searchingProducts}
            searchError={productSearchErr}
            results={filteredProducts}
            emptyPrompt="Type a product name, category, or SKU above to search and assign products."
            searchingLabel="Searching products…"
            chipClassName="mod-chip removable"
            formatChipLabel={(prod, pid) => (prod ? prod.name : `Product #${pid}`)}
            renderRowLeft={(prod) => (
              <span>
                <span className="mod-selector-name">{prod.name}</span>
                {prod.category_name ? (
                  <span className="mod-selector-meta"> · {prod.category_name}</span>
                ) : null}
                {prod.sku ? (
                  <span className="mod-selector-meta"> · SKU: {prod.sku}</span>
                ) : null}
              </span>
            )}
            renderRowRight={(prod) => (
              <span className="mod-selector-meta">{formatMoney(prod.price)}</span>
            )}
            marginBottom={16}
          />

          {/* C. Modifier Selection (on-demand search; never loads all modifiers by default) */}
          <SelectorSearchBox
            title={`Select Modifiers * (${draft.modifier_ids.length} selected)`}
            subtitle="Search and pick individual modifiers with their additional prices for this set."
            selectedIds={draft.modifier_ids}
            itemCache={modifierCache}
            onToggleId={(id) => toggleDraftId('modifier_ids', id)}
            onSelectFiltered={() => selectAllFiltered('modifier_ids', filteredModifiers)}
            onClearAll={() => setDraft((p) => ({ ...p, modifier_ids: [] }))}
            searchValue={modifierSearch}
            onSearchChange={setModifierSearch}
            searchPlaceholder="Search modifiers by name…"
            searching={searchingModifiers}
            searchError={modifierSearchErr}
            results={filteredModifiers}
            emptyPrompt="Type a modifier name above to search and select modifiers."
            searchingLabel="Searching modifiers…"
            chipClassName="mod-chip price-chip"
            formatChipLabel={(m, mid) =>
              m ? `${m.name} (+${formatMoney(m.price)})` : `Modifier #${mid}`
            }
            renderRowLeft={(m) => (
              <span className="mod-selector-name">
                {m.name}
                {m.status === 'Inactive' ? (
                  <span className="mod-badge inactive" style={{ marginLeft: 6 }}>Inactive</span>
                ) : null}
              </span>
            )}
            renderRowRight={(m) => (
              <span className="mod-chip price-chip">+{formatMoney(m.price)}</span>
            )}
          />
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit Modifier Set — ${locEditTarget.name || ''}` : ''}
        record={locEditTarget}
        fields={[
          { name: 'min_selection', label: 'Min Selection', type: 'number', min: 0, step: 1, defaultValue: 0 },
          { name: 'max_selection', label: 'Max Selection', type: 'number', min: 1, step: 1, defaultValue: 1 },
          { name: 'status', label: 'Status', type: 'select', options: ['Active', 'Inactive'], defaultValue: 'Active' },
        ]}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return {
            min_selection: eff.min_selection !== undefined ? eff.min_selection : 0,
            max_selection: eff.max_selection !== undefined ? eff.max_selection : 1,
            status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
          };
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          return `Min: ${eff.min_selection ?? 0} / Max: ${eff.max_selection ?? 1} · ${eff.status || 'Active'}`;
        }}
        validateCustomValues={(vals, loc) => {
          const mn = Number(vals.min_selection);
          const mx = Number(vals.max_selection);
          if (!Number.isInteger(mn) || mn < 0) return `${loc.name}: Min Selection must be >= 0.`;
          if (!Number.isInteger(mx) || mx < 1) return `${loc.name}: Max Selection must be >= 1.`;
          if (mn > mx) return `${loc.name}: Min Selection cannot exceed Max Selection.`;
          return null;
        }}
        onSelectLocation={(loc) => {
          const rec = locEditTarget;
          setLocEditTarget(null);
          openSetFormForLocation(rec, loc);
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const rec = locEditTarget;
          await AdminApi.put(`/api/modifier-sets/${rec.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: assignments,
          });
          toast('Modifier Set assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await loadSets(page, search, statusFilter);
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
