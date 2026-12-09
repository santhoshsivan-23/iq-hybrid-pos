import React, { useState, useEffect, useCallback, useMemo, useRef } from 'react';
import {
  FiClipboard,
  FiCheckCircle,
  FiClock,
  FiXCircle,
  FiFilter,
  FiEye,
  FiTrash2,
  FiRotateCcw,
  FiTag,
  FiCreditCard,
  FiSliders,
  FiCheckSquare,
  FiFileText,
  FiDollarSign,
  FiPackage,
  FiX,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminDatePicker,
  AdminDrawer,
  AdminModal,
  AdminPagination,
  AdminSelect,
  LocationBadges,
  formatDateTime,
  formatMoney,
  useAdminFeedback,
} from '../adminUi';
import { computeRefundSnapshot, round2 } from '../refundCalculator';
import './SalesPage.css';

const REFUND_REASONS = [
  'Customer Dissatisfaction / Food Quality Issue',
  'Damaged / Spoiled Item',
  'Wrong Item Served',
  'Billing / Cashier Error',
  'Order Cancelled Post-Payment',
  'Other',
];

function StatusPill({ status }) {
  const st = status || 'Pending';
  if (st === 'Completed') return <span className="sales-status-pill completed">COMPLETED</span>;
  if (st === 'Cancelled' || st === 'Canceled') return <span className="sales-status-pill cancelled">CANCELED</span>;
  if (st === 'KitchenIn') return <span className="sales-status-pill kitchenin">KITCHEN IN</span>;
  return <span className="sales-status-pill pending">PENDING</span>;
}

function RefundPill({ refundStatus }) {
  if (!refundStatus || refundStatus === 'No Refund') return null;
  if (refundStatus === 'Partially Refunded') {
    return <span className="sales-status-pill refund-partial">PARTIAL REFUND</span>;
  }
  if (refundStatus === 'Fully Refunded') {
    return <span className="sales-status-pill refund-full">REFUNDED</span>;
  }
  return null;
}

export default function SalesPage() {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion } = useAdminLocation();
  const toastRef = useRef(toast);

  useEffect(() => {
    toastRef.current = toast;
  }, [toast]);

  const [selectedStatus, setSelectedStatus] = useState('All');
  const [startDate, setStartDate] = useState('');
  const [endDate, setEndDate] = useState('');
  const [appliedFilters, setAppliedFilters] = useState({ status: 'All', start: '', end: '' });
  const [page, setPage] = useState(1);
  const pageSize = 20;

  const [stats, setStats] = useState({ all: 0, completed: 0, pending: 0, cancelled: 0 });
  const [orders, setOrders] = useState([]);
  const [totalOrders, setTotalOrders] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [loading, setLoading] = useState(true);

  // Drawer state
  const [drawerOrderId, setDrawerOrderId] = useState(null);
  const [drawerOrder, setDrawerOrder] = useState(null);
  const [drawerLoading, setDrawerLoading] = useState(false);

  // Refund modal state
  const [refundOpen, setRefundOpen] = useState(false);
  const [refundLoading, setRefundLoading] = useState(false);
  const [refundOrder, setRefundOrder] = useState(null);
  const [refundMode, setRefundMode] = useState('Partial');
  const [refundQuantities, setRefundQuantities] = useState({});
  const [refundReason, setRefundReason] = useState(REFUND_REASONS[0]);
  const [refundPaymentMethod, setRefundPaymentMethod] = useState('Cash');
  const [paymentMethods, setPaymentMethods] = useState(['Cash']);
  const [refundNotes, setRefundNotes] = useState('');
  const [refundRestock, setRefundRestock] = useState(true);

  // Confirm refund modal state
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [submittingRefund, setSubmittingRefund] = useState(false);

  const loadStats = useCallback(() => {
    AdminApi.get('/api/orders/stats')
      .then((res) => {
        if (res?.stats) setStats(res.stats);
      })
      .catch(() => {});
  }, []);

  const fetchOrders = useCallback(async (targetPage, filters) => {
    setLoading(true);
    try {
      const parts = [`page=${encodeURIComponent(targetPage)}`, `limit=${pageSize}`];
      if (filters.status && filters.status !== 'All') {
        parts.push(`status=${encodeURIComponent(filters.status)}`);
      }
      if (filters.start) parts.push(`start_date=${encodeURIComponent(filters.start)}`);
      if (filters.end) parts.push(`end_date=${encodeURIComponent(filters.end)}`);

      const res = await AdminApi.get(`/api/orders?${parts.join('&')}`);
      setOrders(res.orders || []);
      const pg = res.pagination || {};
      setTotalOrders(pg.total || 0);
      setTotalPages(pg.totalPages || 1);
      setPage(pg.page || targetPage);
    } catch (err) {
      toastRef.current(err.message || 'Failed to load sales.', 'error');
      setOrders([]);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadStats();
    fetchOrders(1, appliedFilters);
  }, [loadStats, fetchOrders, appliedFilters, locVersion]);

  const getOrderLocOpts = (orderId) => {
    const known =
      drawerOrder && Number(drawerOrder.id) === Number(orderId)
        ? drawerOrder
        : orders.find((o) => Number(o.id) === Number(orderId));
    return known?.location_id ? { locationId: known.location_id } : undefined;
  };

  const handleCardSelect = (st) => {
    setSelectedStatus(st);
    setAppliedFilters((prev) => ({ ...prev, status: st }));
    setPage(1);
  };

  const handleApplyFilter = () => {
    setAppliedFilters({ status: selectedStatus, start: startDate, end: endDate });
    setPage(1);
  };

  const handleClearFilter = () => {
    setSelectedStatus('All');
    setStartDate('');
    setEndDate('');
    setAppliedFilters({ status: 'All', start: '', end: '' });
    setPage(1);
  };

  const openSaleDrawer = async (orderId, locOptsOverride) => {
    setDrawerOrderId(orderId);
    setDrawerOrder(null);
    setDrawerLoading(true);
    try {
      const locOpts = locOptsOverride !== undefined ? locOptsOverride : getOrderLocOpts(orderId);
      const res = await AdminApi.get(`/api/orders/${orderId}`, locOpts);
      if (!res?.order) throw new Error('Order data not found.');
      setDrawerOrder(res.order);
    } catch (err) {
      toast(err.message || 'Failed to load order details.', 'error');
      setDrawerOrderId(null);
    } finally {
      setDrawerLoading(false);
    }
  };

  const handleDeleteSale = async (orderId, orderNum) => {
    const displayNum = orderNum || `ORD-${orderId}`;
    const ok = await confirm({
      title: 'Delete Sale Record',
      message: `Are you sure you want to permanently delete sale #${displayNum}? This will remove the order and all associated items, coupons, and refund records. This cannot be undone.`,
      danger: true,
      confirmLabel: 'Delete Sale',
    });
    if (!ok) return;

    try {
      await AdminApi.del(`/api/orders/${orderId}`, getOrderLocOpts(orderId));
      toast(`Sale #${displayNum} deleted.`);
      if (drawerOrderId === orderId) {
        setDrawerOrderId(null);
        setDrawerOrder(null);
      }
      loadStats();
      fetchOrders(page, appliedFilters);
    } catch (err) {
      toast(err.message || 'Failed to delete sale.', 'error');
    }
  };

  const openRefundModal = async (orderId) => {
    setRefundOpen(true);
    setRefundLoading(true);
    setRefundOrder(null);
    setRefundMode('Partial');
    setRefundQuantities({});
    setRefundReason(REFUND_REASONS[0]);
    setRefundNotes('');
    setRefundRestock(true);

    try {
      const locOpts = getOrderLocOpts(orderId);
      const [orderRes, pmRes] = await Promise.all([
        AdminApi.get(`/api/orders/${orderId}/refundable`, locOpts),
        AdminApi.get('/api/payment-methods?enabled_only=true&channel=pos', locOpts).catch(() => null),
      ]);

      if (!orderRes?.order) throw new Error(orderRes?.message || 'Order not found.');
      const ord = orderRes.order;
      setRefundOrder(ord);

      const initialQty = {};
      (ord.items || []).forEach((it) => {
        initialQty[it.id] = 0;
      });
      setRefundQuantities(initialQty);

      const rawMethods = Array.isArray(pmRes)
        ? pmRes
        : pmRes?.payment_methods || pmRes?.data || [];
      const names = rawMethods
        .map((r) => (r?.name ? String(r.name).trim() : ''))
        .filter(Boolean);
      const finalMethods = names.length > 0 ? names : ['Cash'];
      setPaymentMethods(finalMethods);

      const origPm = String(ord.payment_method || '').trim().toLowerCase();
      const matched = finalMethods.find((m) => m.toLowerCase() === origPm);
      setRefundPaymentMethod(matched || finalMethods[0]);
    } catch (err) {
      toast(err.message || 'Failed to load refundable items.', 'error');
      setRefundOpen(false);
    } finally {
      setRefundLoading(false);
    }
  };

  const switchRefundMode = (mode) => {
    setRefundMode(mode);
    if (!refundOrder) return;
    const next = {};
    (refundOrder.items || []).forEach((it) => {
      next[it.id] = mode === 'Full' ? parseInt(it.remaining_quantity, 10) || 0 : 0;
    });
    setRefundQuantities(next);
  };

  const updateItemQty = (itemId, delta, maxRem) => {
    setRefundQuantities((prev) => {
      const cur = prev[itemId] || 0;
      const next = Math.max(0, Math.min(maxRem, cur + delta));
      return { ...prev, [itemId]: next };
    });
  };

  const refundCalc = useMemo(() => {
    if (!refundOrder) return null;
    const items = refundOrder.items || [];
    let curSub = 0;
    let totalUnits = 0;
    let allFinished = items.length > 0;
    const selectedList = [];

    items.forEach((it) => {
      const q = refundQuantities[it.id] || 0;
      totalUnits += q;
      curSub += q * (parseFloat(it.price) || 0);
      if (q > 0) selectedList.push({ order_item_id: it.id, refund_qty: q, item: it });
      const origQty = parseInt(it.quantity, 10) || 0;
      const prevRef = parseInt(it.refunded_quantity, 10) || 0;
      if (prevRef + q < origQty) allFinished = false;
    });

    curSub = round2(curSub);
    const snap = computeRefundSnapshot(refundOrder, curSub, allFinished, selectedList);
    return { snap, totalUnits, selectedList };
  }, [refundOrder, refundQuantities]);

  const handleOpenConfirmRefund = () => {
    if (!refundCalc || refundCalc.totalUnits <= 0) {
      toast('Please select at least 1 item to refund.', 'error');
      return;
    }
    if (refundReason === 'Other' && !refundNotes.trim()) {
      toast('Please enter notes explaining the refund reason.', 'error');
      return;
    }
    setConfirmOpen(true);
  };

  const handleExecuteRefund = async () => {
    if (!refundOrder || !refundCalc || submittingRefund) return;
    setSubmittingRefund(true);
    try {
      const payload = {
        refund_type: refundMode,
        refund_reason: refundReason,
        refund_payment_method: refundPaymentMethod,
        notes: refundNotes.trim() || null,
        items: refundCalc.selectedList.map((s) => ({
          order_item_id: s.order_item_id,
          refund_quantity: s.refund_qty,
        })),
        restock: refundRestock,
      };
      const refundLocOpts = refundOrder.location_id
        ? { locationId: refundOrder.location_id }
        : undefined;
      const res = await AdminApi.post(`/api/orders/${refundOrder.id}/refund`, payload, refundLocOpts);
      const refNum = res?.refund?.refund_number || 'Completed';
      toast(`Refund ${refNum} processed successfully.`);
      setConfirmOpen(false);
      setRefundOpen(false);
      openSaleDrawer(refundOrder.id, refundLocOpts);
      loadStats();
      fetchOrders(page, appliedFilters);
    } catch (err) {
      toast(err.message || 'Refund failed.', 'error');
    } finally {
      setSubmittingRefund(false);
    }
  };

  return (
    <div className="sales-page">
      <div className="sales-page-header">
        <div className="sales-header-left">
          <div className="sales-header-icon">
            <FiDollarSign />
          </div>
          <div>
            <h1>Sales Management</h1>
            <p>
              Review real-time sales transactions, filter orders by date or status, view detailed receipts,
              and manage records.
            </p>
          </div>
        </div>
      </div>

      {/* 4 Summary Cards */}
      <div className="sales-stats-container">
        <div
          className={`sales-stat-card ${selectedStatus === 'All' ? 'active' : ''}`}
          onClick={() => handleCardSelect('All')}
        >
          <div className="sales-stat-icon blue-bg">
            <FiClipboard />
          </div>
          <div className="sales-stat-info">
            <p>All Orders</p>
            <h2>{(stats.all || 0).toLocaleString()}</h2>
          </div>
        </div>

        <div
          className={`sales-stat-card ${selectedStatus === 'Completed' ? 'active' : ''}`}
          onClick={() => handleCardSelect('Completed')}
        >
          <div className="sales-stat-icon green-bg">
            <FiCheckCircle />
          </div>
          <div className="sales-stat-info">
            <p>Completed</p>
            <h2 className="green-text">{(stats.completed || 0).toLocaleString()}</h2>
          </div>
        </div>

        <div
          className={`sales-stat-card ${selectedStatus === 'Pending' ? 'active' : ''}`}
          onClick={() => handleCardSelect('Pending')}
        >
          <div className="sales-stat-icon purple-bg">
            <FiClock />
          </div>
          <div className="sales-stat-info">
            <p>Pending</p>
            <h2 className="blue-text">{(stats.pending || 0).toLocaleString()}</h2>
          </div>
        </div>

        <div
          className={`sales-stat-card ${selectedStatus === 'Canceled' ? 'active' : ''}`}
          onClick={() => handleCardSelect('Canceled')}
        >
          <div className="sales-stat-icon red-bg">
            <FiXCircle />
          </div>
          <div className="sales-stat-info">
            <p>Canceled</p>
            <h2 className="red-text">{(stats.cancelled || 0).toLocaleString()}</h2>
          </div>
        </div>
      </div>

      {/* Filter Section */}
      <div className="sales-filter-section">
        <div className="sales-filter-title">
          <span className="sales-filter-title-icon">
            <FiFilter />
          </span>
          Filter by Date &amp; Status
        </div>
        <div className="sales-filter-controls">
          <div className="sales-filter-group">
            <label htmlFor="sales-filter-status">Status</label>
            <select
              id="sales-filter-status"
              value={selectedStatus}
              onChange={(e) => setSelectedStatus(e.target.value)}
            >
              <option value="All">All Statuses</option>
              <option value="Completed">Completed</option>
              <option value="Pending">Pending</option>
              <option value="Canceled">Canceled</option>
            </select>
          </div>

          <div className="sales-filter-group" style={{ minWidth: 165 }}>
            <label htmlFor="sales-filter-start">Start Date</label>
            <AdminDatePicker
              id="sales-filter-start"
              size="sm"
              value={startDate}
              onChange={setStartDate}
              selectsStart
              startDate={startDate}
              endDate={endDate}
              maxDate={endDate || undefined}
              placeholder="Start date"
              isClearable
            />
          </div>

          <div className="sales-filter-group" style={{ minWidth: 165 }}>
            <label htmlFor="sales-filter-end">End Date</label>
            <AdminDatePicker
              id="sales-filter-end"
              size="sm"
              value={endDate}
              onChange={setEndDate}
              selectsEnd
              startDate={startDate}
              endDate={endDate}
              minDate={startDate || undefined}
              placeholder="End date"
              isClearable
            />
          </div>

          <button
            type="button"
            className="sales-filter-btn sales-apply-btn"
            onClick={handleApplyFilter}
          >
            Apply Filter
          </button>
          <button
            type="button"
            className="sales-filter-btn sales-clear-btn"
            onClick={handleClearFilter}
          >
            Clear Filter
          </button>
        </div>
      </div>

      {/* Sales History Table */}
      <div className="sales-history-card">
        <div className="sales-history-header">
          <h2>Sales History</h2>
          <span className="sales-total-tag">{totalOrders.toLocaleString()} total sales</span>
        </div>

        <div className="sales-table-wrap">
          <table className="sales-table">
            <thead>
              <tr>
                <th>Order ID</th>
                <th>Date &amp; Time</th>
                <th>Table / Customer</th>
                <th>Type</th>
                <th>Coupon / Discount</th>
                <th>Status</th>
                <th style={{ textAlign: 'right' }}>Total Amount</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={8} className="sales-empty-cell">
                    Loading sales records…
                  </td>
                </tr>
              ) : orders.length === 0 ? (
                <tr>
                  <td colSpan={8} className="sales-empty-cell">
                    No sales records found matching the current filters.
                  </td>
                </tr>
              ) : (
                orders.map((ord) => {
                  const orderNum = ord.order_number || `ORD-${ord.id}`;
                  const orderType = ord.order_type || 'QuickSale';
                  const refundStatus = ord.refund_status || 'No Refund';
                  const grandTotal = parseFloat(ord.grand_total) || 0;
                  const totalRefunded = parseFloat(ord.total_refunded_amount) || 0;
                  const normalDiscount = parseFloat(ord.discount_amount) || 0;
                  const couponDiscount = parseFloat(ord.coupon_discount_amount) || 0;

                  let tableCustomer = 'Quick Sale';
                  if (orderType === 'DineIn') {
                    tableCustomer = ord.table_name || 'Dine-In';
                    if (ord.floor_name) tableCustomer += ` (${ord.floor_name})`;
                  } else if (ord.customer_name) {
                    tableCustomer = ord.customer_name;
                  }

                  const ordCoupons =
                    Array.isArray(ord.applied_coupons) && ord.applied_coupons.length > 0
                      ? ord.applied_coupons
                      : Array.isArray(ord.coupon_details_list) && ord.coupon_details_list.length > 0
                        ? ord.coupon_details_list
                        : [];

                  return (
                    <tr key={ord.id}>
                      <td>
                        <button
                          type="button"
                          className="sales-order-link"
                          onClick={() => openSaleDrawer(ord.id)}
                        >
                          #{orderNum}
                        </button>
                        {(ord.location_name || ord.location_id) ? (
                          <div style={{ marginTop: 3 }}>
                            <LocationBadges item={ord} maxVisible={1} />
                          </div>
                        ) : null}
                      </td>
                      <td style={{ color: '#64748b', fontSize: '13px' }}>
                        {formatDateTime(ord.created_at)}
                      </td>
                      <td style={{ fontWeight: 600, color: '#111827' }}>{tableCustomer}</td>
                      <td>
                        <span className="sales-type-badge">
                          {orderType === 'DineIn' ? 'DINE-IN' : 'TAKEAWAY'}
                        </span>
                      </td>
                      <td>
                        {ordCoupons.length > 0 ? (
                          <div>
                            <div className="sales-coupon-code">
                              <FiTag />
                              {ordCoupons
                                .map((c) => {
                                  const n = c.coupon_name || c.coupon_code || 'Coupon';
                                  const q = parseInt(c.quantity, 10) || 1;
                                  return q > 1 ? `${n} ×${q}` : n;
                                })
                                .join(', ')}
                            </div>
                            <div className="sales-discount-sub">- {formatMoney(couponDiscount)}</div>
                          </div>
                        ) : ord.applied_coupon_code ? (
                          <div>
                            <div className="sales-coupon-code">
                              <FiTag /> {ord.applied_coupon_code}
                            </div>
                            <div className="sales-discount-sub">- {formatMoney(couponDiscount)}</div>
                          </div>
                        ) : normalDiscount > 0 ? (
                          <span style={{ color: '#dc2626', fontWeight: 600 }}>
                            - {formatMoney(normalDiscount)}
                          </span>
                        ) : (
                          <span style={{ color: '#94a3b8' }}>—</span>
                        )}
                      </td>
                      <td>
                        <div className="sales-status-list">
                          <StatusPill status={ord.order_status} />
                          <RefundPill refundStatus={refundStatus} />
                        </div>
                      </td>
                      <td>
                        <div
                          className={`sales-amount ${
                            refundStatus === 'Fully Refunded' ? 'strikethrough' : ''
                          }`}
                        >
                          {formatMoney(grandTotal)}
                        </div>
                        {totalRefunded > 0 && (
                          <div className="sales-refund-sub">Ref: - {formatMoney(totalRefunded)}</div>
                        )}
                      </td>
                      <td style={{ textAlign: 'right' }}>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn view"
                            onClick={() => openSaleDrawer(ord.id)}
                          >
                            <FiEye /> View
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDeleteSale(ord.id, orderNum)}
                          >
                            <FiTrash2 /> Delete
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={totalOrders}
          pageSize={pageSize}
          itemLabel="orders"
          onPageChange={(p) => fetchOrders(p, appliedFilters)}
        />
      </div>

      {/* Sale Detail Slide-Over Drawer */}
      <AdminDrawer
        open={Boolean(drawerOrderId)}
        onClose={() => {
          setDrawerOrderId(null);
          setDrawerOrder(null);
        }}
        icon={<FiFileText />}
        title={
          drawerOrder
            ? `Order #${drawerOrder.order_number || `ORD-${drawerOrder.id}`}`
            : 'Order Details'
        }
        subtitle={drawerOrder ? formatDateTime(drawerOrder.created_at) : 'Loading…'}
        headerExtra={
          drawerOrder?.order_status === 'Completed' && (
            <button
              type="button"
              className="am-btn am-btn-warning"
              style={{ height: 30, padding: '0 11px', fontSize: 12 }}
              disabled={drawerOrder.refund_status === 'Fully Refunded'}
              onClick={() => openRefundModal(drawerOrder.id)}
            >
              <FiRotateCcw />
              {drawerOrder.refund_status === 'Fully Refunded' ? 'Fully Refunded' : 'Refund'}
            </button>
          )
        }
        footer={
          <>
            <button
              type="button"
              className="am-btn am-btn-secondary"
              onClick={() => {
                setDrawerOrderId(null);
                setDrawerOrder(null);
              }}
            >
              Close
            </button>
            <button
              type="button"
              className="am-btn am-btn-danger"
              disabled={!drawerOrder}
              onClick={() =>
                drawerOrder && handleDeleteSale(drawerOrder.id, drawerOrder.order_number)
              }
            >
              <FiTrash2 /> Delete Sale
            </button>
          </>
        }
      >
        {drawerLoading || !drawerOrder ? (
          <div style={{ textAlign: 'center', padding: '40px 10px', color: '#64748b' }}>
            Loading sale details…
          </div>
        ) : (
          <SaleDrawerContent order={drawerOrder} />
        )}
      </AdminDrawer>

      {/* Process Refund Modal */}
      <AdminModal
        open={refundOpen}
        onClose={() => setRefundOpen(false)}
        size="lg"
        icon={<FiRotateCcw />}
        iconColor="green"
        title={
          refundOrder
            ? `Process Refund — #${refundOrder.order_number || `ORD-${refundOrder.id}`}`
            : 'Process Refund'
        }
        subtitle={
          refundOrder
            ? `Original: ${formatMoney(refundOrder.grand_total)} · Already Refunded: ${formatMoney(
                refundOrder.total_refunded_amount
              )} · Remaining: ${formatMoney(
                Math.max(
                  0,
                  (parseFloat(refundOrder.grand_total) || 0) -
                    (parseFloat(refundOrder.total_refunded_amount) || 0)
                )
              )}`
            : 'Loading refundable order details…'
        }
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => setRefundOpen(false)}
            >
              <FiX />
              <span>Cancel</span>
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-primary"
              disabled={!refundCalc || refundCalc.totalUnits <= 0}
              onClick={handleOpenConfirmRefund}
            >
              <FiRotateCcw />
              <span>
                Process Refund ({formatMoney(refundCalc ? refundCalc.snap.currentReduction.finalTotal : 0)})
              </span>
            </button>
          </>
        }
      >
        {refundLoading || !refundOrder ? (
          <div style={{ textAlign: 'center', padding: '36px 10px', color: '#6b7280' }}>
            Loading refundable items…
          </div>
        ) : (
          <>
            <div className="adm-modal-section">
              <div className="adm-modal-section-title">
                <FiSliders /> Refund Scope &amp; Items
              </div>

              <div className="refund-mode-group">
                <button
                  type="button"
                  className={`refund-mode-btn ${refundMode === 'Partial' ? 'active' : ''}`}
                  onClick={() => switchRefundMode('Partial')}
                >
                  <span className="refund-mode-icon">
                    <FiSliders />
                  </span>
                  <div>
                    <span className="refund-mode-title">Partial Refund</span>
                    <span className="refund-mode-desc">Select specific products or quantities</span>
                  </div>
                </button>

                <button
                  type="button"
                  className={`refund-mode-btn ${refundMode === 'Full' ? 'active' : ''}`}
                  onClick={() => switchRefundMode('Full')}
                >
                  <span className="refund-mode-icon">
                    <FiCheckSquare />
                  </span>
                  <div>
                    <span className="refund-mode-title">Full Refund</span>
                    <span className="refund-mode-desc">Refund all remaining products</span>
                  </div>
                </button>
              </div>

              <div className="refund-table-wrap" style={{ marginBottom: 0 }}>
                <table className="refund-table">
                  <thead>
                    <tr>
                      <th>Item Name</th>
                      <th style={{ textAlign: 'right' }}>Unit Price</th>
                      <th style={{ textAlign: 'center' }}>Orig / Prev</th>
                      <th style={{ textAlign: 'center' }}>Available</th>
                      <th style={{ textAlign: 'center' }}>Refund Qty</th>
                    </tr>
                  </thead>
                  <tbody>
                    {(refundOrder.items || []).map((it) => {
                      const remQty = parseInt(it.remaining_quantity, 10) || 0;
                      const selQty = refundQuantities[it.id] || 0;
                      const mainName = (it.product_name || 'Product').split('\n')[0];
                      return (
                        <tr key={it.id}>
                          <td style={{ fontWeight: 700, color: '#111827' }}>{mainName}</td>
                          <td style={{ textAlign: 'right', fontWeight: 600, color: '#111827' }}>
                            {formatMoney(it.price)}
                          </td>
                          <td style={{ textAlign: 'center', color: '#6b7280' }}>
                            {it.quantity} / {it.refunded_quantity || 0}
                          </td>
                          <td
                            style={{
                              textAlign: 'center',
                              fontWeight: 700,
                              color: remQty > 0 ? '#16a34a' : '#9ca3af',
                            }}
                          >
                            {remQty}
                          </td>
                          <td style={{ textAlign: 'center' }}>
                            {remQty <= 0 ? (
                              <span className="adm-badge adm-badge-gray">Refunded</span>
                            ) : (
                              <div className="refund-stepper">
                                <button
                                  type="button"
                                  className="stepper-btn"
                                  disabled={refundMode === 'Full' || selQty <= 0}
                                  onClick={() => updateItemQty(it.id, -1, remQty)}
                                >
                                  −
                                </button>
                                <span className={`stepper-val ${selQty > 0 ? 'active-qty' : ''}`}>
                                  {selQty}
                                </span>
                                <button
                                  type="button"
                                  className="stepper-btn"
                                  disabled={refundMode === 'Full' || selQty >= remQty}
                                  onClick={() => updateItemQty(it.id, 1, remQty)}
                                >
                                  +
                                </button>
                              </div>
                            )}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </div>

            <div className="adm-modal-section">
              <div className="adm-modal-section-title">
                <FiCreditCard /> Reason, Return Method &amp; Inventory
              </div>

              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(220px, 100%), 1fr))', gap: 12 }}>
                <div className="adm-field">
                  <label className="adm-label" htmlFor="refund-reason-select">
                    <FiTag /> Refund Reason *
                  </label>
                  <AdminSelect
                    id="refund-reason-select"
                    value={refundReason}
                    onChange={setRefundReason}
                    options={REFUND_REASONS.map((r) => ({ value: r, label: r }))}
                  />
                </div>

                <div className="adm-field">
                  <label className="adm-label" htmlFor="refund-method-select">
                    <FiCreditCard /> Return Method *
                  </label>
                  <AdminSelect
                    id="refund-method-select"
                    value={refundPaymentMethod}
                    onChange={setRefundPaymentMethod}
                    options={paymentMethods.map((m) => ({ value: m, label: m }))}
                  />
                </div>
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="refund-notes-input">
                  <FiFileText /> Staff Notes / Remarks ({refundReason === 'Other' ? 'Required' : 'Optional'})
                </label>
                <textarea
                  id="refund-notes-input"
                  className="adm-textarea"
                  rows={2}
                  value={refundNotes}
                  onChange={(e) => setRefundNotes(e.target.value)}
                  placeholder="e.g. Customer reported item was overcooked..."
                />
              </div>

              <div className={`refund-restock-box ${refundRestock ? 'checked' : ''}`}>
                <AdminCheckbox
                  checked={refundRestock}
                  onChange={setRefundRestock}
                  label="Restock refunded items to inventory"
                  description="Adds refunded item quantities back into tracked product stock."
                  style={{ width: '100%' }}
                />
              </div>
            </div>

            {refundCalc && <RefundBreakdownTable snap={refundCalc.snap} order={refundOrder} />}
          </>
        )}
      </AdminModal>

      {/* Confirm Refund Modal */}
      <AdminModal
        open={confirmOpen}
        onClose={() => setConfirmOpen(false)}
        zIndex={2200}
        icon={<FiCheckCircle />}
        iconColor="green"
        title="Confirm Refund"
        subtitle={
          refundOrder
            ? `Order #${refundOrder.order_number || `ORD-${refundOrder.id}`} · ${
                refundMode === 'Full' ? 'Full Refund' : 'Partial Refund'
              }`
            : ''
        }
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => setConfirmOpen(false)}
            >
              <FiX />
              <span>Back / Cancel</span>
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-primary"
              disabled={submittingRefund}
              onClick={handleExecuteRefund}
            >
              <FiCheckCircle />
              <span>{submittingRefund ? 'Processing…' : 'Confirm Refund'}</span>
            </button>
          </>
        }
      >
        {refundCalc && (
          <>
            <div className="confirm-highlight-card">
              <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                <div className="confirm-highlight-icon">
                  <FiDollarSign />
                </div>
                <div>
                  <div className="lbl">TOTAL REFUND AMOUNT</div>
                  <div className="sub">
                    {refundCalc.totalUnits} unit(s) across {refundCalc.selectedList.length} item(s)
                  </div>
                </div>
              </div>
              <div className="amount">
                {formatMoney(refundCalc.snap.currentReduction.finalTotal)}
              </div>
            </div>

            <div className="confirm-details-card">
              <div className="confirm-detail-row">
                <span className="confirm-detail-key">
                  <FiCreditCard /> Return Method
                </span>
                <span className="adm-badge adm-badge-green">
                  <span className="adm-status-dot" />
                  {refundPaymentMethod}
                </span>
              </div>
              <div className="confirm-detail-row">
                <span className="confirm-detail-key">
                  <FiTag /> Refund Reason
                </span>
                <span style={{ fontWeight: 600, fontSize: 12.8, color: '#111827', textAlign: 'right' }}>
                  {refundReason}
                </span>
              </div>
              <div className="confirm-detail-row">
                <span className="confirm-detail-key">
                  <FiPackage /> Inventory Restock
                </span>
                <span className={`adm-badge ${refundRestock ? 'adm-badge-green' : 'adm-badge-gray'}`}>
                  <span className="adm-status-dot" />
                  {refundRestock ? 'Restock Items' : 'No Restock'}
                </span>
              </div>
              <div className="confirm-detail-row" style={{ borderBottom: 'none', paddingBottom: 0 }}>
                <span className="confirm-detail-key">
                  <FiDollarSign /> Remaining Order Total
                </span>
                <span style={{ fontWeight: 800, fontSize: 14, color: '#111827' }}>
                  {formatMoney(refundCalc.snap.newRemaining.payableAmount)}
                </span>
              </div>
            </div>
          </>
        )}
      </AdminModal>
    </div>
  );
}

function SaleDrawerContent({ order }) {
  const orderType = order.order_type || 'QuickSale';
  let locationDesc = 'Quick Sale · Takeaway';
  if (orderType === 'DineIn') {
    locationDesc = 'Dine-In';
    if (order.floor_name) locationDesc += ` · ${order.floor_name}`;
    if (order.table_name) locationDesc += ` · ${order.table_name}`;
  }

  const items = order.items || [];
  const refunds = order.refunds || [];
  const subtotal = parseFloat(order.subtotal) || 0;
  const normalDiscount = parseFloat(order.discount_amount) || 0;
  const couponDiscount = parseFloat(order.coupon_discount_amount) || 0;
  const taxAmount = parseFloat(order.tax_amount) || 0;
  const taxPct = parseFloat(order.tax_percentage) || 0;
  const roundOff = parseFloat(order.round_off_amount) || 0;
  const grandTotal = parseFloat(order.grand_total) || 0;
  const totalRefunded = parseFloat(order.total_refunded_amount) || 0;
  const netTotal = Math.max(0, grandTotal - totalRefunded);

  const origTaxBk =
    Array.isArray(order.original_tax_breakdown) && order.original_tax_breakdown.length > 0
      ? order.original_tax_breakdown
      : Array.isArray(order.tax_breakdown)
        ? order.tax_breakdown
        : [];
  const hasDetailedTax =
    origTaxBk.length > 0 && (origTaxBk.length > 1 || origTaxBk.some((t) => !t.is_default));

  const coupons =
    Array.isArray(order.applied_coupons) && order.applied_coupons.length > 0
      ? order.applied_coupons
      : Array.isArray(order.coupon_details_list) && order.coupon_details_list.length > 0
        ? order.coupon_details_list
        : [];

  return (
    <>
      <div className="drawer-meta-box">
        <div className="drawer-meta-row">
          <div style={{ display: 'flex', gap: 6 }}>
            <StatusPill status={order.order_status} />
            <RefundPill refundStatus={order.refund_status} />
          </div>
          <span style={{ fontSize: 12, color: '#64748b', fontWeight: 600 }}>
            {formatDateTime(order.created_at)}
          </span>
        </div>
        <div className="drawer-meta-row">
          <span style={{ fontWeight: 600, color: '#111827' }}>{locationDesc}</span>
          <span className="sales-status-pill completed">
            <FiCreditCard style={{ verticalAlign: 'middle', marginRight: 4 }} />
            {order.payment_method || '—'}
          </span>
        </div>
        <div className="drawer-meta-row" style={{ fontSize: 12, color: '#64748b' }}>
          <span>
            Billed by: <strong>{order.username || 'System'}</strong>
            {order.terminal_name ? ` (${order.terminal_name})` : ''}
          </span>
          {order.customer_name && (
            <span>
              Customer: <strong>{order.customer_name}</strong>
            </span>
          )}
        </div>
      </div>

      <div className="drawer-section-title">Items ({items.length})</div>
      <div className="drawer-items-wrap">
        {items.length === 0 ? (
          <div style={{ padding: 14, textAlign: 'center', color: '#94a3b8' }}>
            No item details available.
          </div>
        ) : (
          items.map((it) => {
            const lines = (it.product_name || 'Product').split('\n');
            const refQty = parseInt(it.refunded_quantity, 10) || 0;
            return (
              <div key={it.id} className="drawer-item-row">
                <div>
                  <div className={`drawer-item-name ${refQty > 0 ? 'refunded' : ''}`}>
                    {lines[0]}
                    {refQty > 0 && (
                      <span style={{ fontSize: 11, color: '#b45309', marginLeft: 6 }}>
                        (Refunded x{refQty})
                      </span>
                    )}
                  </div>
                  {lines.length > 1 && (
                    <div className="drawer-item-sub">{lines.slice(1).join(' • ')}</div>
                  )}
                </div>
                <div className="drawer-item-math">
                  <div className="drawer-item-qty">x{it.quantity || 1}</div>
                  <div className="drawer-item-total">{formatMoney(it.total)}</div>
                </div>
              </div>
            );
          })
        )}
      </div>

      {coupons.map((c, idx) => (
        <div key={idx} className="drawer-coupon-box">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            {c.coupon_code && <span className="drawer-coupon-code">{c.coupon_code}</span>}
            <div>
              <div style={{ fontWeight: 700, color: '#166534', fontSize: 13 }}>
                {c.coupon_name || 'Coupon Discount'}
              </div>
              <div style={{ fontSize: 11, color: '#15803d' }}>
                {c.deduction_mode === 'after_gst' ? 'Applied After GST' : 'Applied Before GST'}
              </div>
            </div>
          </div>
          <div style={{ fontWeight: 800, color: '#166534' }}>
            - {formatMoney(c.actual_discount_amount)}
          </div>
        </div>
      ))}

      <div className="drawer-breakdown-card">
        <div className="breakdown-row">
          <span>Subtotal</span>
          <span className="val">{formatMoney(subtotal)}</span>
        </div>
        {normalDiscount > 0 && (
          <div className="breakdown-row discount-row">
            <span>Discount</span>
            <span className="val">- {formatMoney(normalDiscount)}</span>
          </div>
        )}
        {couponDiscount > 0 && (
          <div className="breakdown-row" style={{ color: '#166534' }}>
            <span>Coupon Discount</span>
            <span className="val" style={{ color: '#166534' }}>
              - {formatMoney(couponDiscount)}
            </span>
          </div>
        )}
        {hasDetailedTax
          ? origTaxBk.map((t, i) => (
              <div key={i} className="breakdown-row">
                <span>
                  {t.name || 'Tax'}
                  {Number(t.percentage) > 0 ? ` (${parseFloat(Number(t.percentage).toFixed(4))}%)` : ''}
                </span>
                <span className="val">+ {formatMoney(t.tax_amount)}</span>
              </div>
            ))
          : taxAmount > 0 && (
              <div className="breakdown-row">
                <span>{taxPct > 0 ? `Tax / GST (${taxPct}%)` : 'Tax / GST'}</span>
                <span className="val">+ {formatMoney(taxAmount)}</span>
              </div>
            )}
        {roundOff !== 0 && (
          <div className="breakdown-row">
            <span>Round Off</span>
            <span className="val">
              {roundOff > 0 ? '+ ' : '- '}
              {formatMoney(Math.abs(roundOff))}
            </span>
          </div>
        )}
        <div className="breakdown-row grand-total-row">
          <span>Grand Total</span>
          <span className="val">{formatMoney(grandTotal)}</span>
        </div>
        {totalRefunded > 0 && (
          <>
            <div className="breakdown-row refunded-row">
              <span>Refunded Amount</span>
              <span className="val">- {formatMoney(totalRefunded)}</span>
            </div>
            <div className="breakdown-row net-total-row">
              <span>Net Amount</span>
              <span className="val">{formatMoney(netTotal)}</span>
            </div>
          </>
        )}

        {order.remaining_summary && totalRefunded > 0 && (
          <div className="remaining-summary-box">
            <div className="title">Remaining Order Summary After Refund</div>
            <div className="breakdown-row">
              <span>Rem. Subtotal</span>
              <span className="val">{formatMoney(order.remaining_summary.subtotal)}</span>
            </div>
            <div className="breakdown-row" style={{ fontWeight: 700, color: '#166534' }}>
              <span>Rem. Final Total</span>
              <span className="val" style={{ color: '#166534' }}>
                {formatMoney(
                  order.remaining_summary.payable_amount ?? order.remaining_summary.final_total
                )}
              </span>
            </div>
          </div>
        )}
      </div>

      {refunds.length > 0 && (
        <>
          <div className="drawer-section-title">Refund Transactions ({refunds.length})</div>
          {refunds.map((rf) => (
            <div key={rf.id || rf.refund_number} className="drawer-refund-item">
              <div className="drawer-refund-item-head">
                <span>{rf.refund_number || 'REF'}</span>
                <span style={{ color: '#b45309' }}>- {formatMoney(rf.refund_total_amount)}</span>
              </div>
              <div style={{ marginBottom: 3 }}>Reason: {rf.refund_reason || 'Customer refund'}</div>
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  flexWrap: 'wrap',
                  gap: 6,
                  fontSize: 11.5,
                  color: '#64748b',
                }}
              >
                <span>Method: {rf.refund_payment_method || 'Cash'}</span>
                <span>{formatDateTime(rf.created_at)}</span>
              </div>
            </div>
          ))}
        </>
      )}
    </>
  );
}

function RefundBreakdownTable({ snap, order }) {
  const orig = snap.original;
  const red = snap.currentReduction;
  const rem = snap.newRemaining;
  const prevRef = snap.alreadyRefunded;
  const hasDiscount = (orig.discountAmount || 0) > 0;
  const hasCoupon = (orig.couponAmount || 0) > 0;

  return (
    <div className="refund-summary-card">
      {prevRef.subtotal > 0 && (
        <div className="prior-refunds-alert">
          Prior Refunds Applied: {formatMoney(prevRef.subtotal)} subtotal (
          {formatMoney(prevRef.finalTotal)} refunded) · Remaining before selection:{' '}
          {formatMoney(snap.previousRemaining.finalTotal)}
        </div>
      )}
      <div className="summary-grid-header">
        <div>DESCRIPTION</div>
        <div className="col-orig">ORIGINAL</div>
        <div className="col-red">REDUCTION</div>
        <div className="col-rem">REMAINING</div>
      </div>
      <div className="summary-grid-row">
        <div>Subtotal</div>
        <div className="col-orig">{formatMoney(orig.subtotal)}</div>
        <div className="col-red">{red.subtotal > 0 ? `- ${formatMoney(red.subtotal)}` : formatMoney(0)}</div>
        <div className="col-rem">{formatMoney(rem.subtotal)}</div>
      </div>
      {hasDiscount && (
        <div className="summary-grid-row">
          <div>Discount</div>
          <div className="col-orig">{formatMoney(orig.discountAmount)}</div>
          <div className="col-red">
            {red.discountAmount > 0 ? `- ${formatMoney(red.discountAmount)}` : formatMoney(0)}
          </div>
          <div className="col-rem">{formatMoney(rem.discountAmount)}</div>
        </div>
      )}
      {hasCoupon && (
        <div className="summary-grid-row">
          <div>Coupon ({order.coupon_type || 'Voucher'})</div>
          <div className="col-orig">{formatMoney(orig.couponAmount)}</div>
          <div className="col-red">
            {red.couponAmount > 0 ? `- ${formatMoney(red.couponAmount)}` : formatMoney(0)}
          </div>
          <div className="col-rem">{formatMoney(rem.couponAmount)}</div>
        </div>
      )}
      <div className="summary-grid-row">
        <div>Tax / GST</div>
        <div className="col-orig">{formatMoney(orig.taxAmount)}</div>
        <div className="col-red">
          {red.taxAmount > 0 ? `- ${formatMoney(red.taxAmount)}` : formatMoney(0)}
        </div>
        <div className="col-rem">{formatMoney(rem.taxAmount)}</div>
      </div>
      <div className="summary-grid-row total-row">
        <div>{snap.roundOffEnabled ? 'Payable Amount' : 'Final Total'}</div>
        <div className="col-orig">{formatMoney(orig.payableAmount)}</div>
        <div className="col-red">
          {red.finalTotal > 0 ? `- ${formatMoney(red.finalTotal)}` : formatMoney(0)}
        </div>
        <div className="col-rem">{formatMoney(rem.payableAmount)}</div>
      </div>
    </div>
  );
}
