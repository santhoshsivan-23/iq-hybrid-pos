import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  FiCheckSquare,
  FiCopy,
  FiDownload,
  FiEdit2,
  FiGrid,
  FiHash,
  FiLayout,
  FiMaximize2,
  FiPlus,
  FiPrinter,
  FiRefreshCw,
  FiSave,
  FiSearch,
  FiTrash2,
  FiUsers,
  FiX,
} from 'react-icons/fi';
import { MdQrCode2, MdTableRestaurant } from 'react-icons/md';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminModal, AdminPagination, AdminSelect, LocationPicker, useAdminFeedback } from '../adminUi';
import './TablesPage.css';

const CANVAS_W = 1200;
const CANVAS_H = 800;
const GRID_SIZE = 20;

export default function TablesPage({ businessId }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [floors, setFloors] = useState([]);
  const [tables, setTables] = useState([]);
  const [qrOrderType, setQrOrderType] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const [selectedFloorId, setSelectedFloorId] = useState('all');
  const [search, setSearch] = useState('');
  const [page, setPage] = useState(1);
  const limit = 20;

  // Create/Edit modal
  const [tableModalOpen, setTableModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [modalFloors, setModalFloors] = useState([]);
  const [formState, setFormState] = useState({
    location_id: null,
    floor_id: '',
    table_name: '',
    pax: '',
    shape: 'Square',
    status: 'Available',
  });
  const [formErr, setFormErr] = useState('');
  const [savingTable, setSavingTable] = useState(false);

  // Add Floor modal
  const [floorModalOpen, setFloorModalOpen] = useState(false);
  const [floorForm, setFloorForm] = useState({ location_id: null, name: '' });
  const [floorFormErr, setFloorFormErr] = useState('');
  const [savingFloor, setSavingFloor] = useState(false);

  // QR modal
  const [qrModalOpen, setQrModalOpen] = useState(false);
  const [qrData, setQrData] = useState(null);
  const [qrLoading, setQrLoading] = useState(false);
  const [qrCopied, setQrCopied] = useState(false);

  // Floor Plan Editor state
  const [fpOpen, setFpOpen] = useState(false);
  const [fpFloorId, setFpFloorId] = useState('');
  const [fpTables, setFpTables] = useState([]);
  const [fpSelectedId, setFpSelectedId] = useState(null);
  const [fpSnap, setFpSnap] = useState(true);
  const [fpSaving, setFpSaving] = useState(false);
  const fpDragRef = useRef(null);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const loadData = async () => {
    setLoading(true);
    setError('');
    try {
      const [floorsRes, tablesRes] = await Promise.all([
        AdminApi.get(`/api/floors${bizQuery}`),
        AdminApi.get(`/api/tables${bizQuery}`),
      ]);
      setFloors(floorsRes.floors || []);
      setTables(tablesRes.tables || []);
      const rawOrderType =
        tablesRes.order_type !== undefined ? tablesRes.order_type : tablesRes.qr_order_type;
      setQrOrderType(Number(rawOrderType) === 1 ? 1 : 0);
    } catch (err) {
      setError(err.message || 'Cannot reach the server.');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    setSelectedFloorId('all');
    setPage(1);
    loadData();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const stats = useMemo(() => {
    let avail = 0;
    let res = 0;
    tables.forEach((t) => {
      if (t.status === 'Available') avail += 1;
      else res += 1;
    });
    return { total: tables.length, avail, res };
  }, [tables]);

  const filteredTables = useMemo(() => {
    const q = search.trim().toLowerCase();
    return tables.filter((t) => {
      const matchFloor = selectedFloorId === 'all' || String(t.floor_id) === String(selectedFloorId);
      const matchSearch =
        !q ||
        (t.table_name || '').toLowerCase().includes(q) ||
        (t.floor_name || '').toLowerCase().includes(q) ||
        String(t.id).includes(q);
      return matchFloor && matchSearch;
    });
  }, [tables, selectedFloorId, search]);

  const totalPages = Math.max(1, Math.ceil(filteredTables.length / limit));
  const safePage = Math.min(page, totalPages);
  const pageItems = filteredTables.slice((safePage - 1) * limit, safePage * limit);
  const isStaticQr = Number(qrOrderType) === 1;

  const loadFloorsForModalLocation = async (locId, preserveFloorId = null) => {
    setFormState((p) => ({
      ...p,
      location_id: locId ? Number(locId) : null,
      floor_id: preserveFloorId ? String(preserveFloorId) : '',
    }));
    if (!locId) {
      setModalFloors([]);
      return;
    }
    try {
      const res = await AdminApi.get(`/api/floors${bizQuery}`, { locationId: locId });
      const list = res?.floors || [];
      setModalFloors(list);
      setFormState((p) => {
        const nextFloor =
          preserveFloorId && list.some((f) => String(f.id) === String(preserveFloorId))
            ? String(preserveFloorId)
            : list[0]
              ? String(list[0].id)
              : '';
        return { ...p, floor_id: nextFloor };
      });
    } catch {
      setModalFloors([]);
    }
  };

  // Create / Edit handlers
  const openAddModal = () => {
    setEditingId(null);
    setFormErr('');
    const locId = writeLocationId || null;
    setModalFloors(floors);
    setFormState({
      location_id: locId,
      floor_id: selectedFloorId !== 'all' ? String(selectedFloorId) : floors[0] ? String(floors[0].id) : '',
      table_name: '',
      pax: '',
      shape: 'Square',
      status: 'Available',
    });
    setTableModalOpen(true);
  };

  const openEditModal = (t) => {
    setEditingId(t.id);
    setFormErr('');
    const floorRow = floors.find((f) => String(f.id) === String(t.floor_id));
    const tableLocId = t.location_id || floorRow?.location_id || writeLocationId || null;
    setModalFloors(floors);
    setFormState({
      location_id: tableLocId ? Number(tableLocId) : null,
      floor_id: t.floor_id ? String(t.floor_id) : '',
      table_name: t.table_name || '',
      pax: t.pax !== undefined && t.pax !== null ? String(t.pax) : '0',
      shape: t.shape || 'Square',
      status: t.status || 'Available',
    });
    setTableModalOpen(true);
    if (tableLocId && writeLocationId && Number(tableLocId) !== Number(writeLocationId)) {
      loadFloorsForModalLocation(tableLocId, t.floor_id);
    }
  };

  const handleSaveTable = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const selectedLocId = formState.location_id || writeLocationId;
    const fid = parseInt(formState.floor_id, 10);
    const nameVal = formState.table_name.trim();
    if (!selectedLocId) return setFormErr('Please select a business location.');
    if (!fid || Number.isNaN(fid)) return setFormErr('Please select a floor.');
    if (!nameVal) return setFormErr('Table Name is required.');

    let paxInt = 0;
    if (String(formState.pax).trim() !== '') {
      paxInt = parseInt(formState.pax, 10);
      if (Number.isNaN(paxInt) || paxInt < 0) {
        return setFormErr('Pax Count must be a valid non-negative number.');
      }
    }

    const payload = {
      location_id: Number(selectedLocId),
      floor_id: fid,
      table_name: nameVal,
      status: formState.status || 'Available',
      shape: formState.shape || 'Square',
      pax: paxInt,
      business_id: businessId,
    };

    const reqOpts = { locationId: selectedLocId };
    setSavingTable(true);
    try {
      if (editingId) {
        await AdminApi.put(`/api/tables/${editingId}`, payload, reqOpts);
        toast('Table updated successfully.', 'success');
      } else {
        await AdminApi.post('/api/tables', payload, reqOpts);
        toast('Table created successfully.', 'success');
      }
      setTableModalOpen(false);
      setSelectedFloorId(String(fid));
      setPage(1);
      await loadData();
    } catch (err) {
      setFormErr(err.message || 'Failed to save table.');
    } finally {
      setSavingTable(false);
    }
  };

  const openFloorModal = () => {
    setFloorFormErr('');
    setFloorForm({ location_id: writeLocationId || null, name: '' });
    setFloorModalOpen(true);
  };

  const handleSaveFloor = async (e) => {
    e?.preventDefault();
    setFloorFormErr('');
    const locId = floorForm.location_id || writeLocationId;
    const name = floorForm.name.trim();
    if (!locId) return setFloorFormErr('Please select a business location.');
    if (!name) return setFloorFormErr('Floor name is required.');
    setSavingFloor(true);
    try {
      await AdminApi.post(
        '/api/floors',
        { name, location_id: Number(locId), business_id: businessId },
        { locationId: locId }
      );
      setFloorModalOpen(false);
      toast(`Floor "${name}" created.`, 'success');
      await loadData();
    } catch (err) {
      setFloorFormErr(err.message || 'Failed to create floor.');
    } finally {
      setSavingFloor(false);
    }
  };

  const handleDeleteTable = async (t) => {
    const ok = await confirm({
      title: 'Delete Table?',
      itemName: `${t.table_name} · Table #${t.id}`,
      message: 'Are you sure you want to permanently remove this table and its floor placement? This action cannot be undone.',
      confirmLabel: 'Delete Table',
      danger: true,
    });
    if (!ok) return;
    try {
      const floorRow = floors.find((f) => String(f.id) === String(t.floor_id));
      const locId = t.location_id || floorRow?.location_id || writeLocationId;
      await AdminApi.del(
        `/api/tables/${t.id}`,
        locId ? { locationId: locId } : undefined
      );
      toast(`Table "${t.table_name}" deleted successfully.`, 'success');
      await loadData();
    } catch (err) {
      toast(err.message || 'Failed to delete table.', 'error');
    }
  };

  // QR handlers
  const handleCopyTableLink = (t) => {
    const link = t.qr_url
      ? t.qr_url
      : `${window.location.origin}/?tableId=${t.id}${businessId ? `&business_id=${encodeURIComponent(businessId)}` : ''}`;
    navigator.clipboard
      .writeText(link)
      .then(() => toast(`Table #${t.id} link copied to clipboard.`, 'success'))
      .catch(() => toast(`Table #${t.id} link: ${link}`));
  };

  const openQrModal = async (t) => {
    setQrCopied(false);
    setQrData(null);
    setQrLoading(true);
    setQrModalOpen(true);
    try {
      const floorRow = floors.find((f) => String(f.id) === String(t.floor_id));
      const locId = t.location_id || floorRow?.location_id || writeLocationId;
      const res = await AdminApi.get(
        `/api/tables/${t.id}/qr${bizQuery}`,
        locId ? { locationId: locId } : undefined
      );
      setQrData(res);
    } catch (err) {
      toast(err.message || 'Could not generate QR.', 'error');
    } finally {
      setQrLoading(false);
    }
  };

  // Floor Plan Editor helpers
  const initFloorTables = (targetFloorId, autoArrangeIfZero = true) => {
    const mapped = tables
      .filter((t) => String(t.floor_id) === String(targetFloorId))
      .map((t) => {
        const shape = t.shape || 'Square';
        const w = parseFloat(t.width) || (shape === 'Rectangle' ? 140 : 100);
        const h = parseFloat(t.height) || (shape === 'Rectangle' ? 90 : 100);
        return {
          id: t.id,
          table_name: t.table_name,
          status: t.status || 'Available',
          shape,
          position_x: parseFloat(t.position_x) || 0,
          position_y: parseFloat(t.position_y) || 0,
          width: w,
          height: h,
          has_active_order: Boolean(t.has_active_order),
        };
      });

    const allZero =
      autoArrangeIfZero &&
      mapped.length > 1 &&
      mapped.every((x) => x.position_x === 0 && x.position_y === 0);

    if (allZero) {
      const cols = 5;
      return mapped.map((t, i) => {
        const col = i % cols;
        const row = Math.floor(i / cols);
        const dw = t.shape === 'Rectangle' ? 140 : 100;
        const dh = t.shape === 'Rectangle' ? 90 : 100;
        return {
          ...t,
          width: t.width || dw,
          height: t.height || dh,
          position_x: 40 + col * (dw + 30),
          position_y: 40 + row * (dh + 30),
        };
      });
    }
    return mapped;
  };

  const openFloorPlanModal = (initialId) => {
    let target = initialId;
    if (!target || target === 'all') {
      target = selectedFloorId !== 'all' ? selectedFloorId : floors[0]?.id ? String(floors[0].id) : '';
    }
    if (!target) {
      toast('Please create at least one floor first.', 'error');
      return;
    }
    setFpFloorId(String(target));
    setFpSelectedId(null);
    setFpTables(initFloorTables(target, true));
    setFpOpen(true);
  };

  const autoArrangeFp = () => {
    const cols = 5;
    setFpTables((prev) =>
      prev.map((t, i) => {
        const col = i % cols;
        const row = Math.floor(i / cols);
        const dw = t.shape === 'Rectangle' ? 140 : 100;
        const dh = t.shape === 'Rectangle' ? 90 : 100;
        return {
          ...t,
          width: t.width || dw,
          height: t.height || dh,
          position_x: 40 + col * (dw + 30),
          position_y: 40 + row * (dh + 30),
        };
      }),
    );
    toast('Tables auto-arranged in a neat grid.');
  };

  const alignSelectedFp = (dir) => {
    if (!fpSelectedId) {
      toast('Select a table to align.', 'error');
      return;
    }
    setFpTables((prev) =>
      prev.map((t) => {
        if (t.id !== fpSelectedId) return t;
        let x = t.position_x;
        let y = t.position_y;
        if (dir === 'left') x = 20;
        else if (dir === 'center') x = Math.round((CANVAS_W - t.width) / 2);
        else if (dir === 'right') x = CANVAS_W - t.width - 20;
        else if (dir === 'top') y = 20;
        else if (dir === 'middle') y = Math.round((CANVAS_H - t.height) / 2);
        else if (dir === 'bottom') y = CANVAS_H - t.height - 20;
        if (fpSnap) {
          x = Math.round(x / GRID_SIZE) * GRID_SIZE;
          y = Math.round(y / GRID_SIZE) * GRID_SIZE;
        }
        return { ...t, position_x: x, position_y: y };
      }),
    );
  };

  useEffect(() => {
    if (!fpOpen) return;
    const onMove = (e) => {
      const drag = fpDragRef.current;
      if (!drag) return;
      const dx = e.clientX - drag.startX;
      const dy = e.clientY - drag.startY;
      setFpTables((prev) =>
        prev.map((t) => {
          if (t.id !== drag.id) return t;
          if (drag.mode === 'move') {
            let nx = drag.origX + dx;
            let ny = drag.origY + dy;
            if (fpSnap) {
              nx = Math.round(nx / GRID_SIZE) * GRID_SIZE;
              ny = Math.round(ny / GRID_SIZE) * GRID_SIZE;
            }
            nx = Math.max(0, Math.min(nx, CANVAS_W - t.width));
            ny = Math.max(0, Math.min(ny, CANVAS_H - t.height));
            return { ...t, position_x: nx, position_y: ny };
          }
          // resize
          let nw;
          let nh;
          if (t.shape === 'Circle' || t.shape === 'Square') {
            const delta = Math.max(dx, dy);
            let size = drag.origW + delta;
            if (fpSnap) size = Math.round(size / GRID_SIZE) * GRID_SIZE;
            size = Math.max(60, Math.min(size, 360));
            nw = size;
            nh = size;
          } else {
            nw = drag.origW + dx;
            nh = drag.origH + dy;
            if (fpSnap) {
              nw = Math.round(nw / GRID_SIZE) * GRID_SIZE;
              nh = Math.round(nh / GRID_SIZE) * GRID_SIZE;
            }
            nw = Math.max(70, Math.min(nw, 400));
            nh = Math.max(50, Math.min(nh, 300));
          }
          nw = Math.min(nw, CANVAS_W - t.position_x);
          nh = Math.min(nh, CANVAS_H - t.position_y);
          return { ...t, width: nw, height: nh };
        }),
      );
    };
    const onUp = () => {
      fpDragRef.current = null;
    };
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [fpOpen, fpSnap]);

  const handleSaveFloorPlan = async () => {
    if (!fpFloorId) return;
    setFpSaving(true);
    try {
      const floorRow = floors.find((f) => String(f.id) === String(fpFloorId));
      const locId = floorRow?.location_id || writeLocationId;
      await AdminApi.put(
        `/api/floors/${fpFloorId}/floor-plan${bizQuery}`,
        {
          canvas_width: CANVAS_W,
          canvas_height: CANVAS_H,
          business_id: businessId,
          tables: fpTables.map((t) => ({
            id: t.id,
            shape: t.shape,
            position_x: t.position_x,
            position_y: t.position_y,
            width: t.width,
            height: t.height,
          })),
        },
        locId ? { locationId: locId } : undefined
      );
      toast('Floor plan layout saved successfully.', 'success');
      await loadData();
    } catch (err) {
      toast(err.message || 'Failed to save floor plan.', 'error');
    } finally {
      setFpSaving(false);
    }
  };

  const fpSelectedTable = fpTables.find((t) => t.id === fpSelectedId) || null;
  const activeFloorObj = floors.find((f) => String(f.id) === String(selectedFloorId));

  return (
    <div className="tbl-page">
      <header className="tbl-header">
        <div className="tbl-header-left">
          <div className="tbl-header-icon">
            <MdTableRestaurant />
          </div>
          <div>
            <h1>Tables &amp; QR Codes</h1>
            <p>Manage dine-in restaurant tables and generate Smart Ordering QR codes.</p>
          </div>
        </div>
        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
          <button type="button" className="adm-btn adm-btn-secondary" onClick={openFloorModal}>
            <FiLayout />
            <span>Add Floor</span>
          </button>
          <button type="button" className="adm-btn adm-btn-primary" onClick={openAddModal}>
            <FiPlus />
            <span>Create Table</span>
          </button>
        </div>
      </header>

      <section className="tbl-stats-grid">
        <div className="tbl-stat-card">
          <div>
            <div className="tbl-stat-label">Total Tables</div>
            <div className="tbl-stat-value">{stats.total}</div>
          </div>
          <div className="tbl-stat-icon total">
            <MdTableRestaurant />
          </div>
        </div>
        <div className="tbl-stat-card">
          <div>
            <div className="tbl-stat-label">Available</div>
            <div className="tbl-stat-value" style={{ color: '#168b3b' }}>{stats.avail}</div>
          </div>
          <div className="tbl-stat-icon avail">
            <FiGrid />
          </div>
        </div>
        <div className="tbl-stat-card">
          <div>
            <div className="tbl-stat-label">Reserved</div>
            <div className="tbl-stat-value" style={{ color: '#ed7900' }}>{stats.res}</div>
          </div>
          <div className="tbl-stat-icon res">
            <FiUsers />
          </div>
        </div>
      </section>

      <section className="tbl-main-card">
        <div className="tbl-main-card-header">
          <div className="tbl-card-title">
            <div className="tbl-card-title-icon">
              <FiLayout />
            </div>
            <span>Floor &amp; Table List</span>
          </div>

          <div className="tbl-header-actions">
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => openFloorPlanModal(selectedFloorId)}
            >
              <FiMaximize2 />
              <span>Floor Plan Editor</span>
            </button>
            <div className="tbl-search-wrap">
              <FiSearch className="tbl-search-icon" />
              <input
                type="text"
                className="tbl-search-box"
                placeholder="Search table name or floor..."
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>
          </div>
        </div>

        <div className="tbl-floor-tabs">
          <button
            type="button"
            className={`tbl-floor-tab ${selectedFloorId === 'all' ? 'active' : ''}`}
            onClick={() => {
              setSelectedFloorId('all');
              setPage(1);
            }}
          >
            All Floors ({tables.length})
          </button>
          {floors.map((f) => {
            const count = tables.filter((t) => String(t.floor_id) === String(f.id)).length;
            const active = String(selectedFloorId) === String(f.id);
            return (
              <button
                key={f.id}
                type="button"
                className={`tbl-floor-tab ${active ? 'active' : ''}`}
                onClick={() => {
                  setSelectedFloorId(String(f.id));
                  setPage(1);
                }}
              >
                {f.name} ({count})
              </button>
            );
          })}
          {selectedFloorId !== 'all' && activeFloorObj ? (
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              style={{ marginLeft: 'auto' }}
              onClick={() => openFloorPlanModal(selectedFloorId)}
            >
              <FiLayout />
              <span>Floor Plan ({activeFloorObj.name})</span>
            </button>
          ) : null}
        </div>

        <div className="tbl-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading tables…</div>
          ) : error ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#dc2626' }}>
              <p>{error}</p>
              <button type="button" className="adm-btn adm-btn-secondary adm-btn-sm" onClick={loadData}>
                <FiRefreshCw /> Retry
              </button>
            </div>
          ) : !pageItems.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No tables found. Click <strong>Create Table</strong> to add one.
            </div>
          ) : (
            <table className="tbl-table">
              <thead>
                <tr>
                  <th style={{ width: 100 }}>Table ID</th>
                  <th>Table Name</th>
                  <th>Floor</th>
                  <th style={{ width: 110 }}>Pax</th>
                  <th style={{ width: 140 }}>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {pageItems.map((t) => {
                  const statusCls = t.has_active_order
                    ? 'occupied'
                    : t.status === 'Reserved'
                    ? 'reserved'
                    : 'available';
                  const statusText = t.has_active_order ? 'Occupied' : t.status || 'Available';
                  return (
                    <tr key={t.id}>
                      <td>
                        <strong>#{t.id}</strong>
                      </td>
                      <td>
                        <strong style={{ color: '#111827' }}>{t.table_name}</strong>
                      </td>
                      <td>
                        <span className="tbl-floor-badge">{t.floor_name || `Floor ${t.floor_id}`}</span>
                      </td>
                      <td>
                        <span className="tbl-pax-badge">
                          <FiUsers size={12} /> {t.pax ?? 0} Pax
                        </span>
                      </td>
                      <td>
                        <span className={`tbl-status ${statusCls}`}>
                          <span className="tbl-status-dot" />
                          {statusText}
                        </span>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          {isStaticQr ? (
                            <>
                              <button
                                type="button"
                                className="adm-act-btn copy"
                                onClick={() => handleCopyTableLink(t)}
                              >
                                <FiCopy /> Copy Link
                              </button>
                              <button
                                type="button"
                                className="adm-act-btn qr"
                                onClick={() => openQrModal(t)}
                              >
                                <MdQrCode2 /> QR Code
                              </button>
                            </>
                          ) : null}
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openEditModal(t)}
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDeleteTable(t)}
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
          page={safePage}
          totalPages={totalPages}
          total={filteredTables.length}
          limit={limit}
          label="tables"
          onPageChange={setPage}
        />
      </section>

      {/* CREATE / EDIT TABLE MODAL */}
      <AdminModal
        open={tableModalOpen}
        onClose={() => setTableModalOpen(false)}
        title={editingId ? `Edit Table #${editingId}` : 'Create Table'}
        subtitle="Configure floor placement, seating capacity, and table shape."
        icon={<MdTableRestaurant />}
        iconColor="green"
        size="md"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setTableModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={savingTable} onClick={handleSaveTable}>
              <FiSave />
              <span>{savingTable ? 'Saving…' : editingId ? 'Save Changes' : 'Create Table'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSaveTable}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiLayout /> Location &amp; Identity
            </div>
            <LocationPicker
              mode="single"
              includeInactive={Boolean(editingId)}
              selectedId={formState.location_id}
              onChange={(val) => loadFloorsForModalLocation(val, null)}
              label="Branch Location *"
            />
            <div className="adm-field">
              <label className="adm-label" htmlFor="tbl-floor">
                <FiLayout /> Floor *
              </label>
              <AdminSelect
                id="tbl-floor"
                placeholder="Select Floor"
                value={formState.floor_id}
                onChange={(val) => setFormState((p) => ({ ...p, floor_id: val }))}
                options={modalFloors.map((f) => ({ value: String(f.id), label: f.name }))}
              />
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label" htmlFor="tbl-name">
                <FiHash /> Table Name *
              </label>
              <input
                id="tbl-name"
                className="adm-input"
                type="text"
                placeholder="Table 1"
                value={formState.table_name}
                onChange={(e) => setFormState((p) => ({ ...p, table_name: e.target.value }))}
                required
              />
              <span className="adm-hint">
                The unique Table ID from MySQL will be embedded directly into the QR code.
              </span>
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiUsers /> Seating, Shape &amp; Status
            </div>
            <div className="tbl-modal-pair-grid">
              <div className="adm-field">
                <label className="adm-label" htmlFor="tbl-pax">
                  <FiUsers /> Pax Count
                </label>
                <input
                  id="tbl-pax"
                  className="adm-input"
                  type="number"
                  min="0"
                  step="1"
                  placeholder="e.g. 4"
                  value={formState.pax}
                  onChange={(e) => setFormState((p) => ({ ...p, pax: e.target.value }))}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="tbl-shape">
                  <FiGrid /> Table Shape
                </label>
                <AdminSelect
                  id="tbl-shape"
                  value={formState.shape}
                  onChange={(val) => setFormState((p) => ({ ...p, shape: val }))}
                  options={[
                    { value: 'Square', label: 'Square (Default)' },
                    { value: 'Rectangle', label: 'Rectangle' },
                    { value: 'Circle', label: 'Circle' },
                  ]}
                />
              </div>
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label" htmlFor="tbl-status">
                <FiCheckSquare /> Initial Status
              </label>
              <AdminSelect
                id="tbl-status"
                value={formState.status}
                onChange={(val) => setFormState((p) => ({ ...p, status: val }))}
                options={[
                  { value: 'Available', label: 'Available' },
                  { value: 'Reserved', label: 'Reserved' },
                ]}
              />
            </div>
          </div>
        </form>
      </AdminModal>

      {/* CREATE FLOOR MODAL */}
      <AdminModal
        open={floorModalOpen}
        onClose={() => setFloorModalOpen(false)}
        title="Add Floor"
        subtitle="Create a new dining floor under a branch location."
        icon={<FiLayout />}
        iconColor="green"
        size="sm"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setFloorModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={savingFloor} onClick={handleSaveFloor}>
              <FiSave />
              <span>{savingFloor ? 'Saving…' : 'Create Floor'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSaveFloor}>
          {floorFormErr ? <div className="adm-alert-error">{floorFormErr}</div> : null}
          <LocationPicker
            mode="single"
            selectedId={floorForm.location_id}
            onChange={(val) => setFloorForm((p) => ({ ...p, location_id: val ? Number(val) : null }))}
            label="Branch Location *"
          />
          <div className="adm-field" style={{ marginBottom: 0 }}>
            <label className="adm-label" htmlFor="floor-name-input">
              <FiLayout /> Floor Name *
            </label>
            <input
              id="floor-name-input"
              className="adm-input"
              placeholder="e.g. Ground Floor, Rooftop"
              value={floorForm.name}
              onChange={(e) => setFloorForm((p) => ({ ...p, name: e.target.value }))}
              required
            />
          </div>
        </form>
      </AdminModal>

      {/* QR CODE VIEW & PRINT MODAL */}
      <AdminModal
        open={qrModalOpen}
        onClose={() => setQrModalOpen(false)}
        title="Table QR Code"
        subtitle={qrData ? `${qrData.floor_name || 'Floor'} · Unique ID: #${qrData.table_id}` : 'Generating table placard'}
        icon={<MdQrCode2 />}
        iconColor="green"
        size="sm"
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              disabled={!qrData?.qr_data_url}
              onClick={() => {
                if (!qrData?.qr_data_url) return;
                const a = document.createElement('a');
                a.href = qrData.qr_data_url;
                a.download = `Table-${qrData.table_id}-QR.png`;
                document.body.appendChild(a);
                a.click();
                document.body.removeChild(a);
              }}
            >
              <FiDownload /> Download PNG
            </button>
            <button type="button" className="adm-btn adm-btn-primary" onClick={() => window.print()}>
              <FiPrinter /> Print Placard
            </button>
          </>
        }
      >
        <div className="tbl-qr-placard tbl-printable-placard">
          <div style={{ fontSize: 12, fontWeight: 800, color: '#16a34a', textTransform: 'uppercase', letterSpacing: 1 }}>
            IQ Smart Ordering
          </div>
          <h3 style={{ margin: '4px 0 2px', fontSize: 22, fontWeight: 800, color: '#111827' }}>
            {qrData?.table_name || 'Table'}
          </h3>
          <div style={{ fontSize: 12, color: '#6b7280', marginBottom: 14 }}>
            {qrData ? `${qrData.floor_name || 'Floor'} · Unique ID: #${qrData.table_id}` : 'Loading…'}
          </div>
          {qrLoading ? (
            <div style={{ width: 220, height: 220, display: 'flex', alignItems: 'center', justifyContent: 'center', color: '#64748b' }}>
              Generating QR…
            </div>
          ) : qrData?.qr_data_url ? (
            <img src={qrData.qr_data_url} alt="Table QR Code" />
          ) : null}
          <div style={{ marginTop: 12, fontWeight: 700, fontSize: 13, color: '#374151' }}>
            Scan to View Menu &amp; Order
          </div>
        </div>

        <div className="tbl-qr-url-row">
          <input type="text" className="adm-input" readOnly value={qrData?.qr_url || 'Generating QR code…'} />
          <button
            type="button"
            className="adm-btn adm-btn-secondary adm-btn-sm"
            onClick={() => {
              if (!qrData?.qr_url) return;
              navigator.clipboard.writeText(qrData.qr_url).then(() => {
                setQrCopied(true);
                toast('QR Code URL copied.', 'success');
                setTimeout(() => setQrCopied(false), 1800);
              });
            }}
          >
            <FiCopy /> {qrCopied ? 'Copied!' : 'Copy'}
          </button>
        </div>
      </AdminModal>

      {/* INTERACTIVE FLOOR PLAN EDITOR MODAL */}
      {fpOpen && (
        <div className="tbl-fp-overlay" onMouseDown={(e) => { if (e.target === e.currentTarget) setFpOpen(false); }}>
          <div className="tbl-fp-modal">
            <div className="tbl-fp-head">
              <div style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
                <div className="tbl-card-title-icon" style={{ background: '#dcfce7', color: '#16a34a' }}>
                  <FiLayout />
                </div>
                <strong style={{ fontSize: 16.5, color: '#111827' }}>Floor Plan Editor</strong>
                <div className="tbl-fp-head-select" style={{ width: 190 }}>
                  <AdminSelect
                    size="sm"
                    value={fpFloorId}
                    onChange={(val) => {
                      setFpFloorId(val);
                      setFpSelectedId(null);
                      setFpTables(initFloorTables(val, true));
                    }}
                    options={floors.map((f) => ({ value: String(f.id), label: f.name }))}
                  />
                </div>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <button
                  type="button"
                  className="adm-btn adm-btn-primary adm-btn-sm"
                  disabled={fpSaving}
                  onClick={handleSaveFloorPlan}
                >
                  <FiSave /> {fpSaving ? 'Saving…' : 'Save Floor Plan'}
                </button>
                <button type="button" className="admin-modal-close" onClick={() => setFpOpen(false)} aria-label="Close">
                  <FiX />
                </button>
              </div>
            </div>

            <div className="tbl-fp-toolbar">
              <div className="tbl-fp-tool-group">
                <button type="button" className="adm-btn adm-btn-secondary adm-btn-sm" onClick={autoArrangeFp}>
                  <FiGrid color="#16a34a" /> Auto Arrange
                </button>
                <label
                  style={{
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 8,
                    padding: '4px 10px',
                    border: '1px solid #e5e7eb',
                    borderRadius: 8,
                    background: '#ffffff',
                    fontSize: 12.5,
                    fontWeight: 600,
                    color: '#111827',
                    cursor: 'pointer',
                  }}
                >
                  <span>Grid Snap</span>
                  <span className="adm-switch" style={{ width: 36, height: 20 }}>
                    <input type="checkbox" checked={fpSnap} onChange={(e) => setFpSnap(e.target.checked)} />
                    <span className="adm-switch-slider" />
                  </span>
                  <span style={{ fontSize: 11.5, fontWeight: 700, color: fpSnap ? '#16a34a' : '#6b7280' }}>
                    {fpSnap ? 'ON' : 'OFF'}
                  </span>
                </label>
              </div>

              <div className="tbl-fp-sep" />

              <div className="tbl-fp-tool-group">
                {['left', 'center', 'right', 'top', 'middle', 'bottom'].map((dir) => (
                  <button
                    key={dir}
                    type="button"
                    className="adm-btn adm-btn-secondary adm-btn-sm"
                    onClick={() => alignSelectedFp(dir)}
                  >
                    {dir.charAt(0).toUpperCase() + dir.slice(1)}
                  </button>
                ))}
              </div>

              <div className="tbl-fp-sep" />

              <div
                className="tbl-fp-tool-group"
                style={{ opacity: fpSelectedTable ? 1 : 0.45, pointerEvents: fpSelectedTable ? 'auto' : 'none' }}
              >
                <span style={{ fontSize: 12, fontWeight: 700, color: '#111827' }}>
                  Table: {fpSelectedTable?.table_name || '—'}
                </span>
                <div style={{ width: 122 }}>
                  <AdminSelect
                    size="sm"
                    value={fpSelectedTable?.shape || 'Square'}
                    onChange={(nextShape) => {
                      setFpTables((prev) =>
                        prev.map((t) => {
                          if (t.id !== fpSelectedId) return t;
                          let w = t.width;
                          let h = t.height;
                          if (nextShape === 'Rectangle' && w === h) {
                            w = 140;
                            h = 90;
                          } else if (nextShape !== 'Rectangle' && w !== h) {
                            const s = Math.max(w, h);
                            w = s;
                            h = s;
                          }
                          return { ...t, shape: nextShape, width: w, height: h };
                        }),
                      );
                    }}
                    options={[
                      { value: 'Square', label: 'Square' },
                      { value: 'Rectangle', label: 'Rectangle' },
                      { value: 'Circle', label: 'Circle' },
                    ]}
                  />
                </div>
                {[
                  { key: 'width', label: 'W', min: 50, max: 400 },
                  { key: 'height', label: 'H', min: 50, max: 400 },
                  { key: 'position_x', label: 'X', min: 0, max: CANVAS_W },
                  { key: 'position_y', label: 'Y', min: 0, max: CANVAS_H },
                ].map((dim) => (
                  <label key={dim.label} style={{ display: 'inline-flex', alignItems: 'center', gap: 4, fontSize: 12 }}>
                    <span>{dim.label}:</span>
                    <input
                      type="number"
                      min={dim.min}
                      max={dim.max}
                      step="10"
                      value={fpSelectedTable ? Math.round(fpSelectedTable[dim.key]) : ''}
                      onChange={(e) => {
                        const val = parseFloat(e.target.value) || 0;
                        setFpTables((prev) =>
                          prev.map((t) => {
                            if (t.id !== fpSelectedId) return t;
                            const next = { ...t, [dim.key]: Math.max(dim.min, Math.min(val, dim.max)) };
                            next.position_x = Math.min(next.position_x, CANVAS_W - next.width);
                            next.position_y = Math.min(next.position_y, CANVAS_H - next.height);
                            return next;
                          }),
                        );
                      }}
                      style={{ width: 56, padding: '3px 5px', fontSize: 12, borderRadius: 6, border: '1px solid #cbd5e1' }}
                    />
                  </label>
                ))}
              </div>
            </div>

            <div className="tbl-fp-viewport">
              <div
                className="tbl-fp-canvas"
                onMouseDown={(e) => {
                  if (e.target === e.currentTarget) setFpSelectedId(null);
                }}
              >
                {fpTables.map((table) => {
                  const statusText = table.has_active_order ? 'Occupied' : table.status;
                  return (
                    <div
                      key={table.id}
                      className={`tbl-fp-table shape-${table.shape} ${fpSelectedId === table.id ? 'selected' : ''}`}
                      style={{
                        left: table.position_x,
                        top: table.position_y,
                        width: table.width,
                        height: table.height,
                      }}
                      onMouseDown={(e) => {
                        e.stopPropagation();
                        setFpSelectedId(table.id);
                        const isResize = e.target.classList.contains('tbl-fp-resize');
                        fpDragRef.current = {
                          id: table.id,
                          mode: isResize ? 'resize' : 'move',
                          startX: e.clientX,
                          startY: e.clientY,
                          origX: table.position_x,
                          origY: table.position_y,
                          origW: table.width,
                          origH: table.height,
                        };
                      }}
                    >
                      <div style={{ fontWeight: 700, fontSize: 13, color: '#1e293b', pointerEvents: 'none' }}>
                        {table.table_name}
                      </div>
                      <div
                        style={{
                          fontSize: 10,
                          fontWeight: 600,
                          padding: '2px 7px',
                          borderRadius: 10,
                          marginTop: 4,
                          pointerEvents: 'none',
                          background:
                            statusText === 'Occupied'
                              ? '#ffedd5'
                              : statusText === 'Reserved'
                              ? '#f1f5f9'
                              : '#dcfce7',
                          color:
                            statusText === 'Occupied'
                              ? '#c2410c'
                              : statusText === 'Reserved'
                              ? '#475569'
                              : '#15803d',
                        }}
                      >
                        {statusText}
                      </div>
                      <div className="tbl-fp-resize" title="Drag to resize" />
                    </div>
                  );
                })}
              </div>
            </div>

            <div className="tbl-fp-foot">
              <div style={{ fontSize: 12, color: '#64748b', display: 'flex', alignItems: 'center', gap: 16 }}>
                <span>Click a table to select · Drag to reposition · Drag bottom-right handle to resize</span>
                <strong>
                  {fpTables.length} table{fpTables.length === 1 ? '' : 's'}
                </strong>
              </div>
              <button type="button" className="adm-btn adm-btn-secondary btn-sm" onClick={() => setFpOpen(false)}>
                Close
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
