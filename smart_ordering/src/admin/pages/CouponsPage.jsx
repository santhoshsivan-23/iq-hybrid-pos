import React, { useEffect, useMemo, useState } from 'react';
import {
  FiAward,
  FiCalendar,
  FiClock,
  FiDollarSign,
  FiEdit2,
  FiHash,
  FiInfo,
  FiLayers,
  FiPauseCircle,
  FiPercent,
  FiPlus,
  FiRefreshCw,
  FiSave,
  FiSearch,
  FiShoppingBag,
  FiTag,
  FiTrash2,
  FiX,
  FiZap,
} from 'react-icons/fi';
import { AdminApi } from '../adminApi';
import { AdminDatePicker, AdminModal, AdminSelect, useAdminFeedback } from '../adminUi';
import './CouponsPage.css';

function pad2(n) {
  return n < 10 ? `0${n}` : String(n);
}

function localYmd(dateObj) {
  return `${dateObj.getFullYear()}-${pad2(dateObj.getMonth() + 1)}-${pad2(dateObj.getDate())}`;
}

function addDaysYmd(baseDate, days) {
  const d = new Date(baseDate.getTime());
  d.setDate(d.getDate() + days);
  return localYmd(d);
}

function formatDisplayDate(ymd) {
  if (!ymd || !/^\d{4}-\d{2}-\d{2}$/.test(ymd)) return ymd || '—';
  const [y, m, d] = ymd.split('-').map(Number);
  return new Date(y, m - 1, d).toLocaleDateString('en-IN', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  });
}

function formatDisplayTime(hms) {
  if (!hms) return '—';
  const parts = String(hms).split(':');
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1] || '0', 10);
  if (Number.isNaN(h) || Number.isNaN(m)) return String(hms);
  const ampm = h >= 12 ? 'PM' : 'AM';
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${pad2(h12)}:${pad2(m)} ${ampm}`;
}

function parseTimeSeconds(timeStr) {
  const parts = String(timeStr || '').trim().split(':');
  if (parts.length < 2) return null;
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  let s = parts[2] !== undefined ? parseInt(parts[2], 10) : 0;
  if (Number.isNaN(h) || Number.isNaN(m) || Number.isNaN(s) || h < 0 || h > 23 || m < 0 || m > 59 || s < 0 || s > 59) {
    return null;
  }
  if (h === 23 && m === 59 && parts.length === 2) s = 59;
  return { seconds: h * 3600 + m * 60 + s, hms: `${pad2(h)}:${pad2(m)}:${pad2(s)}` };
}

export default function CouponsPage() {
  const { toast, confirm } = useAdminFeedback();

  const [coupons, setCoupons] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const [typeFilter, setTypeFilter] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [search, setSearch] = useState('');

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingCoupon, setEditingCoupon] = useState(null);
  const [saving, setSaving] = useState(false);
  const [formErr, setFormErr] = useState('');
  const [form, setForm] = useState({
    coupon_name: '',
    coupon_code: '',
    coupon_type: 'Discount',
    status: 'Active',
    discount_type: 'fixed',
    discount_value: '',
    min_purchase_amount: '0',
    min_quantity: '1',
    total_quantity: '100',
    start_date: localYmd(new Date()),
    end_date: addDaysYmd(new Date(), 30),
    start_time: '00:00',
    end_time: '23:59',
  });

  const loadCoupons = async () => {
    setLoading(true);
    setError('');
    try {
      const payload = await AdminApi.get('/api/coupons');
      setCoupons(Array.isArray(payload.coupons) ? payload.coupons : []);
    } catch (err) {
      setError(err.message || 'Could not load coupons.');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadCoupons();
  }, []);

  const stats = useMemo(() => {
    let active = 0;
    let redeemed = 0;
    coupons.forEach((c) => {
      if (c.status === 'Active') active += 1;
      redeemed += parseInt(c.redeemed_quantity, 10) || 0;
    });
    return { total: coupons.length, active, inactive: coupons.length - active, redeemed };
  }, [coupons]);

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return coupons.filter((c) => {
      if (typeFilter && c.coupon_type !== typeFilter) return false;
      if (statusFilter && c.status !== statusFilter) return false;
      if (q) {
        const nm = String(c.coupon_name || '').toLowerCase().includes(q);
        const cd = String(c.coupon_code || '').toLowerCase().includes(q);
        if (!nm && !cd) return false;
      }
      return true;
    });
  }, [coupons, typeFilter, statusFilter, search]);

  const openCreateModal = () => {
    const now = new Date();
    setEditingCoupon(null);
    setFormErr('');
    setForm({
      coupon_name: '',
      coupon_code: '',
      coupon_type: 'Discount',
      status: 'Active',
      discount_type: 'fixed',
      discount_value: '',
      min_purchase_amount: '0',
      min_quantity: '1',
      total_quantity: '100',
      start_date: localYmd(now),
      end_date: addDaysYmd(now, 30),
      start_time: '00:00',
      end_time: '23:59',
    });
    setModalOpen(true);
  };

  const openEditModal = (c) => {
    const today = localYmd(new Date());
    setEditingCoupon(c);
    setFormErr('');
    setForm({
      coupon_name: c.coupon_name || '',
      coupon_code: String(c.coupon_code || '').toUpperCase(),
      coupon_type: c.coupon_type || 'Discount',
      status: c.status || 'Active',
      discount_type: c.discount_type || 'fixed',
      discount_value: c.discount_value != null ? String(c.discount_value) : '',
      min_purchase_amount: c.min_purchase_amount != null ? String(c.min_purchase_amount) : '0',
      min_quantity: c.min_quantity != null ? String(c.min_quantity) : '1',
      total_quantity: c.total_quantity != null ? String(c.total_quantity) : '1',
      start_date: c.start_date || today,
      end_date: c.end_date || today,
      start_time: c.start_time ? String(c.start_time).slice(0, 5) : '00:00',
      end_time: c.end_time ? String(c.end_time).slice(0, 5) : '23:59',
    });
    setModalOpen(true);
  };

  const generateCode = () => {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    const clean = (form.coupon_name || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
    const prefix = clean.length >= 2 ? clean : 'COUPON';
    const existing = new Set(coupons.map((c) => String(c.coupon_code || '').toUpperCase()));
    for (let i = 0; i < 20; i += 1) {
      let suffix = '';
      for (let j = 0; j < 4; j += 1) {
        suffix += chars.charAt(Math.floor(Math.random() * chars.length));
      }
      const candidate = `${prefix}-${suffix}`;
      if (!existing.has(candidate)) {
        setForm((p) => ({ ...p, coupon_code: candidate }));
        return;
      }
    }
    setForm((p) => ({ ...p, coupon_code: `${prefix}-${String(Date.now()).slice(-5)}` }));
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const couponName = form.coupon_name.trim();
    const couponCode = form.coupon_code.trim().toUpperCase();
    if (!couponName) return setFormErr('Coupon Name is required.');
    if (!couponCode) return setFormErr('Coupon Code is required.');
    if (!/^[A-Z0-9_-]{2,64}$/.test(couponCode)) {
      return setFormErr('Coupon Code must be 2–64 characters using only letters, numbers, "-" or "_".');
    }

    const discountValue = Number(form.discount_value);
    if (!Number.isFinite(discountValue) || discountValue <= 0) {
      return setFormErr('Discount Value must be greater than 0.');
    }
    if (form.discount_type === 'percentage' && discountValue > 100) {
      return setFormErr('Percentage discount value cannot exceed 100%.');
    }

    const minPurchase = form.min_purchase_amount === '' ? 0 : Number(form.min_purchase_amount);
    if (!Number.isFinite(minPurchase) || minPurchase < 0) {
      return setFormErr('Minimum Purchase Amount must be 0 or greater.');
    }

    const minQuantity = form.min_quantity === '' ? 1 : Number(form.min_quantity);
    if (!Number.isInteger(minQuantity) || minQuantity < 1) {
      return setFormErr('Minimum Quantity must be a whole number of at least 1.');
    }

    const totalQuantity = Number(form.total_quantity);
    if (!Number.isInteger(totalQuantity) || totalQuantity < 1) {
      return setFormErr('Coupon Quantity must be a whole number of at least 1.');
    }
    if (editingCoupon) {
      const redeemedQty = parseInt(editingCoupon.redeemed_quantity, 10) || 0;
      if (totalQuantity < redeemedQty) {
        return setFormErr(`Coupon Quantity (${totalQuantity}) cannot be less than already redeemed (${redeemedQty}).`);
      }
    }

    if (!form.start_date) return setFormErr('Start Date is required.');
    if (!form.end_date) return setFormErr('End Date is required.');
    if (form.end_date < form.start_date) return setFormErr('End Date cannot be earlier than Start Date.');

    const startTime = parseTimeSeconds(form.start_time);
    const endTime = parseTimeSeconds(form.end_time);
    if (!startTime) return setFormErr('Valid Start Time is required.');
    if (!endTime) return setFormErr('Valid End Time is required.');
    if (endTime.seconds <= startTime.seconds) return setFormErr('End Time must be later than Start Time.');

    const payload = {
      coupon_name: couponName,
      coupon_code: couponCode,
      coupon_type: form.coupon_type,
      discount_type: form.discount_type,
      discount_value: Math.round((discountValue + Number.EPSILON) * 100) / 100,
      min_purchase_amount: Math.round((minPurchase + Number.EPSILON) * 100) / 100,
      min_quantity: minQuantity,
      total_quantity: totalQuantity,
      start_date: form.start_date,
      end_date: form.end_date,
      start_time: startTime.hms,
      end_time: endTime.hms,
      status: form.status,
    };

    setSaving(true);
    try {
      const res = editingCoupon
        ? await AdminApi.put(`/api/coupons/${editingCoupon.id}`, payload)
        : await AdminApi.post('/api/coupons', payload);
      setModalOpen(false);
      toast(res.message || (editingCoupon ? 'Coupon updated.' : 'Coupon created.'), 'success');
      await loadCoupons();
    } catch (err) {
      setFormErr(err.message || 'Failed to save coupon.');
    } finally {
      setSaving(false);
    }
  };

  const handleToggleStatus = async (coupon, checked) => {
    const nextStatus = checked ? 'Active' : 'Inactive';
    try {
      const res = await AdminApi.patch(`/api/coupons/${coupon.id}/status`, { status: nextStatus });
      const actualStatus = res.coupon ? res.coupon.status : nextStatus;
      setCoupons((prev) => prev.map((c) => (c.id === coupon.id ? { ...c, status: actualStatus } : c)));
      toast(res.message || `Coupon marked ${actualStatus}.`, 'success');
    } catch (err) {
      toast(err.message || 'Failed to update coupon status.', 'error');
    }
  };

  const handleDelete = async (c) => {
    const ok = await confirm({
      title: 'Delete Coupon?',
      itemName: `${c.coupon_name} · ${c.coupon_code}`,
      message: 'Remove this coupon from your store? Past completed sales will keep their saved coupon snapshot.',
      confirmLabel: 'Delete Coupon',
      danger: true,
    });
    if (!ok) return;
    try {
      const res = await AdminApi.del(`/api/coupons/${c.id}`);
      toast(res.message || 'Coupon deleted.', 'success');
      await loadCoupons();
    } catch (err) {
      toast(err.message || 'Failed to delete coupon.', 'error');
    }
  };

  const today = localYmd(new Date());

  return (
    <div className="cpn-page">
      <header className="cpn-header">
        <div className="cpn-header-left">
          <div className="cpn-header-icon">
            <FiPercent />
          </div>
          <div>
            <h1>Coupon Management</h1>
            <p>Create and manage Discounts, Promo Codes, and Vouchers with GST rules, validity windows, and caps.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreateModal}>
          <FiPlus />
          <span>Create Coupon</span>
        </button>
      </header>

      <section className="cpn-stats-grid">
        <div className="cpn-stat-card">
          <div>
            <p>Total Coupons</p>
            <h2>{stats.total}</h2>
          </div>
          <div className="cpn-stat-icon green">
            <FiTag />
          </div>
        </div>
        <div className="cpn-stat-card">
          <div>
            <p>Active</p>
            <h2 style={{ color: '#15933e' }}>{stats.active}</h2>
          </div>
          <div className="cpn-stat-icon blue">
            <FiZap />
          </div>
        </div>
        <div className="cpn-stat-card">
          <div>
            <p>Inactive</p>
            <h2 style={{ color: '#ed8700' }}>{stats.inactive}</h2>
          </div>
          <div className="cpn-stat-icon orange">
            <FiPauseCircle />
          </div>
        </div>
        <div className="cpn-stat-card">
          <div>
            <p>Total Redeemed</p>
            <h2 style={{ color: '#7c3aed' }}>{stats.redeemed}</h2>
          </div>
          <div className="cpn-stat-icon purple">
            <FiAward />
          </div>
        </div>
      </section>

      <section className="cpn-main-card">
        <div className="cpn-card-header">
          <div className="cpn-card-title">
            <div className="cpn-card-title-icon">
              <FiLayers />
            </div>
            <span>Configured Coupons</span>
          </div>
          <div className="cpn-filters">
            <select
              className="cpn-filter-select"
              value={typeFilter}
              onChange={(e) => setTypeFilter(e.target.value)}
            >
              <option value="">All Types</option>
              <option value="Discount">Discount</option>
              <option value="Promo Code">Promo Code</option>
              <option value="Voucher">Voucher</option>
            </select>
            <select
              className="cpn-filter-select"
              value={statusFilter}
              onChange={(e) => setStatusFilter(e.target.value)}
            >
              <option value="">All Statuses</option>
              <option value="Active">Active</option>
              <option value="Inactive">Inactive</option>
            </select>
            <div className="cpn-search-wrap">
              <FiSearch />
              <input
                type="text"
                className="cpn-search-input"
                placeholder="Search name or code..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        <div className="cpn-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading coupons…</div>
          ) : error ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#dc2626' }}>{error}</div>
          ) : !coupons.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No coupons yet</h4>
              <p>Create Discounts, Promo Codes, or Vouchers for POS cashiers to apply at checkout.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreateModal}>
                <FiPlus /> Create Coupon
              </button>
            </div>
          ) : !filtered.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No matching coupons. Try clearing the search or filter dropdowns.
            </div>
          ) : (
            <table className="cpn-table">
              <thead>
                <tr>
                  <th>Coupon Name</th>
                  <th>Code</th>
                  <th>Type &amp; GST</th>
                  <th>Discount</th>
                  <th>Conditions</th>
                  <th>Usage</th>
                  <th>Validity</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((c) => {
                  const isActive = c.status === 'Active';
                  const totalQty = parseInt(c.total_quantity, 10) || 0;
                  const redeemedQty = parseInt(c.redeemed_quantity, 10) || 0;
                  const remaining = Math.max(0, totalQty - redeemedQty);
                  const minPurchase = Number(c.min_purchase_amount) || 0;
                  const minQty = parseInt(c.min_quantity, 10) || 1;
                  const val = Number(c.discount_value) || 0;
                  const typeCls =
                    c.coupon_type === 'Discount'
                      ? 'cpn-type-discount'
                      : c.coupon_type === 'Promo Code'
                      ? 'cpn-type-promo'
                      : 'cpn-type-voucher';

                  return (
                    <tr key={c.id}>
                      <td>
                        <div style={{ fontWeight: 700, color: '#111827' }}>{c.coupon_name}</div>
                        <div style={{ fontSize: 11.5, color: '#94a3b8' }}>ID #{c.id}</div>
                      </td>
                      <td>
                        <span className="cpn-code">{c.coupon_code}</span>
                      </td>
                      <td>
                        <span className={`cpn-type-badge ${typeCls}`}>{c.coupon_type}</span>
                        <div style={{ fontSize: 11, color: '#64748b', marginTop: 4 }}>
                          {c.coupon_type === 'Discount' ? 'Before GST' : 'After GST'}
                        </div>
                      </td>
                      <td>
                        <div style={{ fontWeight: 700, color: '#111827' }}>
                          {c.discount_type === 'percentage'
                            ? `${Number.isInteger(val) ? val : val.toFixed(2).replace(/\.?0+$/, '')}%`
                            : `₹${val.toFixed(2)}`}
                        </div>
                        <div style={{ fontSize: 11, color: '#64748b' }}>
                          {c.discount_type === 'percentage' ? 'Percentage' : 'Fixed Amount'}
                        </div>
                      </td>
                      <td>
                        <span style={{ fontSize: 12, color: '#64748b' }}>
                          {minPurchase > 0 ? `Min ₹${minPurchase.toFixed(2)}` : 'No min spend'} · Min qty {minQty}
                        </span>
                      </td>
                      <td>
                        <div style={{ fontWeight: 700 }}>
                          {redeemedQty} / {totalQty}
                        </div>
                        <div style={{ fontSize: 11, color: remaining === 0 ? '#dc2626' : '#64748b' }}>
                          {remaining === 0 ? 'Exhausted' : `${remaining} left`}
                        </div>
                      </td>
                      <td>
                        <div style={{ fontSize: 12, fontWeight: 600 }}>
                          {formatDisplayDate(c.start_date)} – {formatDisplayDate(c.end_date)}
                        </div>
                        <div style={{ fontSize: 11, color: '#94a3b8' }}>
                          {formatDisplayTime(c.start_time)} – {formatDisplayTime(c.end_time)}
                        </div>
                        {c.end_date && today > c.end_date ? (
                          <span className="adm-badge adm-badge-red" style={{ marginTop: 4 }}>Expired</span>
                        ) : c.start_date && today < c.start_date ? (
                          <span className="adm-badge adm-badge-amber" style={{ marginTop: 4 }}>Scheduled</span>
                        ) : null}
                      </td>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                          <span className={`adm-badge ${isActive ? 'adm-badge-green' : 'adm-badge-red'}`}>
                            <span className="adm-status-dot" />
                            {c.status}
                          </span>
                          <label className="adm-switch" title={isActive ? 'Deactivate coupon' : 'Activate coupon'}>
                            <input
                              type="checkbox"
                              checked={isActive}
                              onChange={(e) => handleToggleStatus(c, e.target.checked)}
                            />
                            <span className="adm-switch-slider" />
                          </label>
                        </div>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openEditModal(c)}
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
      </section>

      {/* CREATE / EDIT COUPON MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title={editingCoupon ? 'Edit Coupon' : 'Create Coupon'}
        subtitle="Configure coupon code, GST deduction phase, minimum conditions, and validity dates."
        icon={<FiPercent />}
        iconColor="green"
        size="lg"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSave}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingCoupon ? 'Save Changes' : 'Create Coupon'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiTag /> Coupon Identity &amp; Type
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(220px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field">
                <label className="adm-label" htmlFor="cpn-name">
                  <FiTag /> Coupon Name *
                </label>
                <input
                  id="cpn-name"
                  className="adm-input"
                  placeholder="e.g. Diwali Discount"
                  value={form.coupon_name}
                  onChange={(e) => setForm((p) => ({ ...p, coupon_name: e.target.value }))}
                  required
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="cpn-code">
                  <FiHash /> Coupon Code *
                </label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <input
                    id="cpn-code"
                    className="adm-input"
                    style={{ fontFamily: 'monospace', fontWeight: 700, minWidth: 0, flex: 1 }}
                    placeholder="DIWALI-2026"
                    value={form.coupon_code}
                    onChange={(e) =>
                      setForm((p) => ({
                        ...p,
                        coupon_code: e.target.value.toUpperCase().replace(/[^A-Z0-9_-]/g, ''),
                      }))
                    }
                    required
                  />
                  <button type="button" className="adm-btn adm-btn-secondary adm-btn-sm" style={{ flexShrink: 0, height: 38 }} onClick={generateCode}>
                    <FiRefreshCw color="#16a34a" /> Auto
                  </button>
                </div>
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(220px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-type">
                  <FiLayers /> Coupon Type *
                </label>
                <AdminSelect
                  id="cpn-type"
                  value={form.coupon_type}
                  onChange={(val) => setForm((p) => ({ ...p, coupon_type: val }))}
                  options={[
                    { value: 'Discount', label: 'Discount (Before GST)' },
                    { value: 'Promo Code', label: 'Promo Code (After GST)' },
                    { value: 'Voucher', label: 'Voucher (After GST)' },
                  ]}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-status">
                  <FiZap /> Status
                </label>
                <AdminSelect
                  id="cpn-status"
                  value={form.status}
                  onChange={(val) => setForm((p) => ({ ...p, status: val }))}
                  options={[
                    { value: 'Active', label: 'Active' },
                    { value: 'Inactive', label: 'Inactive' },
                  ]}
                />
              </div>
            </div>

            <div className={`cpn-gst-hint ${form.coupon_type === 'Discount' ? '' : 'after-gst'}`} style={{ marginTop: 12 }}>
              <FiInfo style={{ marginTop: 2, flexShrink: 0 }} />
              <span>
                {form.coupon_type === 'Discount' ? (
                  <>
                    <strong>Deduct Before GST:</strong> Coupon amount is deducted from Subtotal first, and GST is
                    calculated on the remaining taxable subtotal.
                  </>
                ) : (
                  <>
                    <strong>Deduct After GST:</strong> GST is calculated on Subtotal first, and this{' '}
                    {form.coupon_type} is deducted from the total including GST.
                  </>
                )}
              </span>
            </div>
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiPercent /> Discount Value &amp; Order Conditions
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(220px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field">
                <label className="adm-label" htmlFor="cpn-disc-type">
                  <FiPercent /> Discount Format
                </label>
                <AdminSelect
                  id="cpn-disc-type"
                  value={form.discount_type}
                  onChange={(val) => setForm((p) => ({ ...p, discount_type: val }))}
                  options={[
                    { value: 'fixed', label: 'Fixed Amount (₹)' },
                    { value: 'percentage', label: 'Percentage (%)' },
                  ]}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="cpn-disc-val">
                  <FiDollarSign />{' '}
                  {form.discount_type === 'percentage' ? 'Discount Percentage (%) *' : 'Discount Value (₹) *'}
                </label>
                <input
                  id="cpn-disc-val"
                  className="adm-input"
                  type="number"
                  step="0.01"
                  min="0.01"
                  max={form.discount_type === 'percentage' ? '100' : undefined}
                  placeholder={form.discount_type === 'percentage' ? '15' : '100.00'}
                  value={form.discount_value}
                  onChange={(e) => setForm((p) => ({ ...p, discount_value: e.target.value }))}
                  required
                />
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(140px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-min-spend">
                  <FiShoppingBag /> Min Purchase (₹)
                </label>
                <input
                  id="cpn-min-spend"
                  className="adm-input"
                  type="number"
                  step="0.01"
                  min="0"
                  value={form.min_purchase_amount}
                  onChange={(e) => setForm((p) => ({ ...p, min_purchase_amount: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-min-qty">
                  <FiLayers /> Min Item Qty
                </label>
                <input
                  id="cpn-min-qty"
                  className="adm-input"
                  type="number"
                  min="1"
                  step="1"
                  value={form.min_quantity}
                  onChange={(e) => setForm((p) => ({ ...p, min_quantity: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-total-qty">
                  <FiHash /> Redemption Limit *
                </label>
                <input
                  id="cpn-total-qty"
                  className="adm-input"
                  type="number"
                  min={editingCoupon ? Math.max(1, parseInt(editingCoupon.redeemed_quantity, 10) || 0) : 1}
                  step="1"
                  value={form.total_quantity}
                  onChange={(e) => setForm((p) => ({ ...p, total_quantity: e.target.value }))}
                />
              </div>
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiCalendar /> Validity Schedule
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(140px, 100%), 1fr))', gap: 12 }}>
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-start-date">
                  <FiCalendar /> Start Date *
                </label>
                <AdminDatePicker
                  id="cpn-start-date"
                  value={form.start_date}
                  selectsStart
                  startDate={form.start_date}
                  endDate={form.end_date}
                  maxDate={form.end_date || undefined}
                  placeholder="Start date"
                  required
                  onChange={(val) => setForm((p) => ({ ...p, start_date: val }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-end-date">
                  <FiCalendar /> End Date *
                </label>
                <AdminDatePicker
                  id="cpn-end-date"
                  value={form.end_date}
                  selectsEnd
                  startDate={form.start_date}
                  endDate={form.end_date}
                  minDate={form.start_date || undefined}
                  placeholder="End date"
                  required
                  onChange={(val) => setForm((p) => ({ ...p, end_date: val }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-start-time">
                  <FiClock /> Start Time *
                </label>
                <input
                  id="cpn-start-time"
                  className="adm-input"
                  type="time"
                  value={form.start_time}
                  onChange={(e) => setForm((p) => ({ ...p, start_time: e.target.value }))}
                  required
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="cpn-end-time">
                  <FiClock /> End Time *
                </label>
                <input
                  id="cpn-end-time"
                  className="adm-input"
                  type="time"
                  value={form.end_time}
                  onChange={(e) => setForm((p) => ({ ...p, end_time: e.target.value }))}
                  required
                />
              </div>
            </div>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
