import React, { useState, useEffect, useRef, useCallback } from 'react';
import { resetPageScroll } from '../utils/scroll';
import {
  HiMagnifyingGlass,
  HiXMark,
  HiOutlineReceiptPercent,
  HiOutlineShoppingBag,
  HiOutlineUserCircle,
  HiOutlineSparkles,
  HiArrowPath,
  HiBuildingStorefront,
  HiCalendarDays,
  HiCreditCard,
  HiCheckCircle,
  HiClock,
  HiExclamationCircle,
  HiChevronDown,
  HiChevronUp,
} from 'react-icons/hi2';
import { fetchCustomerOrders } from '../api/api';
import OrderCustomizationLines from '../components/OrderCustomizationLines';
import { extractOrderItemDisplay } from '../utils/modifierSelection';

/**
 * Format order timestamp cleanly
 */
function formatOrderDate(dateStr) {
  if (!dateStr) return '';
  try {
    const d = new Date(dateStr);
    if (isNaN(d.getTime())) return String(dateStr);
    return d.toLocaleDateString('en-US', {
      month: 'short',
      day: 'numeric',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: true,
    });
  } catch {
    return String(dateStr);
  }
}

/**
 * Order status style helper
 */
function getOrderStatusBadge(status) {
  const s = String(status || '').toLowerCase().trim();
  if (s === 'completed' || s === 'delivered' || s === 'served') {
    return {
      label: status || 'Completed',
      bg: '#ecfdf5',
      color: '#065f46',
      border: '#a7f3d0',
      icon: <HiCheckCircle size={15} color="#059669" />,
    };
  }
  if (s === 'kitchenin' || s === 'in kitchen' || s === 'preparing' || s === 'processing') {
    return {
      label: status === 'KitchenIn' ? 'In Kitchen' : status,
      bg: '#eff6ff',
      color: '#1d4ed8',
      border: '#bfdbfe',
      icon: <HiClock size={15} color="#2563eb" />,
    };
  }
  if (s === 'pending' || s === 'new' || s === 'confirmed') {
    return {
      label: status || 'Pending',
      bg: '#fffbeb',
      color: '#b45309',
      border: '#fde68a',
      icon: <HiClock size={15} color="#d97706" />,
    };
  }
  if (s === 'cancelled' || s === 'rejected') {
    return {
      label: status || 'Cancelled',
      bg: '#fef2f2',
      color: '#b91c1c',
      border: '#fecaca',
      icon: <HiExclamationCircle size={15} color="#dc2626" />,
    };
  }
  return {
    label: status || 'Active',
    bg: '#f8fafc',
    color: '#475569',
    border: '#e2e8f0',
    icon: <HiClock size={15} color="#64748b" />,
  };
}

/**
 * Payment badge helper
 */
function getPaymentStatusBadge(status) {
  const s = String(status || '').toLowerCase().trim();
  if (s === 'paid' || s === 'completed' || s === 'success') {
    return {
      label: 'Paid',
      bg: '#ecfdf5',
      color: '#047857',
      border: '#a7f3d0',
    };
  }
  return {
    label: status || 'Unpaid',
    bg: '#fefce8',
    color: '#a16207',
    border: '#fef08a',
  };
}

export default function OrdersView({
  customer,
  token = '',
  businessId = null,
  locationId = null,
  tableNameDisplay = '',
  onOpenAuth,
  onBackToMenu,
  onViewActiveOrder,
}) {
  const [orders, setOrders] = useState([]);
  const [nextCursor, setNextCursor] = useState(null);
  const [hasMore, setHasMore] = useState(false);
  const [isLoading, setIsLoading] = useState(true);
  const [isLoadingMore, setIsLoadingMore] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');

  // Search state
  const [searchInput, setSearchInput] = useState('');
  const [debouncedSearch, setDebouncedSearch] = useState('');

  // Expandable item breakdown state
  const [expandedOrders, setExpandedOrders] = useState({});

  const observerTarget = useRef(null);
  const searchInputRef = useRef(null);

  // Scroll to top on mount
  useEffect(() => {
    resetPageScroll();
  }, []);

  // Debounce search input (350ms)
  useEffect(() => {
    const handler = setTimeout(() => {
      setDebouncedSearch(searchInput.trim());
    }, 350);
    return () => clearTimeout(handler);
  }, [searchInput]);

  // Load initial 10 orders or reload when search or auth changes
  useEffect(() => {
    if (!customer) {
      setIsLoading(false);
      return;
    }

    let isMounted = true;
    setIsLoading(true);
    setErrorMessage('');

    fetchCustomerOrders(
      {
        limit: 10,
        cursor: null,
        search: debouncedSearch,
        businessId,
        locationId,
      },
      token
    )
      .then((res) => {
        if (!isMounted) return;
        if (res && res.success) {
          setOrders(res.orders || []);
          setHasMore(!!res.has_more);
          setNextCursor(res.next_cursor || null);
        } else {
          setErrorMessage(res?.message || 'Failed to load order history.');
        }
      })
      .catch((err) => {
        if (!isMounted) return;
        console.error('fetchCustomerOrders error:', err);
        setErrorMessage(err.message || 'Unable to connect to order history service.');
      })
      .finally(() => {
        if (isMounted) setIsLoading(false);
      });

    return () => {
      isMounted = false;
    };
  }, [customer, token, businessId, locationId, debouncedSearch]);

  // Fetch next 10 orders when scrolling to bottom (Infinite Scroll)
  const loadMoreOrders = useCallback(() => {
    if (!hasMore || isLoading || isLoadingMore || !nextCursor || !customer) return;

    setIsLoadingMore(true);

    fetchCustomerOrders(
      {
        limit: 10,
        cursor: nextCursor,
        search: debouncedSearch,
        businessId,
        locationId,
      },
      token
    )
      .then((res) => {
        if (res && res.success) {
          const fresh = res.orders || [];
          setOrders((prev) => {
            const existingIds = new Set(prev.map((o) => o.id));
            const uniqueIncoming = fresh.filter((o) => !existingIds.has(o.id));
            return [...prev, ...uniqueIncoming];
          });
          setHasMore(!!res.has_more);
          setNextCursor(res.next_cursor || null);
        }
      })
      .catch((err) => {
        console.error('Error fetching more orders:', err);
      })
      .finally(() => {
        setIsLoadingMore(false);
      });
  }, [hasMore, isLoading, isLoadingMore, nextCursor, debouncedSearch, businessId, customer, token]);

  // IntersectionObserver for sentinel
  useEffect(() => {
    if (!hasMore || isLoading || isLoadingMore || !nextCursor) return;
    const target = observerTarget.current;
    if (!target) return;

    const observer = new IntersectionObserver(
      (entries) => {
        if (entries[0].isIntersecting) {
          loadMoreOrders();
        }
      },
      { rootMargin: '180px', threshold: 0.1 }
    );

    observer.observe(target);
    return () => {
      if (target) observer.unobserve(target);
      observer.disconnect();
    };
  }, [hasMore, isLoading, isLoadingMore, nextCursor, loadMoreOrders]);

  const toggleOrderExpand = (orderId) => {
    setExpandedOrders((prev) => ({
      ...prev,
      [orderId]: !prev[orderId],
    }));
  };

  const handleClearSearch = () => {
    setSearchInput('');
    setDebouncedSearch('');
    if (searchInputRef.current) {
      searchInputRef.current.focus();
    }
  };

  // ── Unauthenticated State ────────────────────────────────
  if (!customer) {
    return (
      <div className="orders-unauth-container animate-fade-in">
        <div className="table-status-hero-card" style={{ maxWidth: '520px', margin: '30px auto' }}>
          <div
            className="table-status-icon-lg occupied"
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              background: '#f1f5f9',
              borderColor: '#cbd5e1',
            }}
          >
            <HiOutlineUserCircle size={46} color="#059669" />
          </div>
          <h2 className="table-status-title-lg">Sign In to View Orders</h2>
          <p className="table-status-desc-lg">
            Please sign in with your phone number to access your complete order history, track past meals, and view receipts.
          </p>
          <div style={{ display: 'flex', gap: '12px', justifyContent: 'center', flexWrap: 'wrap' }}>
            <button
              type="button"
              className="account-btn"
              style={{
                minHeight: '48px',
                padding: '12px 28px',
                borderRadius: '14px',
                background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
                color: '#ffffff',
                border: 'none',
                fontWeight: 700,
                fontSize: '15px',
                cursor: 'pointer',
                display: 'inline-flex',
                alignItems: 'center',
                gap: '8px',
                boxShadow: '0 4px 14px rgba(16, 185, 129, 0.35)',
              }}
              onClick={onOpenAuth}
            >
              <HiOutlineUserCircle size={20} />
              <span>Sign In / Register</span>
            </button>
            <button
              type="button"
              style={{
                minHeight: '48px',
                padding: '12px 22px',
                borderRadius: '14px',
                background: '#f8fafc',
                color: '#334155',
                border: '1.5px solid #e2e8f0',
                fontWeight: 700,
                fontSize: '14.5px',
                cursor: 'pointer',
              }}
              onClick={onBackToMenu}
            >
              Browse Menu
            </button>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className="orders-page-wrapper animate-fade-in">
      {/* ── STICKY TOP SEARCH & HEADER BAR ── */}
      <div className="orders-sticky-bar">
        <div className="orders-header-title-row">
          <div>
            <h1 className="orders-page-title">My Orders</h1>
            <p className="orders-page-subtitle">
              Order history & receipts for {customer.name || customer.phone}
            </p>
          </div>
          {orders.length > 0 && !debouncedSearch && (
            <span className="orders-count-badge">
              {orders.length}{hasMore ? '+' : ''} Orders
            </span>
          )}
        </div>

        {/* Fixed Search Bar (search by order number/id directly) */}
        <div className="orders-search-box">
          <HiMagnifyingGlass
            size={18}
            className="orders-search-icon"
          />
          <input
            ref={searchInputRef}
            type="text"
            className="orders-search-input"
            placeholder="Search by order number (e.g. 1042)..."
            value={searchInput}
            onChange={(e) => setSearchInput(e.target.value)}
          />
          {searchInput && (
            <button
              type="button"
              className="orders-search-clear-btn"
              onClick={handleClearSearch}
              title="Clear search"
            >
              <HiXMark size={16} />
            </button>
          )}
        </div>
      </div>

      {/* ── ERROR ALERT ── */}
      {errorMessage && (
        <div className="orders-error-banner">
          <HiExclamationCircle size={20} color="#dc2626" />
          <span>{errorMessage}</span>
        </div>
      )}

      {/* ── LOADING INITIAL SKELETON / SPINNER ── */}
      {isLoading ? (
        <div className="orders-loading-state">
          <div className="spinner spinner-lg" />
          <p style={{ marginTop: '14px', color: '#64748b', fontSize: '14.5px', fontWeight: 600 }}>
            Loading your orders...
          </p>
        </div>
      ) : orders.length === 0 ? (
        /* ── EMPTY STATE ── */
        <div className="orders-empty-card">
          <div className="orders-empty-icon-wrap">
            <HiOutlineShoppingBag size={42} color="#059669" />
          </div>
          {debouncedSearch ? (
            <>
              <h3 className="orders-empty-title">No matching orders</h3>
              <p className="orders-empty-desc">
                No orders found matching "{debouncedSearch}". Try searching with a different order number.
              </p>
              <button
                type="button"
                className="orders-action-btn"
                onClick={handleClearSearch}
              >
                Clear Search
              </button>
            </>
          ) : (
            <>
              <h3 className="orders-empty-title">No orders yet</h3>
              <p className="orders-empty-desc">
                You haven't placed any orders with this restaurant yet. Once you make an order, it will appear here.
              </p>
              <button
                type="button"
                className="orders-action-btn"
                onClick={onBackToMenu}
              >
                <HiOutlineSparkles size={18} />
                <span>Explore Menu & Order</span>
              </button>
            </>
          )}
        </div>
      ) : (
        /* ── ORDER HISTORY LIST ── */
        <div className="orders-list">
          {orders.map((order) => {
            const statusStyle = getOrderStatusBadge(order.order_status);
            const paymentStyle = getPaymentStatusBadge(order.payment_status);
            const isExpanded = !!expandedOrders[order.id];
            const hasItems = Array.isArray(order.items) && order.items.length > 0;
            const items = order.items || [];
            const displayItems = isExpanded ? items : items.slice(0, 3);
            const isTakeawayOrder = order.order_type === 'takeaway' || (!order.table_id && !order.table_name);
            const isKitchenIn = String(order.order_status || '').toLowerCase().replace(/[\s_-]+/g, '') === 'kitchenin';

            return (
              <div key={order.id} className="order-history-card">
                {/* 1. Card Header */}
                <div className="order-card-top">
                  <div className="order-card-meta-left">
                    <div className="order-num-tag">
                      <HiOutlineReceiptPercent size={18} color="#059669" />
                      <span>#{order.order_number || order.id}</span>
                    </div>
                    <div className="order-date-row">
                      <HiCalendarDays size={14} color="#94a3b8" />
                      <span>{formatOrderDate(order.created_at)}</span>
                    </div>
                  </div>

                  <div className="order-card-badges-right">
                    {/* Order Status Badge */}
                    <span
                      className="order-pill-status"
                      style={{
                        background: statusStyle.bg,
                        color: statusStyle.color,
                        borderColor: statusStyle.border,
                      }}
                    >
                      {statusStyle.icon}
                      <span>{statusStyle.label}</span>
                    </span>

                    {/* Order Type Badge */}
                    <span className="order-pill-type">
                      <HiBuildingStorefront size={13} color="#64748b" />
                      <span>
                        {isTakeawayOrder ? 'Takeaway' : (order.table_name ? `Table ${order.table_name}` : 'Dine-In')}
                      </span>
                    </span>
                  </div>
                </div>

                {/* 2. Items List */}
                <div className="order-card-items-wrap">
                  {hasItems ? (
                    <>
                      {displayItems.map((item, idx) => {
                        const { mainName } = extractOrderItemDisplay(item);
                        return (
                        <div key={item.id || idx} className="order-card-item-row">
                          <div className="order-item-title-grp" style={{ alignItems: 'flex-start' }}>
                            <span className="order-item-qty-tag">{item.quantity}×</span>
                            <div style={{ minWidth: 0, flex: 1 }}>
                              <span className="order-item-product-name">{mainName}</span>
                              <OrderCustomizationLines item={item} compact />
                            </div>
                          </div>
                          <span className="order-item-price-val">
                            ₹{parseFloat(item.total || (item.price * item.quantity) || 0).toFixed(2)}
                          </span>
                        </div>
                        );
                      })}

                      {items.length > 3 && (
                        <button
                          type="button"
                          className="order-items-toggle-btn"
                          onClick={() => toggleOrderExpand(order.id)}
                        >
                          {isExpanded ? (
                            <>
                              <span>Show less</span>
                              <HiChevronUp size={14} />
                            </>
                          ) : (
                            <>
                              <span>+{items.length - 3} more items</span>
                              <HiChevronDown size={14} />
                            </>
                          )}
                        </button>
                      )}
                    </>
                  ) : (
                    <div className="order-card-no-items">
                      Order details recorded.
                    </div>
                  )}
                </div>

                {/* 3. Card Footer & Totals */}
                <div className="order-card-footer">
                  <div className="order-card-payment-info">
                    {!isKitchenIn && order.payment_method && (
                      <div className="order-pay-method">
                        <HiCreditCard size={14} color="#64748b" />
                        <span>{order.payment_method}</span>
                      </div>
                    )}
                    <span
                      className="order-pay-status-pill"
                      style={{
                        background: paymentStyle.bg,
                        color: paymentStyle.color,
                        borderColor: paymentStyle.border,
                      }}
                    >
                      {paymentStyle.label}
                    </span>
                  </div>

                  <div className="order-card-total-box">
                    <span className="order-total-lbl">Total</span>
                    <span className="order-total-val">
                      ₹{parseFloat(order.payable_amount || order.grand_total || 0).toFixed(2)}
                    </span>
                  </div>
                </div>
              </div>
            );
          })}

          {/* ── SENTINEL & INFINITE SCROLL LOADER ── */}
          <div ref={observerTarget} className="orders-infinite-sentinel">
            {isLoadingMore && (
              <div className="orders-loading-more-bar">
                <div className="spinner" style={{ width: '18px', height: '18px' }} />
                <span>Loading more orders...</span>
              </div>
            )}
            {!hasMore && orders.length > 0 && (
              <div className="orders-end-of-list">
                <span>You've reached the end of your order history</span>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
