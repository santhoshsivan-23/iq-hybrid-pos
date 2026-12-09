import React, { useEffect, useMemo, useState } from 'react';
import {
  FiBox,
  FiEdit2,
  FiFolder,
  FiInfo,
  FiLayers,
  FiPackage,
  FiPlus,
  FiPrinter,
  FiSave,
  FiSearch,
  FiSettings,
  FiTrash2,
  FiX,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  EditingLocationBanner,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './PrinterGroupsPage.css';

export default function PrinterGroupsPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [groups, setGroups] = useState([]);
  const [categories, setCategories] = useState([]);
  const [products, setProducts] = useState([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [typeFilter, setTypeFilter] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingLoc, setEditingLoc] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [locationIds, setLocationIds] = useState([]);
  const [name, setName] = useState('');
  const [description, setDescription] = useState('');
  const [assignmentType, setAssignmentType] = useState('Category');
  const [selectedCatIds, setSelectedCatIds] = useState([]);
  const [selectedProdIds, setSelectedProdIds] = useState([]);
  const [catSearch, setCatSearch] = useState('');
  const [prodSearch, setProdSearch] = useState('');
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const loadData = async () => {
    setLoading(true);
    try {
      const [gRes, cRes, pRes] = await Promise.all([
        AdminApi.get('/api/printer-groups'),
        AdminApi.get('/api/categories?all=true'),
        AdminApi.get('/api/products?all=true'),
      ]);
      setGroups((gRes && gRes.printer_groups) || []);
      setCategories((cRes && (cRes.categories || cRes.data)) || []);
      setProducts((pRes && (pRes.products || pRes.data)) || []);
    } catch (err) {
      toast(err.message || 'Could not load printer groups.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [locVersion]);

  const stats = useMemo(() => {
    let categoryBased = 0;
    let productBased = 0;
    let defaultCount = 0;
    groups.forEach((g) => {
      if (g.assignment_type === 'Product') {
        productBased += 1;
        if (!g.product_ids || !g.product_ids.length) defaultCount += 1;
      } else {
        categoryBased += 1;
        if (!g.category_ids || !g.category_ids.length) defaultCount += 1;
      }
    });
    return { total: groups.length, categoryBased, productBased, defaultCount };
  }, [groups]);

  const filteredGroups = useMemo(() => {
    const q = search.trim().toLowerCase();
    return groups.filter((g) => {
      const matchesSearch =
        !q ||
        (g.name && g.name.toLowerCase().includes(q)) ||
        (g.description && g.description.toLowerCase().includes(q));
      const matchesType = !typeFilter || g.assignment_type === typeFilter;
      return matchesSearch && matchesType;
    });
  }, [groups, search, typeFilter]);

  const openAddModal = () => {
    setEditingId(null);
    setEditingLoc(null);
    setUpdateMaster(false);
    setLocationIds(writeLocationId ? [writeLocationId] : []);
    setName('');
    setDescription('');
    setAssignmentType('Category');
    setSelectedCatIds([]);
    setSelectedProdIds([]);
    setCatSearch('');
    setProdSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const openEditFormForLocation = (g, loc = null) => {
    const eff = loc ? getEffectiveValuesForLocation(g, loc.id) : g;
    setEditingId(g.id);
    setEditingLoc(loc || null);
    setUpdateMaster(false);
    setLocationIds(
      Array.isArray(g.location_ids)
        ? g.location_ids
        : g.location_id
          ? [g.location_id]
          : writeLocationId
            ? [writeLocationId]
            : []
    );
    setName(g.name || '');
    setDescription(g.description || '');
    setAssignmentType(eff.assignment_type === 'Product' ? 'Product' : 'Category');
    setSelectedCatIds(Array.isArray(eff.category_ids) ? eff.category_ids : []);
    setSelectedProdIds(Array.isArray(eff.product_ids) ? eff.product_ids : []);
    setCatSearch('');
    setProdSearch('');
    setFormErr('');
    setModalOpen(true);
  };

  const openEditModal = (g) => {
    setLocEditTarget(g);
  };

  const handleSubmit = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const isMasterAllowed = !editingLoc || updateMaster;
    if (isMasterAllowed && !name.trim()) return setFormErr('Please enter a printer group name.');

    let selectedLocIds = Array.isArray(locationIds) ? locationIds : [];
    if (!editingLoc && selectedLocIds.length === 0) {
      if (writeLocationId) selectedLocIds = [writeLocationId];
      else return setFormErr('Please select at least one business location.');
    }

    let payload;
    let reqOpts;
    if (editingId && editingLoc) {
      payload = {
        edit_scope: 'location',
        location_id: editingLoc.id,
        assignment_type: assignmentType,
        category_ids: assignmentType === 'Category' ? selectedCatIds : [],
        product_ids: assignmentType === 'Product' ? selectedProdIds : [],
      };
      if (isMasterAllowed) {
        payload.update_master = true;
        payload.name = name.trim();
        payload.description = description.trim() || null;
      }
      reqOpts = { locationId: editingLoc.id };
    } else {
      payload = {
        name: name.trim(),
        description: description.trim() || null,
        assignment_type: assignmentType,
        location_ids: selectedLocIds,
        location_id: selectedLocIds[0],
        category_ids: assignmentType === 'Category' ? selectedCatIds : [],
        product_ids: assignmentType === 'Product' ? selectedProdIds : [],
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
        ? await AdminApi.put(`/api/printer-groups/${editingId}`, payload, reqOpts)
        : await AdminApi.post('/api/printer-groups', payload, reqOpts);
      setModalOpen(false);
      setEditingLoc(null);
      toast(res.message || 'Printer group saved successfully.', 'success');
      await loadData();
    } catch (err) {
      setFormErr(err.message || 'Failed to save printer group.');
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (g) => {
    const ok = await confirm({
      title: 'Delete Printer Group?',
      itemName: `${g.name} (${g.assignment_type || 'Category'})`,
      message: 'Printers using this group will fall back to default print routing behavior.',
      confirmLabel: 'Delete Group',
      danger: true,
    });
    if (!ok) return;
    try {
      const gLocId = g.location_id || (Array.isArray(g.location_ids) && g.location_ids[0]);
      const res = await AdminApi.del(
        `/api/printer-groups/${g.id}`,
        gLocId ? { locationId: gLocId } : undefined
      );
      toast(res.message || 'Printer group deleted.', 'success');
      await loadData();
    } catch (err) {
      toast(err.message || 'Could not delete printer group.', 'error');
    }
  };

  const filteredCats = categories.filter(
    (c) => !catSearch.trim() || (c.name && c.name.toLowerCase().includes(catSearch.trim().toLowerCase())),
  );
  const filteredProds = products.filter((p) => {
    const q = prodSearch.trim().toLowerCase();
    return (
      !q ||
      (p.name && p.name.toLowerCase().includes(q)) ||
      (p.category_name && p.category_name.toLowerCase().includes(q)) ||
      (p.sku && p.sku.toLowerCase().includes(q))
    );
  });

  return (
    <div className="pg-page">
      <header className="pg-header">
        <div className="pg-header-left">
          <div className="pg-header-icon">
            <FiLayers />
          </div>
          <div>
            <h1>Printer Groups</h1>
            <p>Configure which categories or individual products should be printed by a particular printer.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openAddModal}>
          <FiPlus />
          <span>Add Printer Group</span>
        </button>
      </header>

      <section className="pg-stats-grid">
        <div className="pg-stat-card green">
          <div>
            <p>Total Groups</p>
            <h2 style={{ color: '#159b37' }}>{stats.total}</h2>
          </div>
          <div className="pg-stat-icon">
            <FiLayers />
          </div>
        </div>
        <div className="pg-stat-card blue">
          <div>
            <p>Category Based</p>
            <h2 style={{ color: '#1684e7' }}>{stats.categoryBased}</h2>
          </div>
          <div className="pg-stat-icon">
            <FiFolder />
          </div>
        </div>
        <div className="pg-stat-card purple">
          <div>
            <p>Product Based</p>
            <h2 style={{ color: '#853bd6' }}>{stats.productBased}</h2>
          </div>
          <div className="pg-stat-icon">
            <FiBox />
          </div>
        </div>
        <div className="pg-stat-card orange">
          <div>
            <p>Default (All Items)</p>
            <h2 style={{ color: '#e8790a' }}>{stats.defaultCount}</h2>
          </div>
          <div className="pg-stat-icon">
            <FiPrinter />
          </div>
        </div>
      </section>

      <section className="pg-main-card">
        <div className="pg-card-header">
          <div className="pg-card-title">
            <div className="pg-card-title-icon">
              <FiSettings />
            </div>
            <h2>Configured Printer Groups</h2>
          </div>
          <div className="pg-filters">
            <select
              className="pg-filter-select"
              value={typeFilter}
              onChange={(e) => setTypeFilter(e.target.value)}
            >
              <option value="">All Types</option>
              <option value="Category">Category Based</option>
              <option value="Product">Product Based</option>
            </select>
            <div className="pg-search-wrap">
              <FiSearch />
              <input
                type="text"
                className="pg-search-input"
                placeholder="Search printer group name..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        <div className="pg-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading printer groups…</div>
          ) : !groups.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No printer groups yet</h4>
              <p>Create a printer group to route categories or products to dedicated printers.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openAddModal}>
                <FiPlus /> Add Printer Group
              </button>
            </div>
          ) : !filteredGroups.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No matching printer groups found.
            </div>
          ) : (
            <table className="pg-table">
              <thead>
                <tr>
                  <th>Group Name</th>
                  <th>Assignment Type</th>
                  <th>Assigned Items (Coverage)</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filteredGroups.map((g) => {
                  const isCat = g.assignment_type !== 'Product';
                  const ids = isCat ? g.category_ids || [] : g.product_ids || [];
                  const names = isCat ? g.category_names || [] : g.product_names || [];
                  const displayNames = names.slice(0, 4);
                  const rem = names.length - displayNames.length;
                  return (
                    <tr key={g.id}>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                          <div className="pg-group-icon">
                            <FiLayers />
                          </div>
                          <div>
                            <strong style={{ fontSize: 15, color: '#15203a' }}>{g.name}</strong>
                            {g.description ? (
                              <div style={{ fontSize: 12, color: '#64748b', marginTop: 2 }}>{g.description}</div>
                            ) : null}
                            {(g.locations || g.location_ids) ? (
                              <div style={{ marginTop: 4 }}>
                                <LocationBadges item={g} maxVisible={2} />
                              </div>
                            ) : null}
                          </div>
                        </div>
                      </td>

                      <td>
                        <span className={`adm-badge ${isCat ? 'adm-badge-green' : 'adm-badge-blue'}`}>
                          {isCat ? 'Category' : 'Product'}
                        </span>
                      </td>

                      <td>
                        {!ids.length ? (
                          <span className="adm-badge adm-badge-amber">
                            {isCat ? 'All Categories (Default Print)' : 'All Products (Default Print)'}
                          </span>
                        ) : (
                          <div>
                            <div style={{ fontWeight: 700, fontSize: 13, marginBottom: 6 }}>
                              {ids.length} {isCat ? 'Categories' : 'Products'}
                            </div>
                            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                              {displayNames.map((nm, idx) => (
                                <span
                                  key={idx}
                                  style={{
                                    display: 'inline-flex',
                                    alignItems: 'center',
                                    gap: 5,
                                    padding: '4px 9px',
                                    borderRadius: 7,
                                    background: '#edf4fc',
                                    color: '#315c91',
                                    fontSize: 12,
                                    fontWeight: 600,
                                  }}
                                >
                                  <FiFolder size={12} /> {nm}
                                </span>
                              ))}
                              {rem > 0 ? (
                                <span
                                  style={{
                                    padding: '4px 9px',
                                    borderRadius: 7,
                                    background: '#e2e8f0',
                                    fontSize: 12,
                                    fontWeight: 700,
                                  }}
                                >
                                  +{rem} more
                                </span>
                              ) : null}
                            </div>
                          </div>
                        )}
                      </td>

                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openEditModal(g)}
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDelete(g)}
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

        <div style={{ padding: '12px 14px', borderTop: '1px solid #edf0f5', display: 'flex', justifyContent: 'space-between', flexWrap: 'wrap', gap: 6, fontSize: 12, color: '#64748b' }}>
          <span>Showing {filteredGroups.length} printer groups</span>
          <span>Total Groups: {groups.length}</span>
        </div>
      </section>

      {/* ADD / EDIT PRINTER GROUP MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => {
          setModalOpen(false);
          setEditingLoc(null);
        }}
        title={
          editingId
            ? `Edit Printer Group${editingLoc ? ` — ${editingLoc.name}` : ''}`
            : 'Add Printer Group'
        }
        subtitle="Route specific menu categories or individual products to this group."
        icon={<FiLayers />}
        iconColor="green"
        size="lg"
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
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSubmit}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Update Printer Group' : 'Save Printer Group'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSubmit}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <EditingLocationBanner location={editingLoc} />

          {editingLoc ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master group name & description across all locations"
              />
            </div>
          ) : (
            <div className="adm-modal-section">
              <LocationPicker
                mode="multi"
                selectedIds={locationIds}
                onChange={setLocationIds}
                label="Assign to Locations *"
                hint="Select every location where this printer group can be attached to printers."
              />
            </div>
          )}

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiLayers /> Group Details &amp; Routing Type
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(220px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field">
                <label className="adm-label" htmlFor="pg-name"><FiLayers /> Printer Group Name *</label>
                <input
                  id="pg-name"
                  className="adm-input"
                  placeholder="e.g. Kitchen Hot Meals, Bar Drinks"
                  value={name}
                  disabled={Boolean(editingLoc) && !updateMaster}
                  onChange={(e) => setName(e.target.value)}
                  required
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="pg-desc"><FiSettings /> Description (Optional)</label>
                <input
                  id="pg-desc"
                  className="adm-input"
                  placeholder="e.g. Routes all appetizers and gravies to kitchen line"
                  value={description}
                  disabled={Boolean(editingLoc) && !updateMaster}
                  onChange={(e) => setDescription(e.target.value)}
                />
              </div>
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label"><FiPrinter /> Assignment Type *</label>
              <div className="pg-type-grid">
                <label
                  className={`pg-type-card ${assignmentType === 'Category' ? 'selected' : ''}`}
                  onClick={() => setAssignmentType('Category')}
                >
                  <input
                    type="radio"
                    checked={assignmentType === 'Category'}
                    readOnly
                    style={{ accentColor: '#16a34a', marginTop: 3 }}
                  />
                  <div>
                    <div style={{ fontWeight: 700, fontSize: 13.5, display: 'flex', alignItems: 'center', gap: 6, color: '#111827' }}>
                      <FiFolder color="#16a34a" /> Category
                    </div>
                    <div style={{ fontSize: 11.5, color: '#6b7280' }}>Print items belonging to chosen categories</div>
                  </div>
                </label>

                <label
                  className={`pg-type-card ${assignmentType === 'Product' ? 'selected' : ''}`}
                  onClick={() => setAssignmentType('Product')}
                >
                  <input
                    type="radio"
                    checked={assignmentType === 'Product'}
                    readOnly
                    style={{ accentColor: '#16a34a', marginTop: 3 }}
                  />
                  <div>
                    <div style={{ fontWeight: 700, fontSize: 13.5, display: 'flex', alignItems: 'center', gap: 6, color: '#111827' }}>
                      <FiPackage color="#16a34a" /> Product
                    </div>
                    <div style={{ fontSize: 11.5, color: '#6b7280' }}>Print specific individual products</div>
                  </div>
                </label>
              </div>
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            {assignmentType === 'Category' ? (
              <div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <label className="adm-label" style={{ margin: 0 }}><FiFolder /> Select Categories</label>
                  <span className="adm-badge adm-badge-green">
                    {selectedCatIds.length} selected
                  </span>
                </div>

                <div className="pg-picker-box">
                  <div className="pg-picker-toolbar">
                    <input
                      className="adm-input"
                      style={{ height: 32, fontSize: 12.5, padding: '4px 10px' }}
                      placeholder="Search categories…"
                      value={catSearch}
                      onChange={(e) => setCatSearch(e.target.value)}
                    />
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button
                        type="button"
                        className="adm-btn adm-btn-secondary adm-btn-sm"
                        onClick={() => setSelectedCatIds(filteredCats.map((c) => c.id))}
                      >
                        Select All
                      </button>
                      <button
                        type="button"
                        className="adm-btn adm-btn-secondary adm-btn-sm"
                        onClick={() => setSelectedCatIds([])}
                      >
                        Clear
                      </button>
                    </div>
                  </div>

                  <div className="pg-picker-list">
                    {filteredCats.map((c) => {
                      const checked = selectedCatIds.includes(c.id);
                      const toggleCat = () =>
                        setSelectedCatIds((p) => (p.includes(c.id) ? p.filter((x) => x !== c.id) : [...p, c.id]));
                      return (
                        <div
                          key={c.id}
                          className={`pg-picker-item ${checked ? 'checked' : ''}`}
                          onClick={toggleCat}
                        >
                          <div onClick={(e) => e.stopPropagation()} style={{ flex: 1 }}>
                            <AdminCheckbox
                              checked={checked}
                              onChange={toggleCat}
                              label={c.name}
                            />
                          </div>
                          {c.status === 'Inactive' ? <span className="adm-badge adm-badge-gray">Inactive</span> : null}
                        </div>
                      );
                    })}
                  </div>
                </div>

                <div style={{ marginTop: 8, display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  {selectedCatIds.map((id) => {
                    const nm = categories.find((c) => c.id === id)?.name || `Category #${id}`;
                    return (
                      <span key={id} className="pg-tag-pill">
                        <span>{nm}</span>
                        <FiX
                          size={13}
                          style={{ cursor: 'pointer' }}
                          onClick={() => setSelectedCatIds((p) => p.filter((x) => x !== id))}
                        />
                      </span>
                    );
                  })}
                </div>
              </div>
            ) : (
              <div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <label className="adm-label" style={{ margin: 0 }}><FiPackage /> Select Individual Products</label>
                  <span className="adm-badge adm-badge-green">
                    {selectedProdIds.length} selected
                  </span>
                </div>

                <div className="pg-picker-box">
                  <div className="pg-picker-toolbar">
                    <input
                      className="adm-input"
                      style={{ height: 32, fontSize: 12.5, padding: '4px 10px' }}
                      placeholder="Search products by name or category…"
                      value={prodSearch}
                      onChange={(e) => setProdSearch(e.target.value)}
                    />
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button
                        type="button"
                        className="adm-btn adm-btn-secondary adm-btn-sm"
                        onClick={() => setSelectedProdIds(filteredProds.map((p) => p.id))}
                      >
                        Select All
                      </button>
                      <button
                        type="button"
                        className="adm-btn adm-btn-secondary adm-btn-sm"
                        onClick={() => setSelectedProdIds([])}
                      >
                        Clear
                      </button>
                    </div>
                  </div>

                  <div className="pg-picker-list">
                    {filteredProds.map((p) => {
                      const checked = selectedProdIds.includes(p.id);
                      const toggleProd = () =>
                        setSelectedProdIds((prev) =>
                          prev.includes(p.id) ? prev.filter((x) => x !== p.id) : [...prev, p.id],
                        );
                      return (
                        <div
                          key={p.id}
                          className={`pg-picker-item ${checked ? 'checked' : ''}`}
                          onClick={toggleProd}
                        >
                          <div onClick={(e) => e.stopPropagation()} style={{ flex: 1 }}>
                            <AdminCheckbox
                              checked={checked}
                              onChange={toggleProd}
                              label={
                                <span>
                                  {p.name}{' '}
                                  {p.category_name ? (
                                    <span style={{ fontSize: 11, color: '#6b7280' }}>({p.category_name})</span>
                                  ) : null}
                                </span>
                              }
                            />
                          </div>
                          <span style={{ fontSize: 12, color: '#6b7280', fontWeight: 600 }}>
                            ₹{(parseFloat(p.price) || 0).toFixed(2)}
                          </span>
                        </div>
                      );
                    })}
                  </div>
                </div>

                <div style={{ marginTop: 8, display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  {selectedProdIds.map((id) => {
                    const nm = products.find((p) => p.id === id)?.name || `Product #${id}`;
                    return (
                      <span key={id} className="pg-tag-pill">
                        <span>{nm}</span>
                        <FiX
                          size={13}
                          style={{ cursor: 'pointer' }}
                          onClick={() => setSelectedProdIds((p) => p.filter((x) => x !== id))}
                        />
                      </span>
                    );
                  })}
                </div>
              </div>
            )}

            <div
              style={{
                marginTop: 12,
                padding: '9px 12px',
                background: '#f0fdf4',
                border: '1px solid #bbf7d0',
                borderRadius: 9,
                fontSize: 12,
                color: '#166534',
                display: 'flex',
                alignItems: 'center',
                gap: 8,
              }}
            >
              <FiInfo color="#16a34a" style={{ flexShrink: 0 }} />
              <span>
                <strong>Default Printing:</strong> When nothing is selected, the printer prints all applicable products.
              </span>
            </div>
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit Printer Group — ${locEditTarget.name || ''}` : ''}
        record={locEditTarget}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return {
            assignment_type: eff.assignment_type === 'Product' ? 'Product' : 'Category',
            category_ids: Array.isArray(eff.category_ids) ? eff.category_ids : [],
            product_ids: Array.isArray(eff.product_ids) ? eff.product_ids : [],
          };
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          const t = eff.assignment_type === 'Product' ? 'Product' : 'Category';
          const cnt =
            t === 'Product'
              ? Array.isArray(eff.product_ids)
                ? eff.product_ids.length
                : 0
              : Array.isArray(eff.category_ids)
                ? eff.category_ids.length
                : 0;
          return `${t} (${cnt} selected)`;
        }}
        renderLocationFields={({ location, values, onChange }) => {
          const assignType = values.assignment_type === 'Product' ? 'Product' : 'Category';
          const catIds = Array.isArray(values.category_ids) ? values.category_ids.map(Number) : [];
          const prodIds = Array.isArray(values.product_ids) ? values.product_ids.map(Number) : [];
          return (
            <>
              <div className="loc-sel-field full-span">
                <label>Assignment Type</label>
                <select
                  value={assignType}
                  onChange={(e) =>
                    onChange({
                      ...values,
                      assignment_type: e.target.value === 'Product' ? 'Product' : 'Category',
                    })
                  }
                >
                  <option value="Category">Category Based</option>
                  <option value="Product">Product Based</option>
                </select>
              </div>
              {assignType === 'Category' ? (
                <div className="loc-sel-field full-span">
                  <label>Select Categories for {location.name}</label>
                  <div className="loc-sel-checkgrid">
                    {!categories.length ? (
                      <span className="loc-sel-hint">No categories available</span>
                    ) : (
                      categories.map((c) => {
                        const checked = catIds.includes(Number(c.id));
                        return (
                          <label key={c.id}>
                            <input
                              type="checkbox"
                              checked={checked}
                              onChange={() => {
                                const next = checked
                                  ? catIds.filter((x) => x !== Number(c.id))
                                  : [...catIds, Number(c.id)];
                                onChange({ ...values, category_ids: next });
                              }}
                            />
                            <span>{c.name}</span>
                          </label>
                        );
                      })
                    )}
                  </div>
                </div>
              ) : (
                <div className="loc-sel-field full-span">
                  <label>Select Products for {location.name}</label>
                  <div className="loc-sel-checkgrid">
                    {!products.length ? (
                      <span className="loc-sel-hint">No products available</span>
                    ) : (
                      products.map((p) => {
                        const checked = prodIds.includes(Number(p.id));
                        return (
                          <label key={p.id}>
                            <input
                              type="checkbox"
                              checked={checked}
                              onChange={() => {
                                const next = checked
                                  ? prodIds.filter((x) => x !== Number(p.id))
                                  : [...prodIds, Number(p.id)];
                                onChange({ ...values, product_ids: next });
                              }}
                            />
                            <span>{p.name}</span>
                          </label>
                        );
                      })
                    )}
                  </div>
                </div>
              )}
            </>
          );
        }}
        onSelectLocation={(loc) => {
          const g = locEditTarget;
          setLocEditTarget(null);
          openEditFormForLocation(g, loc);
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const g = locEditTarget;
          await AdminApi.put(`/api/printer-groups/${g.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: assignments,
          });
          toast('Printer group assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await loadData();
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
