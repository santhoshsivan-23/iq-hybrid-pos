import React, { useEffect, useMemo, useState } from 'react';
import {
  FiCheck,
  FiCheckSquare,
  FiEdit2,
  FiFileText,
  FiFolder,
  FiGlobe,
  FiHash,
  FiImage,
  FiLayers,
  FiMapPin,
  FiPauseCircle,
  FiPhone,
  FiPlayCircle,
  FiPlus,
  FiPrinter,
  FiSave,
  FiSearch,
  FiSettings,
  FiTrash2,
  FiWifi,
  FiX,
} from 'react-icons/fi';
import { MdKitchen } from 'react-icons/md';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  AdminSelect,
  AdminSwitch,
  LocationBadges,
  LocationPicker,
  useAdminFeedback,
} from '../adminUi';
import './PrintersPage.css';

function normalizePrinterGroupIds(rawIds, fallbackSingleId) {
  const seen = new Set();
  const out = [];
  const push = (val) => {
    const n = parseInt(val, 10);
    if (!Number.isNaN(n) && n > 0 && !seen.has(n)) {
      seen.add(n);
      out.push(n);
    }
  };
  if (Array.isArray(rawIds) && rawIds.length > 0) {
    rawIds.forEach(push);
  }
  if (out.length === 0 && fallbackSingleId != null && fallbackSingleId !== '') {
    push(fallbackSingleId);
  }
  return out;
}

function resolvePrinterGroups(printer, allGroups = []) {
  if (Array.isArray(printer.printer_groups) && printer.printer_groups.length > 0) {
    return printer.printer_groups;
  }
  const groupMap = new Map(allGroups.map((g) => [g.id, g]));
  const ids = normalizePrinterGroupIds(printer.printer_group_ids, printer.printer_group_id);
  const resolved = [];
  ids.forEach((id) => {
    const found = groupMap.get(id);
    if (found) {
      resolved.push(found);
    } else if (id === printer.printer_group_id && printer.printer_group_name) {
      resolved.push({
        id,
        name: printer.printer_group_name,
        assignment_type: printer.assignment_type,
      });
    } else {
      resolved.push({ id, name: `Group #${id}` });
    }
  });
  return resolved;
}

const EMPTY_FORM = {
  location_id: null,
  printer_name: '',
  connection_type: 'lan',
  paper_size: 'mm80',
  ip_address: '',
  port: '9100',
  printer_group_ids: [],
  is_enabled: true,
  is_default: false,
  order_receipt_enabled: true,
  kitchen_receipt_enabled: true,
  print_reports: false,
  business_name: '',
  phone_number: '',
  addr_line1: '',
  addr_line2: '',
  addr_line3: '',
  addr_line4: '',
  store_logo_path: '',
};

export default function PrintersPage({ businessId }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [printers, setPrinters] = useState([]);
  const [groups, setGroups] = useState([]);
  const [groupSearch, setGroupSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [connFilter, setConnFilter] = useState('');
  const [statusFilter, setStatusFilter] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [form, setForm] = useState(EMPTY_FORM);
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const bizParam = businessId ? encodeURIComponent(businessId) : '';

  const loadData = async () => {
    setLoading(true);
    try {
      const [prnRes, grpRes] = await Promise.all([
        AdminApi.get(`/api/printers?business_id=${bizParam}`),
        AdminApi.get(`/api/printer-groups?business_id=${bizParam}`),
      ]);
      setPrinters(prnRes.printers || []);
      setGroups(grpRes.printer_groups || grpRes.groups || []);
    } catch (err) {
      toast(err.message || 'Failed to load printer data.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const groupMatchesLocation = (group, locId) => {
    if (!locId) return true;
    const numLoc = Number(locId);
    if (Array.isArray(group.location_ids) && group.location_ids.length > 0) {
      return group.location_ids.some((id) => Number(id) === numLoc);
    }
    if (group.location_id != null) {
      return Number(group.location_id) === numLoc;
    }
    return true;
  };

  const stats = useMemo(() => {
    let enabled = 0;
    let receipt = 0;
    let kitchen = 0;
    printers.forEach((p) => {
      if (p.is_enabled) enabled += 1;
      if (p.order_receipt_enabled) receipt += 1;
      if (p.kitchen_receipt_enabled) kitchen += 1;
    });
    return { total: printers.length, enabled, receipt, kitchen };
  }, [printers]);

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return printers.filter((p) => {
      const assignedGroups = resolvePrinterGroups(p, groups);
      const groupMatches = assignedGroups.some(
        (g) => g.name && g.name.toLowerCase().includes(q),
      );
      const matchesSearch =
        !q ||
        (p.printer_name && p.printer_name.toLowerCase().includes(q)) ||
        (p.ip_address && p.ip_address.toLowerCase().includes(q)) ||
        (p.printer_group_name && p.printer_group_name.toLowerCase().includes(q)) ||
        groupMatches ||
        (p.business_name && p.business_name.toLowerCase().includes(q));
      const matchesConn = !connFilter || (p.connection_type || 'lan').toLowerCase() === connFilter.toLowerCase();
      const matchesStatus =
        !statusFilter ||
        (statusFilter === 'enabled' && p.is_enabled) ||
        (statusFilter === 'disabled' && !p.is_enabled);
      return matchesSearch && matchesConn && matchesStatus;
    });
  }, [printers, groups, search, connFilter, statusFilter]);

  const openCreate = () => {
    setEditingId(null);
    setFormErr('');
    setGroupSearch('');
    setForm({ ...EMPTY_FORM, location_id: writeLocationId || null });
    setModalOpen(true);
  };

  const openEdit = (p) => {
    setEditingId(p.id);
    setFormErr('');
    setGroupSearch('');
    setForm({
      location_id: p.location_id || writeLocationId || null,
      printer_name: p.printer_name || '',
      connection_type: p.connection_type || 'lan',
      paper_size: p.paper_size || 'mm80',
      ip_address: p.ip_address || '',
      port: p.port ? String(p.port) : '9100',
      printer_group_ids: normalizePrinterGroupIds(p.printer_group_ids, p.printer_group_id),
      is_enabled: Boolean(p.is_enabled),
      is_default: Boolean(p.is_default),
      order_receipt_enabled: Boolean(p.order_receipt_enabled),
      kitchen_receipt_enabled: Boolean(p.kitchen_receipt_enabled),
      print_reports: Boolean(p.print_reports),
      business_name: p.business_name || '',
      phone_number: p.phone_number || '',
      addr_line1: p.addr_line1 || '',
      addr_line2: p.addr_line2 || '',
      addr_line3: p.addr_line3 || '',
      addr_line4: p.addr_line4 || '',
      store_logo_path: p.store_logo_path || '',
    });
    setModalOpen(true);
  };

  const handleModalLocationChange = (nextLocId) => {
    const parsedLoc = nextLocId ? Number(nextLocId) : null;
    setForm((prev) => {
      const validIds = new Set(
        groups
          .filter((g) => groupMatchesLocation(g, parsedLoc))
          .map((g) => g.id)
      );
      const nextGroupIds = Array.isArray(prev.printer_group_ids)
        ? prev.printer_group_ids.filter((gid) => validIds.has(gid))
        : [];
      return {
        ...prev,
        location_id: parsedLoc,
        printer_group_ids: nextGroupIds,
      };
    });
  };

  const handleSubmit = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const name = form.printer_name.trim();
    const conn = form.connection_type;
    const ip = form.ip_address.trim();
    const selectedLocId = form.location_id || writeLocationId;
    if (!name) return setFormErr('Printer name is required.');
    if (!selectedLocId) return setFormErr('Please select a business location.');
    if ((conn === 'lan' || conn === 'wifi') && !ip) {
      return setFormErr('IP address is required for LAN/Wi-Fi printers.');
    }

    const cleanGroupIds = normalizePrinterGroupIds(form.printer_group_ids, null);
    const cleanGroupId = cleanGroupIds[0] || null;

    const payload = {
      business_id: businessId,
      location_id: Number(selectedLocId),
      printer_name: name,
      connection_type: conn,
      paper_size: form.paper_size,
      ip_address: ip || (conn !== 'lan' ? conn.toUpperCase() : ''),
      port: parseInt(form.port, 10) || 9100,
      printer_group_id: cleanGroupId,
      printer_group_ids: cleanGroupIds,
      is_enabled: form.is_enabled ? 1 : 0,
      is_default: form.is_default ? 1 : 0,
      order_receipt_enabled: form.order_receipt_enabled ? 1 : 0,
      kitchen_receipt_enabled: form.kitchen_receipt_enabled ? 1 : 0,
      print_reports: form.print_reports ? 1 : 0,
      business_name: form.business_name.trim(),
      phone_number: form.phone_number.trim(),
      addr_line1: form.addr_line1.trim(),
      addr_line2: form.addr_line2.trim(),
      addr_line3: form.addr_line3.trim(),
      addr_line4: form.addr_line4.trim(),
      store_logo_path: form.store_logo_path.trim() || null,
    };

    const reqOpts = { locationId: selectedLocId };
    setSaving(true);
    try {
      if (editingId) {
        await AdminApi.put(`/api/printers/${editingId}`, payload, reqOpts);
        toast('Printer updated successfully.', 'success');
      } else {
        await AdminApi.post('/api/printers', payload, reqOpts);
        toast('Printer added successfully.', 'success');
      }
      setModalOpen(false);
      await loadData();
    } catch (err) {
      setFormErr(err.message || 'Failed to save printer.');
    } finally {
      setSaving(false);
    }
  };

  const handleToggle = async (p) => {
    const nextStatus = p.is_enabled ? 0 : 1;
    const preservedGroupIds = normalizePrinterGroupIds(p.printer_group_ids, p.printer_group_id);
    try {
      await AdminApi.put(
        `/api/printers/${p.id}`,
        {
          business_id: businessId,
          location_id: p.location_id,
          printer_name: p.printer_name,
          connection_type: p.connection_type,
          ip_address: p.ip_address,
          port: p.port,
          paper_size: p.paper_size,
          is_enabled: nextStatus,
          is_default: p.is_default ? 1 : 0,
          order_receipt_enabled: p.order_receipt_enabled ? 1 : 0,
          kitchen_receipt_enabled: p.kitchen_receipt_enabled ? 1 : 0,
          print_reports: p.print_reports ? 1 : 0,
          printer_group_id: preservedGroupIds[0] || null,
          printer_group_ids: preservedGroupIds,
          business_name: p.business_name,
          phone_number: p.phone_number,
          addr_line1: p.addr_line1,
          addr_line2: p.addr_line2,
          addr_line3: p.addr_line3,
          addr_line4: p.addr_line4,
          store_logo_path: p.store_logo_path,
        },
        p.location_id ? { locationId: p.location_id } : undefined
      );
      toast(`Printer ${nextStatus ? 'enabled' : 'disabled'} successfully.`, 'success');
      await loadData();
    } catch (err) {
      toast(err.message || 'Failed to toggle printer status.', 'error');
    }
  };

  const handleDelete = async (p) => {
    const ok = await confirm({
      title: 'Delete Printer?',
      itemName: `${p.printer_name} (${(p.connection_type || 'lan').toUpperCase()})`,
      message: 'Active terminals using this printer will lose connection. This action cannot be undone.',
      confirmLabel: 'Delete Printer',
      danger: true,
    });
    if (!ok) return;
    try {
      await AdminApi.del(
        `/api/printers/${p.id}?business_id=${bizParam}`,
        p.location_id ? { locationId: p.location_id } : undefined
      );
      toast('Printer deleted successfully.', 'success');
      await loadData();
    } catch (err) {
      toast(err.message || 'Failed to delete printer.', 'error');
    }
  };

  const isNetworkConn = form.connection_type === 'lan' || form.connection_type === 'wifi';

  return (
    <div className="prn-page">
      <header className="prn-header">
        <div className="prn-header-left">
          <div className="prn-header-icon">
            <FiPrinter />
          </div>
          <div>
            <h1>Printers</h1>
            <p>Configure receipt and kitchen thermal printers, connection settings, receipt headers, and printer groups.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
          <FiPlus />
          <span>Add Printer</span>
        </button>
      </header>

      <section className="prn-stats-grid">
        <div className="prn-stat-card green">
          <div className="prn-stat-icon">
            <FiPrinter />
          </div>
          <div className="prn-stat-info">
            <p>Total Printers</p>
            <h2>{stats.total}</h2>
          </div>
        </div>

        <div className="prn-stat-card blue">
          <div className="prn-stat-icon">
            <FiCheck />
          </div>
          <div className="prn-stat-info">
            <p>Enabled Printers</p>
            <h2>{stats.enabled}</h2>
          </div>
        </div>

        <div className="prn-stat-card purple">
          <div className="prn-stat-icon">
            <FiFileText />
          </div>
          <div className="prn-stat-info">
            <p>Receipt Printers</p>
            <h2>{stats.receipt}</h2>
          </div>
        </div>

        <div className="prn-stat-card orange">
          <div className="prn-stat-icon">
            <MdKitchen />
          </div>
          <div className="prn-stat-info">
            <p>Kitchen KOT Printers</p>
            <h2>{stats.kitchen}</h2>
          </div>
        </div>
      </section>

      <section className="prn-main-card">
        <div className="prn-card-header">
          <div className="prn-card-title">
            <div className="prn-card-title-icon">
              <FiSettings />
            </div>
            <h2>Configured Printers</h2>
          </div>

          <div className="prn-filters">
            <select className="prn-filter-select" value={connFilter} onChange={(e) => setConnFilter(e.target.value)}>
              <option value="">All Connections</option>
              <option value="lan">LAN / Ethernet</option>
              <option value="wifi">Wi-Fi</option>
              <option value="usb">USB</option>
              <option value="bluetooth">Bluetooth</option>
            </select>

            <select className="prn-filter-select" value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
              <option value="">All Statuses</option>
              <option value="enabled">Enabled Only</option>
              <option value="disabled">Disabled Only</option>
            </select>

            <div className="prn-search-wrap">
              <FiSearch />
              <input
                type="text"
                className="prn-search-input"
                placeholder="Search printer name, IP, group..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        <div className="prn-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading printers…</div>
          ) : !printers.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No printers configured yet</h4>
              <p>Add your receipt and kitchen printers to start printing bills and KOTs.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
                <FiPlus /> Add Printer
              </button>
            </div>
          ) : !filtered.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No matching printers found. Try adjusting filters.
            </div>
          ) : (
            <table className="prn-table">
              <thead>
                <tr>
                  <th>Printer Name</th>
                  <th>Location</th>
                  <th>Connection &amp; IP</th>
                  <th>Paper</th>
                  <th>Routing Roles</th>
                  <th>Printer Group</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((p) => {
                  const conn = (p.connection_type || 'lan').toLowerCase();
                  return (
                    <tr key={p.id}>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 13 }}>
                          <div className="prn-avatar">
                            <FiPrinter />
                          </div>
                          <div>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
                              <strong style={{ fontSize: 14, color: '#14203a' }}>{p.printer_name}</strong>
                              {p.is_default ? <span className="adm-badge adm-badge-amber">Default</span> : null}
                            </div>
                            <div style={{ fontSize: 12, color: '#8390a8', marginTop: 3 }}>ID: #{p.id}</div>
                            {p.business_name ? (
                              <div style={{ fontSize: 11.5, color: '#64748b' }}>{p.business_name}</div>
                            ) : null}
                          </div>
                        </div>
                      </td>

                      <td>
                        <LocationBadges item={p} maxVisible={1} />
                      </td>

                      <td>
                        <div>
                          <span className={`adm-badge ${conn === 'wifi' || conn === 'lan' ? 'adm-badge-blue' : 'adm-badge-amber'}`}>
                            {conn === 'lan' ? 'LAN (Ethernet)' : conn === 'wifi' ? 'Wi-Fi' : conn.toUpperCase()}
                          </span>
                          {conn === 'lan' || conn === 'wifi' ? (
                            <div>
                              <span className="prn-ip-chip">
                                {p.ip_address || '—'}:{p.port || 9100}
                              </span>
                            </div>
                          ) : null}
                        </div>
                      </td>

                      <td>
                        <span className="adm-badge adm-badge-gray">
                          {p.paper_size === 'mm58' ? '58mm' : '80mm'}
                        </span>
                      </td>

                      <td>
                        <div className="prn-roles">
                          {p.order_receipt_enabled ? <span className="adm-badge adm-badge-green">Bill Receipt</span> : null}
                          {p.kitchen_receipt_enabled ? <span className="adm-badge adm-badge-blue">Kitchen KOT</span> : null}
                          {p.print_reports ? <span className="adm-badge adm-badge-amber">Reports</span> : null}
                          {!p.order_receipt_enabled && !p.kitchen_receipt_enabled && !p.print_reports ? (
                            <span style={{ color: '#94a3b8', fontSize: 12 }}>No roles assigned</span>
                          ) : null}
                        </div>
                      </td>

                      <td>
                        {(() => {
                          const assigned = resolvePrinterGroups(p, groups);
                          if (assigned.length === 0) {
                            return (
                              <span className="adm-badge adm-badge-gray">
                                <FiGlobe size={12} /> All Items (Default)
                              </span>
                            );
                          }
                          return (
                            <div className="prn-groups-wrap">
                              {assigned.map((g) => (
                                <span key={g.id} className="adm-badge adm-badge-green">
                                  <FiFolder size={12} /> {g.name}
                                </span>
                              ))}
                            </div>
                          );
                        })()}
                      </td>

                      <td>
                        <span className={`adm-badge ${p.is_enabled ? 'adm-badge-green' : 'adm-badge-red'}`}>
                          <span className="adm-status-dot" />
                          {p.is_enabled ? 'Enabled' : 'Disabled'}
                        </span>
                      </td>

                      <td>
                        <div className="adm-act-group">
                          <button type="button" className="adm-act-btn edit" onClick={() => openEdit(p)}>
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className={`adm-act-btn ${p.is_enabled ? 'deactivate' : 'activate'}`}
                            onClick={() => handleToggle(p)}
                          >
                            {p.is_enabled ? <FiPauseCircle /> : <FiPlayCircle />}
                            {p.is_enabled ? 'Disable' : 'Enable'}
                          </button>
                          <button type="button" className="adm-act-btn delete" onClick={() => handleDelete(p)}>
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

        <div style={{ padding: '14px 20px', borderTop: '1px solid #edf0f5', fontSize: 12.5, color: '#64748b' }}>
          Showing {filtered.length} of {printers.length} printer{printers.length === 1 ? '' : 's'}
        </div>
      </section>

      {/* ADD / EDIT PRINTER MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title={editingId ? `Edit Printer: ${form.printer_name}` : 'Add Printer'}
        subtitle="Configure thermal printer connection, group routing, and custom store headers."
        icon={<FiPrinter />}
        iconColor="green"
        size="lg"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSubmit}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Update Printer' : 'Save Printer'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSubmit}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <div className="adm-modal-section">
            <LocationPicker
              mode="single"
              selectedId={form.location_id}
              onChange={handleModalLocationChange}
              label="Business Location *"
              hint="Assign this printer to one physical branch/location. Available Printer Groups update for the selected location."
            />
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiWifi /> Device &amp; Connection Details
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="prn-name">
                <FiPrinter /> Printer Name *
              </label>
              <input
                id="prn-name"
                className="adm-input"
                placeholder="e.g. Counter Bill Printer, Kitchen Hot Line"
                value={form.printer_name}
                onChange={(e) => setForm((p) => ({ ...p, printer_name: e.target.value }))}
                required
              />
            </div>

            <div className="prn-modal-grid-2" style={{ marginBottom: isNetworkConn ? 14 : 0 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="prn-conn"><FiWifi /> Connection Type *</label>
                <AdminSelect
                  id="prn-conn"
                  value={form.connection_type}
                  onChange={(val) => setForm((p) => ({ ...p, connection_type: val }))}
                  options={[
                    { value: 'lan', label: 'LAN (Ethernet)' },
                    { value: 'wifi', label: 'Wi-Fi' },
                    { value: 'usb', label: 'USB' },
                    { value: 'bluetooth', label: 'Bluetooth' },
                  ]}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="prn-paper"><FiFileText /> Paper Width *</label>
                <AdminSelect
                  id="prn-paper"
                  value={form.paper_size}
                  onChange={(val) => setForm((p) => ({ ...p, paper_size: val }))}
                  options={[
                    { value: 'mm80', label: '80mm (Standard Thermal Roll)' },
                    { value: 'mm58', label: '58mm (Compact Roll)' },
                  ]}
                />
              </div>
            </div>

            {isNetworkConn && (
              <div className="prn-modal-grid-ip">
                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label" htmlFor="prn-ip"><FiGlobe /> IP Address *</label>
                  <input
                    id="prn-ip"
                    className="adm-input"
                    placeholder="e.g. 192.168.1.51"
                    value={form.ip_address}
                    onChange={(e) => setForm((p) => ({ ...p, ip_address: e.target.value }))}
                  />
                </div>

                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label" htmlFor="prn-port"><FiHash /> Port</label>
                  <input
                    id="prn-port"
                    className="adm-input"
                    type="number"
                    min="1"
                    max="65535"
                    value={form.port}
                    onChange={(e) => setForm((p) => ({ ...p, port: e.target.value }))}
                  />
                </div>
              </div>
            )}
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiLayers /> Printer Group Selection
            </div>

            {(() => {
              const q = groupSearch.trim().toLowerCase();
              const activeLoc = form.location_id || writeLocationId;
              const locGroups = groups.filter((g) => groupMatchesLocation(g, activeLoc));
              const visibleGroups = locGroups.filter(
                (g) =>
                  !q ||
                  (g.name && g.name.toLowerCase().includes(q)) ||
                  (g.assignment_type && g.assignment_type.toLowerCase().includes(q)),
              );
              const toggleGroup = (gid) => {
                setForm((prev) => {
                  const curr = Array.isArray(prev.printer_group_ids) ? prev.printer_group_ids : [];
                  const next = curr.includes(gid) ? curr.filter((x) => x !== gid) : [...curr, gid];
                  return { ...prev, printer_group_ids: next };
                });
              };
              const selectedIds = Array.isArray(form.printer_group_ids) ? form.printer_group_ids : [];

              return (
                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <label className="adm-label" style={{ marginBottom: 0 }}>
                      <FiFolder /> Assigned Printer Groups
                    </label>
                    <span className="adm-badge adm-badge-green">
                      {selectedIds.length} selected
                    </span>
                  </div>

                  <div className="prn-group-picker-box">
                    <div className="prn-group-picker-toolbar">
                      <input
                        className="adm-input"
                        style={{ flex: 1, height: 32, fontSize: 12.5, padding: '4px 10px' }}
                        placeholder="Search printer groups…"
                        value={groupSearch}
                        onChange={(e) => setGroupSearch(e.target.value)}
                      />
                      <div style={{ display: 'flex', gap: 6 }}>
                        <button
                          type="button"
                          className="adm-btn adm-btn-secondary adm-btn-sm"
                          onClick={() =>
                            setForm((prev) => ({
                              ...prev,
                              printer_group_ids: Array.from(
                                new Set([
                                  ...(Array.isArray(prev.printer_group_ids) ? prev.printer_group_ids : []),
                                  ...visibleGroups.map((g) => g.id),
                                ]),
                              ),
                            }))
                          }
                        >
                          Select All
                        </button>
                        <button
                          type="button"
                          className="adm-btn adm-btn-secondary adm-btn-sm"
                          onClick={() => setForm((prev) => ({ ...prev, printer_group_ids: [] }))}
                        >
                          Clear
                        </button>
                      </div>
                    </div>

                    <div className="prn-group-picker-list">
                      {!locGroups.length ? (
                        <div style={{ padding: 12, textAlign: 'center', fontSize: 12.5, color: '#64748b' }}>
                          No printer groups configured for this location. Prints all items by default.
                        </div>
                      ) : !visibleGroups.length ? (
                        <div style={{ padding: 12, textAlign: 'center', fontSize: 12.5, color: '#64748b' }}>
                          No printer groups match search.
                        </div>
                      ) : (
                        visibleGroups.map((g) => {
                          const checked = selectedIds.includes(g.id);
                          const count =
                            g.assignment_type === 'Product'
                              ? (g.product_ids || []).length
                              : (g.category_ids || []).length;
                          return (
                            <div
                              key={g.id}
                              className={`prn-group-picker-item ${checked ? 'checked' : ''}`}
                              onClick={() => toggleGroup(g.id)}
                            >
                              <div onClick={(e) => e.stopPropagation()} style={{ flex: 1 }}>
                                <AdminCheckbox
                                  checked={checked}
                                  onChange={() => toggleGroup(g.id)}
                                  label={g.name}
                                />
                              </div>
                              <span className="adm-badge adm-badge-gray">
                                {g.assignment_type || 'Category'} · {count}
                              </span>
                            </div>
                          );
                        })
                      )}
                    </div>
                  </div>

                  {selectedIds.length > 0 ? (
                    <div className="prn-group-tags">
                      {selectedIds.map((gid) => {
                        const grpName = groups.find((g) => g.id === gid)?.name || `Group #${gid}`;
                        return (
                          <span key={gid} className="prn-group-pill">
                            <span>{grpName}</span>
                            <FiX
                              size={13}
                              style={{ cursor: 'pointer' }}
                              onClick={() => toggleGroup(gid)}
                            />
                          </span>
                        );
                      })}
                    </div>
                  ) : (
                    <div style={{ marginTop: 6, fontSize: 11.5, color: '#64748b' }}>
                      None selected — prints all items by default. Select one or more groups to print separate kitchen receipts per group.
                    </div>
                  )}
                </div>
              );
            })()}
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiCheckSquare /> Printing Capabilities &amp; Roles
            </div>

            <div style={{ marginBottom: 10 }}>
              <AdminSwitch
                id="prn-enabled-toggle"
                checked={Boolean(form.is_enabled)}
                activeText="Enabled"
                inactiveText="Disabled"
                label="Enable Printer"
                description="Printer is active and ready to process print jobs."
                onChange={(checked) => setForm((p) => ({ ...p, is_enabled: checked }))}
              />
            </div>

            {[
              { key: 'is_default', title: 'Set as Default / Primary Printer', desc: 'Acts as the primary fallback printer.' },
              { key: 'order_receipt_enabled', title: 'Customer Bill Receipts', desc: 'Print sales & bill receipts.' },
              { key: 'kitchen_receipt_enabled', title: 'Kitchen Orders (KOT)', desc: 'Print kitchen order tickets.' },
              { key: 'print_reports', title: 'Daily Reports & Shift Summaries', desc: 'Print Z-reports & shift closes.' },
            ].map((chk, idx, arr) => (
              <div
                key={chk.key}
                className={`prn-check-card ${form[chk.key] ? 'checked' : ''}`}
                style={idx === arr.length - 1 ? { marginBottom: 0 } : undefined}
              >
                <AdminCheckbox
                  checked={Boolean(form[chk.key])}
                  onChange={(checked) => setForm((p) => ({ ...p, [chk.key]: checked }))}
                  label={chk.title}
                  description={chk.desc}
                  style={{ width: '100%' }}
                />
              </div>
            ))}
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiFileText /> Receipt Header Customization (Optional)
            </div>

            <div className="prn-modal-grid-2" style={{ marginBottom: 14 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiPrinter /> Receipt Business Name</label>
                <input
                  className="adm-input"
                  placeholder="Default business name"
                  value={form.business_name}
                  onChange={(e) => setForm((p) => ({ ...p, business_name: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiPhone /> Receipt Contact Phone</label>
                <input
                  className="adm-input"
                  placeholder="e.g. +91 9876543210"
                  value={form.phone_number}
                  onChange={(e) => setForm((p) => ({ ...p, phone_number: e.target.value }))}
                />
              </div>
            </div>

            <div className="adm-field">
              <label className="adm-label"><FiMapPin /> Address Line 1</label>
              <input
                className="adm-input"
                placeholder="123 Main Street"
                value={form.addr_line1}
                onChange={(e) => setForm((p) => ({ ...p, addr_line1: e.target.value }))}
              />
            </div>

            <div className="prn-modal-grid-2" style={{ marginBottom: 14 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiMapPin /> Address Line 2</label>
                <input
                  className="adm-input"
                  placeholder="Suite / Area"
                  value={form.addr_line2}
                  onChange={(e) => setForm((p) => ({ ...p, addr_line2: e.target.value }))}
                />
              </div>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiMapPin /> Address Line 3 / City</label>
                <input
                  className="adm-input"
                  placeholder="City, State"
                  value={form.addr_line3}
                  onChange={(e) => setForm((p) => ({ ...p, addr_line3: e.target.value }))}
                />
              </div>
            </div>

            <div className="prn-modal-grid-2">
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiHash /> Address Line 4 / Postal Code</label>
                <input
                  className="adm-input"
                  placeholder="PIN / ZIP"
                  value={form.addr_line4}
                  onChange={(e) => setForm((p) => ({ ...p, addr_line4: e.target.value }))}
                />
              </div>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiImage /> Store Logo URL / Path</label>
                <input
                  className="adm-input"
                  placeholder="/uploads/logo.png"
                  value={form.store_logo_path}
                  onChange={(e) => setForm((p) => ({ ...p, store_logo_path: e.target.value }))}
                />
              </div>
            </div>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
