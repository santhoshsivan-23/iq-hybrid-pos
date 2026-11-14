/**
 * Sales Management Controller for Admin Panel
 * Mirrors POS Sales History features: Summary Cards, Status & Date Filters,
 * Pagination, Right-Side Slide-Over Detail Drawer, and Permanent Record Deletion.
 */

(function (global) {
  'use strict';

  var Api = global.Portal.Api;
  var escapeHtml = global.Portal.escapeHtml;
  var confirmAction = global.Portal.confirmAction;

  var user = global.Portal.initPage('sales');
  if (!user) return;

  // ── State ─────────────────────────────────────────────────
  var state = {
    selectedStatus: 'All', // 'All' | 'Completed' | 'Pending' | 'Canceled'
    startDate: '',
    endDate: '',
    currentPage: 1,
    pageSize: 20,
    totalPages: 1,
    totalOrders: 0,
    orders: [],
    stats: { all: 0, completed: 0, pending: 0, cancelled: 0 },
    activeDrawerOrder: null,
  };

  // ── DOM Elements ──────────────────────────────────────────
  var elements = {
    statAll: document.getElementById('stat-count-all'),
    statCompleted: document.getElementById('stat-count-completed'),
    statPending: document.getElementById('stat-count-pending'),
    statCanceled: document.getElementById('stat-count-canceled'),
    cards: {
      All: document.getElementById('card-all'),
      Completed: document.getElementById('card-completed'),
      Pending: document.getElementById('card-pending'),
      Canceled: document.getElementById('card-canceled'),
    },
    filterStatus: document.getElementById('filter-status'),
    filterStartDate: document.getElementById('filter-start-date'),
    filterEndDate: document.getElementById('filter-end-date'),
    btnApplyFilter: document.getElementById('btn-apply-filter'),
    btnClearFilter: document.getElementById('btn-clear-filter'),
    tableBody: document.getElementById('sales-table-body'),
    tableSummaryTag: document.getElementById('table-summary-tag'),
    paginationHost: document.getElementById('pagination-host'),
    drawerBackdrop: document.getElementById('sale-drawer-backdrop'),
    drawerPanel: document.getElementById('sale-drawer-panel'),
    drawerOrderNum: document.getElementById('drawer-order-num'),
    drawerCreatedAt: document.getElementById('drawer-created-at'),
    drawerBody: document.getElementById('drawer-body'),
    btnCloseDrawer: document.getElementById('btn-close-drawer'),
    btnDrawerClose: document.getElementById('btn-drawer-close'),
    btnDrawerDelete: document.getElementById('btn-drawer-delete'),
  };

  // ── Helpers ───────────────────────────────────────────────
  function formatMoney(amount) {
    var val = parseFloat(amount) || 0;
    return '₹' + val.toFixed(2);
  }

  function formatDateTime(val) {
    if (!val) return '—';
    var d = new Date(val);
    if (isNaN(d.getTime())) return String(val);
    return d.toLocaleString('en-IN', {
      day: '2-digit',
      month: 'short',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: true,
    });
  }

  function renderStatusBadge(status) {
    var st = status || 'Pending';
    var cls = 'badge-pending';
    var label = st;

    if (st === 'Completed') {
      cls = 'badge-completed';
      label = 'COMPLETED';
    } else if (st === 'Cancelled' || st === 'Canceled') {
      cls = 'badge-cancelled';
      label = 'CANCELED';
    } else if (st === 'KitchenIn') {
      cls = 'badge-kitchenin';
      label = 'KITCHEN IN';
    } else if (st === 'Pending') {
      cls = 'badge-pending';
      label = 'PENDING';
    }

    return '<span class="badge ' + cls + '">' + escapeHtml(label) + '</span>';
  }

  function renderRefundBadge(refundStatus) {
    if (!refundStatus || refundStatus === 'No Refund') return '';
    if (refundStatus === 'Partially Refunded') {
      return '<span class="badge badge-refund-partial">PARTIAL REFUND</span>';
    }
    if (refundStatus === 'Fully Refunded') {
      return '<span class="badge badge-refund-full">REFUNDED</span>';
    }
    return '';
  }

  // ── Sync UI with State ────────────────────────────────────
  function syncCardSelection() {
    Object.keys(elements.cards).forEach(function (key) {
      var card = elements.cards[key];
      if (!card) return;
      if (key === state.selectedStatus) {
        card.classList.add('active');
      } else {
        card.classList.remove('active');
      }
    });

    if (elements.filterStatus) {
      elements.filterStatus.value = state.selectedStatus;
    }
  }

  // ── Data Fetching ─────────────────────────────────────────
  function loadStats() {
    return Api.get('/api/orders/stats')
      .then(function (res) {
        if (res && res.stats) {
          state.stats = res.stats;
          if (elements.statAll) elements.statAll.textContent = (res.stats.all || 0).toLocaleString();
          if (elements.statCompleted) elements.statCompleted.textContent = (res.stats.completed || 0).toLocaleString();
          if (elements.statPending) elements.statPending.textContent = (res.stats.pending || 0).toLocaleString();
          if (elements.statCanceled) elements.statCanceled.textContent = (res.stats.cancelled || 0).toLocaleString();
        }
      })
      .catch(function (err) {
        console.error('Failed to load order stats:', err);
      });
  }

  function fetchOrders(pageToLoad) {
    var p = pageToLoad || state.currentPage || 1;
    state.currentPage = p;

    // Show loading state in table
    elements.tableBody.innerHTML =
      '<tr><td colspan="8" class="state"><span class="emoji">⏳</span><p>Loading sales records…</p></td></tr>';

    var queryParts = [
      'page=' + encodeURIComponent(p),
      'limit=' + encodeURIComponent(state.pageSize),
    ];

    if (state.selectedStatus && state.selectedStatus !== 'All') {
      queryParts.push('status=' + encodeURIComponent(state.selectedStatus));
    }
    if (state.startDate) {
      queryParts.push('start_date=' + encodeURIComponent(state.startDate));
    }
    if (state.endDate) {
      queryParts.push('end_date=' + encodeURIComponent(state.endDate));
    }

    var qs = queryParts.join('&');

    return Api.get('/api/orders?' + qs)
      .then(function (res) {
        state.orders = res.orders || [];
        var pagination = res.pagination || {};
        state.totalOrders = pagination.total || 0;
        state.totalPages = pagination.totalPages || 1;
        state.currentPage = pagination.page || p;

        renderOrdersTable();
        renderPagination();
      })
      .catch(function (err) {
        console.error('Failed to load orders:', err);
        elements.tableBody.innerHTML =
          '<tr><td colspan="8" class="state" style="color:var(--red);"><span class="emoji">⚠️</span><p>' +
          escapeHtml(err.message || 'Failed to load sales.') + '</p></td></tr>';
      });
  }

  // ── Render Orders Table ───────────────────────────────────
  function renderOrdersTable() {
    var orders = state.orders;
    if (!orders || orders.length === 0) {
      elements.tableBody.innerHTML =
        '<tr><td colspan="8" class="state"><span class="emoji">🔍</span><p>No sales records found matching the current filters.</p></td></tr>';
      if (elements.tableSummaryTag) elements.tableSummaryTag.textContent = '0 sales found';
      return;
    }

    if (elements.tableSummaryTag) {
      elements.tableSummaryTag.textContent = state.totalOrders.toLocaleString() + ' total sales';
    }

    var html = orders.map(function (ord) {
      var orderNum = ord.order_number || ('ORD-' + ord.id);
      var createdAt = ord.created_at;
      var orderType = ord.order_type || 'QuickSale';
      var status = ord.order_status || 'Pending';
      var refundStatus = ord.refund_status || 'No Refund';
      var grandTotal = parseFloat(ord.grand_total) || 0;
      var totalRefunded = parseFloat(ord.total_refunded_amount) || 0;
      var normalDiscount = parseFloat(ord.discount_amount) || 0;
      var couponDiscount = parseFloat(ord.coupon_discount_amount) || 0;

      // Table / Customer description
      var tableCustomer = 'Quick Sale';
      if (orderType === 'DineIn') {
        tableCustomer = ord.table_name || 'Dine-In';
        if (ord.floor_name) tableCustomer += ' (' + ord.floor_name + ')';
      } else if (ord.customer_name) {
        tableCustomer = ord.customer_name;
      }

      // Coupon / Discount cell
      var discountDisplay = '<span style="color:var(--text-light);">—</span>';
      if (ord.applied_coupon_code) {
        discountDisplay =
          '<div style="display:flex; flex-direction:column; gap:2px;">' +
            '<span style="font-weight:700; color:#166534; font-size:11.5px;">🏷️ ' + escapeHtml(ord.applied_coupon_code) + '</span>' +
            '<span style="font-size:11px; color:var(--text-med);">- ' + formatMoney(couponDiscount) + '</span>' +
          '</div>';
      } else if (normalDiscount > 0) {
        discountDisplay = '<span style="color:#dc2626; font-weight:600;">- ' + formatMoney(normalDiscount) + '</span>';
      }

      // Status badges
      var statusBadges =
        '<div style="display:flex; flex-wrap:wrap; gap:4px; align-items:center;">' +
          renderStatusBadge(status) +
          renderRefundBadge(refundStatus) +
        '</div>';

      // Total cell
      var isFullyRefunded = (refundStatus === 'Fully Refunded');
      var totalCell =
        '<div class="sales-total-col' + (isFullyRefunded ? ' strikethrough' : '') + '">' +
          formatMoney(grandTotal) +
        '</div>';

      if (totalRefunded > 0) {
        totalCell += '<div class="sales-refunded-sub">Ref: - ' + formatMoney(totalRefunded) + '</div>';
      }

      return (
        '<tr>' +
          '<td>' +
            '<a href="javascript:void(0)" class="order-num-link" data-action="view" data-id="' + ord.id + '">' +
              '#' + escapeHtml(orderNum) +
            '</a>' +
          '</td>' +
          '<td style="color:var(--text-med); font-size:13px;">' +
            escapeHtml(formatDateTime(createdAt)) +
          '</td>' +
          '<td style="font-weight:600;">' +
            escapeHtml(tableCustomer) +
          '</td>' +
          '<td>' +
            '<span class="badge-type-pill">' + (orderType === 'DineIn' ? 'DINE-IN' : 'TAKEAWAY') + '</span>' +
          '</td>' +
          '<td>' + discountDisplay + '</td>' +
          '<td>' + statusBadges + '</td>' +
          '<td>' + totalCell + '</td>' +
          '<td style="text-align:center;">' +
            '<div style="display:inline-flex; gap:6px;">' +
              '<button type="button" class="btn-table-view" data-action="view" data-id="' + ord.id + '" title="View Details">' +
                '<span>👁</span> View' +
              '</button>' +
              '<button type="button" class="btn-table-delete" data-action="delete" data-id="' + ord.id + '" data-num="' + escapeHtml(orderNum) + '" title="Delete Sale">' +
                '<span>🗑</span> Delete' +
              '</button>' +
            '</div>' +
          '</td>' +
        '</tr>'
      );
    }).join('');

    elements.tableBody.innerHTML = html;
  }

  // ── Render Pagination ─────────────────────────────────────
  function pageWindow(current, total) {
    var delta = 2;
    var pages = [];
    for (var i = Math.max(1, current - delta); i <= Math.min(total, current + delta); i++) {
      pages.push(i);
    }
    if (pages[0] > 1) {
      if (pages[0] > 2) pages.unshift(-1);
      pages.unshift(1);
    }
    if (pages[pages.length - 1] < total) {
      if (pages[pages.length - 1] < total - 1) pages.push(-2);
      pages.push(total);
    }
    return pages;
  }

  function renderPagination() {
    var page = state.currentPage;
    var totalPages = state.totalPages;
    var total = state.totalOrders;

    if (total === 0 || totalPages <= 1) {
      elements.paginationHost.innerHTML =
        '<div class="pagination-wrap"><span class="pagination-info">' + total + ' orders</span></div>';
      return;
    }

    var from = (page - 1) * state.pageSize + 1;
    var to = Math.min(page * state.pageSize, total);

    var btns = '<button class="pagination-btn" data-page="' + (page - 1) + '"' +
      (page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';

    pageWindow(page, totalPages).forEach(function (p) {
      if (p < 0) {
        btns += '<span class="pagination-ellipsis">…</span>';
      } else {
        btns += '<button class="pagination-btn' + (p === page ? ' active' : '') + '" data-page="' + p + '">' + p + '</button>';
      }
    });

    btns += '<button class="pagination-btn" data-page="' + (page + 1) + '"' +
      (page >= totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

    elements.paginationHost.innerHTML =
      '<div class="pagination-wrap">' +
        '<span class="pagination-info">Showing ' + from + '–' + to + ' of ' + total + ' orders</span>' +
        '<div class="pagination-controls">' + btns + '</div>' +
      '</div>';

    elements.paginationHost.querySelectorAll('[data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var targetPage = parseInt(this.getAttribute('data-page'), 10);
        if (targetPage && targetPage !== page && targetPage >= 1 && targetPage <= totalPages) {
          fetchOrders(targetPage);
        }
      });
    });
  }

  // ── Right-Side Slide-Over Drawer ──────────────────────────
  function openSaleDrawer(orderId) {
    elements.drawerBackdrop.classList.add('show');
    elements.drawerBody.innerHTML =
      '<div class="state"><span class="emoji">⏳</span><p>Loading sale details…</p></div>';
    elements.drawerOrderNum.textContent = 'Order Details';
    elements.drawerCreatedAt.textContent = 'Loading…';
    elements.btnDrawerDelete.disabled = true;

    Api.get('/api/orders/' + orderId)
      .then(function (res) {
        if (!res || !res.order) throw new Error('Order data not found.');
        state.activeDrawerOrder = res.order;
        renderDrawerDetails(res.order);
      })
      .catch(function (err) {
        console.error('Failed to get order details:', err);
        elements.drawerBody.innerHTML =
          '<div class="state" style="color:var(--red);"><span class="emoji">⚠️</span><p>' +
          escapeHtml(err.message || 'Failed to load order details.') + '</p></div>';
      });
  }

  function closeSaleDrawer() {
    elements.drawerBackdrop.classList.remove('show');
    state.activeDrawerOrder = null;
  }

  function renderDrawerDetails(order) {
    var orderNum = order.order_number || ('ORD-' + order.id);
    var createdAt = order.created_at;
    var status = order.order_status || 'Pending';
    var refundStatus = order.refund_status || 'No Refund';
    var orderType = order.order_type || 'QuickSale';
    var paymentMethod = order.payment_method || '—';
    var cashier = order.username || 'System';

    var items = order.items || [];
    var refunds = order.refunds || [];

    var subtotal = parseFloat(order.subtotal) || 0;
    var normalDiscount = parseFloat(order.discount_amount) || 0;
    var couponDiscount = parseFloat(order.coupon_discount_amount) || 0;
    var taxAmount = parseFloat(order.tax_amount) || 0;
    var taxPct = parseFloat(order.tax_percentage) || 0;
    var roundOff = parseFloat(order.round_off_amount) || 0;
    var grandTotal = parseFloat(order.grand_total) || 0;
    var totalRefunded = parseFloat(order.total_refunded_amount) || 0;
    var netTotal = Math.max(0, grandTotal - totalRefunded);

    elements.drawerOrderNum.textContent = 'Order #' + orderNum;
    elements.drawerCreatedAt.textContent = formatDateTime(createdAt);
    elements.btnDrawerDelete.disabled = false;
    elements.btnDrawerDelete.setAttribute('data-id', order.id);
    elements.btnDrawerDelete.setAttribute('data-num', orderNum);

    // Meta box
    var locationDesc = 'Quick Sale · Takeaway';
    if (orderType === 'DineIn') {
      locationDesc = 'Dine-In';
      if (order.floor_name) locationDesc += ' · ' + order.floor_name;
      if (order.table_name) locationDesc += ' · ' + order.table_name;
    }

    var metaHtml =
      '<div class="drawer-meta-box">' +
        '<div class="drawer-meta-row">' +
          '<div style="display:flex; align-items:center; gap:6px;">' +
            renderStatusBadge(status) +
            renderRefundBadge(refundStatus) +
          '</div>' +
          '<span style="font-weight:600; color:var(--text-med); font-size:12px;">' + escapeHtml(formatDateTime(createdAt)) + '</span>' +
        '</div>' +
        '<div class="drawer-meta-row">' +
          '<span style="font-weight:600; color:var(--text);">' + escapeHtml(locationDesc) + '</span>' +
          '<span class="badge" style="background:#f0fdf4; color:#166534; border-color:#bbf7d0; font-weight:700;">' +
            '💳 ' + escapeHtml(paymentMethod) +
          '</span>' +
        '</div>' +
        '<div class="drawer-meta-row" style="font-size:12px; color:var(--text-med);">' +
          '<span>Billed by: <strong>' + escapeHtml(cashier) + '</strong>' +
            (order.terminal_name ? ' (' + escapeHtml(order.terminal_name) + ')' : '') +
          '</span>' +
          (order.customer_name ? '<span>Customer: <strong>' + escapeHtml(order.customer_name) + '</strong></span>' : '') +
        '</div>' +
      '</div>';

    // Items list
    var itemsHtml = '<div class="drawer-section-title">Items (' + items.length + ')</div><div class="drawer-items-wrap">';
    if (items.length === 0) {
      itemsHtml += '<div style="padding:14px; text-align:center; color:var(--text-light); font-size:13px;">No item details available.</div>';
    } else {
      itemsHtml += items.map(function (it) {
        var rawName = it.product_name || 'Product';
        var nameLines = rawName.split('\n');
        var mainName = nameLines[0];
        var subLines = nameLines.slice(1);
        var qty = parseInt(it.quantity, 10) || 1;
        var refundedQty = parseInt(it.refunded_quantity, 10) || 0;
        var price = parseFloat(it.price) || 0;
        var total = parseFloat(it.total) || (qty * price);
        var isItemRefunded = refundedQty > 0;

        return (
          '<div class="drawer-item-row">' +
            '<div class="drawer-item-info">' +
              '<div class="drawer-item-name' + (isItemRefunded ? ' refunded' : '') + '">' +
                escapeHtml(mainName) +
                (isItemRefunded ? ' <span style="font-size:11px; font-weight:700; color:#b45309;">(Refunded x' + refundedQty + ')</span>' : '') +
              '</div>' +
              (subLines.length > 0 ? '<div class="drawer-item-sub">' + escapeHtml(subLines.join(' • ')) + '</div>' : '') +
            '</div>' +
            '<div class="drawer-item-math">' +
              '<div class="drawer-item-qty">x' + qty + '</div>' +
              '<div class="drawer-item-total">' + formatMoney(total) + '</div>' +
            '</div>' +
          '</div>'
        );
      }).join('');
    }
    itemsHtml += '</div>';

    // Coupon banner if applied
    var couponHtml = '';
    if (order.applied_coupon_code || order.coupon_details) {
      var cCode = order.applied_coupon_code || (order.coupon_details && order.coupon_details.coupon_code) || '';
      var cName = (order.coupon_details && order.coupon_details.coupon_name) || 'Coupon Discount';
      var cMode = order.coupon_deduction_mode === 'after_gst' ? 'Applied After GST' : 'Applied Before GST';
      couponHtml =
        '<div class="drawer-coupon-box">' +
          '<div class="drawer-coupon-info">' +
            '<span class="drawer-coupon-code">' + escapeHtml(cCode) + '</span>' +
            '<div>' +
              '<div style="font-weight:700; color:#166534;">' + escapeHtml(cName) + '</div>' +
              '<div style="font-size:11px; color:#15803d;">' + escapeHtml(cMode) + '</div>' +
            '</div>' +
          '</div>' +
          '<div style="font-weight:800; color:#166534; font-size:14px;">- ' + formatMoney(couponDiscount) + '</div>' +
        '</div>';
    }

    // Financial breakdown
    var taxLabel = taxPct > 0 ? ('Tax / GST (' + taxPct + '%)') : 'Tax / GST';
    var breakdownHtml =
      '<div class="drawer-breakdown-card">' +
        '<div class="breakdown-row">' +
          '<span>Subtotal</span>' +
          '<span class="val">' + formatMoney(subtotal) + '</span>' +
        '</div>';

    if (normalDiscount > 0) {
      breakdownHtml +=
        '<div class="breakdown-row discount-row">' +
          '<span>Discount</span>' +
          '<span class="val">- ' + formatMoney(normalDiscount) + '</span>' +
        '</div>';
    }

    if (couponDiscount > 0) {
      breakdownHtml +=
        '<div class="breakdown-row" style="color:#166534;">' +
          '<span>Coupon Discount</span>' +
          '<span class="val" style="color:#166534;">- ' + formatMoney(couponDiscount) + '</span>' +
        '</div>';
    }

    if (taxAmount > 0) {
      breakdownHtml +=
        '<div class="breakdown-row">' +
          '<span>' + escapeHtml(taxLabel) + '</span>' +
          '<span class="val">+ ' + formatMoney(taxAmount) + '</span>' +
        '</div>';
    }

    if (roundOff !== 0) {
      var roundSign = roundOff > 0 ? '+ ' : '- ';
      breakdownHtml +=
        '<div class="breakdown-row">' +
          '<span>Round Off</span>' +
          '<span class="val">' + roundSign + formatMoney(Math.abs(roundOff)) + '</span>' +
        '</div>';
    }

    breakdownHtml +=
        '<div class="breakdown-row grand-total-row">' +
          '<span>Grand Total</span>' +
          '<span class="val">' + formatMoney(grandTotal) + '</span>' +
        '</div>';

    if (totalRefunded > 0) {
      breakdownHtml +=
        '<div class="breakdown-row refunded-row" style="margin-top:4px;">' +
          '<span>Refunded Amount</span>' +
          '<span class="val">- ' + formatMoney(totalRefunded) + '</span>' +
        '</div>' +
        '<div class="breakdown-row net-total-row">' +
          '<span>Net Amount</span>' +
          '<span class="val">' + formatMoney(netTotal) + '</span>' +
        '</div>';
    }

    // Remaining Summary After Refund (if partial refund)
    if (order.remaining_summary && totalRefunded > 0) {
      var rem = order.remaining_summary;
      breakdownHtml +=
        '<div class="remaining-summary-box">' +
          '<div class="title">Remaining Order Summary After Refund</div>' +
          '<div class="breakdown-row" style="font-size:12px;"><span>Rem. Subtotal</span><span class="val">' + formatMoney(rem.subtotal) + '</span></div>' +
          (rem.discount_amount > 0 ? '<div class="breakdown-row discount-row" style="font-size:12px;"><span>Rem. Discount</span><span class="val">- ' + formatMoney(rem.discount_amount) + '</span></div>' : '') +
          (rem.tax_amount > 0 ? '<div class="breakdown-row" style="font-size:12px;"><span>Rem. Tax</span><span class="val">+ ' + formatMoney(rem.tax_amount) + '</span></div>' : '') +
          '<div class="breakdown-row" style="font-size:13px; font-weight:700; color:var(--text); margin-top:3px; padding-top:4px; border-top:1px dashed #cbd5e1;"><span>Rem. Final Total</span><span class="val" style="color:#166534;">' + formatMoney(rem.final_total) + '</span></div>' +
        '</div>';
    }

    breakdownHtml += '</div>';

    // Refunds history list if any
    var refundsHtml = '';
    if (refunds.length > 0) {
      refundsHtml = '<div class="drawer-section-title">Refund Transactions (' + refunds.length + ')</div><div>';
      refundsHtml += refunds.map(function (rf) {
        var rfNum = rf.refund_number || 'REF';
        var rfAmt = parseFloat(rf.refund_total_amount) || 0;
        var rfReason = rf.refund_reason || 'Customer refund';
        var rfDate = formatDateTime(rf.created_at);
        var rfMethod = rf.refund_payment_method || 'Cash';

        return (
          '<div class="drawer-refund-item">' +
            '<div class="drawer-refund-item-head">' +
              '<span>' + escapeHtml(rfNum) + '</span>' +
              '<span style="color:#b45309;">- ' + formatMoney(rfAmt) + '</span>' +
            '</div>' +
            '<div style="color:var(--text); margin-bottom:2px;">Reason: ' + escapeHtml(rfReason) + '</div>' +
            '<div style="display:flex; justify-content:space-between; font-size:11px; color:var(--text-med);">' +
              '<span>Method: ' + escapeHtml(rfMethod) + '</span>' +
              '<span>' + escapeHtml(rfDate) + '</span>' +
            '</div>' +
          '</div>'
        );
      }).join('');
      refundsHtml += '</div>';
    }

    elements.drawerBody.innerHTML =
      metaHtml +
      itemsHtml +
      (couponHtml ? couponHtml : '') +
      breakdownHtml +
      (refundsHtml ? refundsHtml : '');
  }

  // ── Delete Order Action ───────────────────────────────────
  function handleDeleteSale(orderId, orderNum) {
    var displayNum = orderNum || ('ORD-' + orderId);

    confirmAction({
      title: 'Delete Sale Record',
      message: 'Are you sure you want to permanently delete sale #' + displayNum + '? This will completely remove this order and all associated items, coupons, and refund records from the database. This action cannot be undone.',
      danger: true,
      confirmLabel: 'Delete Sale',
    }).then(function (confirmed) {
      if (!confirmed) return;

      Api.del('/api/orders/' + orderId)
        .then(function (res) {
          closeSaleDrawer();
          loadStats();
          fetchOrders(state.currentPage);
        })
        .catch(function (err) {
          alert('Failed to delete sale: ' + (err.message || 'Unknown error'));
        });
    });
  }

  // ── Event Bindings ────────────────────────────────────────

  // Card filter clicks
  Object.keys(elements.cards).forEach(function (statusKey) {
    var card = elements.cards[statusKey];
    if (!card) return;
    card.addEventListener('click', function () {
      state.selectedStatus = statusKey;
      syncCardSelection();
      fetchOrders(1);
    });
  });

  // Filter dropdown change
  if (elements.filterStatus) {
    elements.filterStatus.addEventListener('change', function () {
      state.selectedStatus = this.value;
      syncCardSelection();
    });
  }

  // Apply Filter button
  if (elements.btnApplyFilter) {
    elements.btnApplyFilter.addEventListener('click', function () {
      state.selectedStatus = elements.filterStatus ? elements.filterStatus.value : 'All';
      state.startDate = elements.filterStartDate ? elements.filterStartDate.value : '';
      state.endDate = elements.filterEndDate ? elements.filterEndDate.value : '';
      syncCardSelection();
      fetchOrders(1);
    });
  }

  // Clear Filter button
  if (elements.btnClearFilter) {
    elements.btnClearFilter.addEventListener('click', function () {
      state.selectedStatus = 'All';
      state.startDate = '';
      state.endDate = '';
      if (elements.filterStartDate) elements.filterStartDate.value = '';
      if (elements.filterEndDate) elements.filterEndDate.value = '';
      syncCardSelection();
      fetchOrders(1);
    });
  }

  // Table row click delegation (View / Delete)
  elements.tableBody.addEventListener('click', function (e) {
    var target = e.target;
    var btn = target.closest('[data-action]');
    if (!btn) return;

    var action = btn.getAttribute('data-action');
    var orderId = btn.getAttribute('data-id');
    var orderNum = btn.getAttribute('data-num');

    if (action === 'view' && orderId) {
      openSaleDrawer(orderId);
    } else if (action === 'delete' && orderId) {
      handleDeleteSale(orderId, orderNum);
    }
  });

  // Drawer dismiss buttons
  if (elements.btnCloseDrawer) {
    elements.btnCloseDrawer.addEventListener('click', closeSaleDrawer);
  }
  if (elements.btnDrawerClose) {
    elements.btnDrawerClose.addEventListener('click', closeSaleDrawer);
  }

  // Drawer backdrop click & escape key
  elements.drawerBackdrop.addEventListener('click', function (e) {
    if (e.target === elements.drawerBackdrop) {
      closeSaleDrawer();
    }
  });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape' && elements.drawerBackdrop.classList.contains('show')) {
      closeSaleDrawer();
    }
  });

  // Delete from drawer foot button
  if (elements.btnDrawerDelete) {
    elements.btnDrawerDelete.addEventListener('click', function () {
      if (!state.activeDrawerOrder) return;
      handleDeleteSale(state.activeDrawerOrder.id, state.activeDrawerOrder.order_number);
    });
  }

  // ── Initial Load ──────────────────────────────────────────
  loadStats();
  fetchOrders(1);

})(window);

