import React, { useEffect } from 'react';
import { createPortal } from 'react-dom';
import { resetPageScroll } from '../utils/scroll';
import {
  HiArrowLeft,
  HiOutlineShoppingBag,
  HiOutlineCreditCard,
  HiOutlineBanknotes,
  HiOutlineDevicePhoneMobile,
  HiTrash,
  HiExclamationTriangle,
  HiArrowPath,
} from 'react-icons/hi2';

export default function CartView({
  isTakeaway = false,
  tableNameDisplay = '',
  activeOrder,
  cart = [],
  cartSubtotal = 0,
  cartTaxAmt = 0,
  cartOriginalAmt = 0,
  cartRoundOffAmt = 0,
  cartRoundOffType = 'Round Up',
  hasRoundOff = false,
  cartPayableAmt = 0,
  cartGrandTotal = 0,
  taxPercentage = 5,
  paymentMethods = [],
  selectedPaymentMethod = '',
  onSelectPaymentMethod,
  onUpdateCartQty,
  onPlaceOrder,
  isPlacingOrder = false,
  orderError = '',
  isLoadingConfig = false,
  configError = null,
  onRetryConfig = null,
  onBackToMenu,
}) {
  // Enforce independent page navigation: always open from top
  useEffect(() => {
    resetPageScroll();
  }, []);

  const displayTotal = cartPayableAmt || cartGrandTotal;

  const renderPaymentIcon = (code = '') => {
    const c = code.toLowerCase();
    if (c.includes('cash')) return <HiOutlineBanknotes size={18} />;
    if (c.includes('card')) return <HiOutlineCreditCard size={18} />;
    if (c.includes('upi') || c.includes('qr') || c.includes('phone') || c.includes('pay')) {
      return <HiOutlineDevicePhoneMobile size={18} />;
    }
    return <HiOutlineCreditCard size={18} />;
  };

  return (
    <div
      className="animate-fade-in cart-page-container"
      style={{
        maxWidth: '640px',
        margin: '0 auto',
        padding: cart.length > 0 && !isLoadingConfig && !configError ? '0 16px 140px' : '0 16px 60px',
        boxSizing: 'border-box',
      }}
    >
      {/* ── Top Navigation & Cart Header ── */}
      <div
        className="cart-header-bar"
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: '12px',
          padding: '6px 0 16px',
          marginBottom: '20px',
          borderBottom: '1.5px solid var(--border, #e2e8f0)',
          minHeight: '46px',
        }}
      >
        <button
          type="button"
          onClick={onBackToMenu}
          className="cart-back-btn"
          style={{
            background: 'var(--bg-card-subtle, #f8fafc)',
            border: '1.5px solid var(--border, #e2e8f0)',
            borderRadius: '12px',
            padding: '9px 15px',
            display: 'inline-flex',
            alignItems: 'center',
            gap: '8px',
            fontSize: '13.5px',
            fontWeight: 700,
            color: 'var(--text-main, #0f172a)',
            cursor: 'pointer',
            flexShrink: 0,
            boxShadow: '0 1px 3px rgba(0, 0, 0, 0.04)',
            transition: 'all 0.15s ease',
          }}
          title="Return to Menu"
        >
          <HiArrowLeft size={16} />
          <span>Back to Menu</span>
        </button>

        <div
          className="cart-header-title-wrap"
          style={{
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'flex-end',
            justifyContent: 'center',
            textAlign: 'right',
            minWidth: 0,
            flex: 1,
          }}
        >
          <h1
            style={{
              fontSize: '18px',
              fontWeight: 800,
              color: 'var(--text-main, #0f172a)',
              margin: 0,
              lineHeight: 1.25,
              letterSpacing: '-0.2px',
              whiteSpace: 'nowrap',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              maxWidth: '100%',
            }}
          >
            Your Order Cart
          </h1>
          <span
            style={{
              fontSize: '12px',
              fontWeight: 600,
              color: 'var(--text-muted, #64748b)',
              marginTop: '2px',
              lineHeight: 1.2,
              whiteSpace: 'nowrap',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              maxWidth: '100%',
            }}
          >
            {isTakeaway
              ? 'Takeaway • Self Pickup'
              : `${tableNameDisplay || 'Dine-In'} • ${activeOrder ? 'Adding to Table' : 'New Table Order'}`}
          </span>
        </div>
      </div>

      {/* ── Loader State While Fetching Tax, Rounding & Payment Methods via Sync Settings ── */}
      {isLoadingConfig ? (
        <div
          className="cart-loading-card animate-fade-in"
          style={{
            textAlign: 'center',
            padding: '54px 24px',
            background: '#ffffff',
            borderRadius: '20px',
            border: '1.5px solid #e2e8f0',
            boxShadow: '0 4px 16px rgba(0, 0, 0, 0.04)',
            marginTop: '12px',
          }}
        >
          <div
            className="spinner spinner-lg"
            style={{
              width: '42px',
              height: '42px',
              borderWidth: '3.5px',
              borderColor: '#e2e8f0',
              borderTopColor: '#10b981',
              margin: '0 auto 16px',
            }}
          />
          <h3 style={{ fontSize: '18px', fontWeight: 800, color: '#0f172a', marginBottom: '6px' }}>
            Loading Checkout Details...
          </h3>
          <p style={{ fontSize: '13.5px', color: '#64748b', margin: 0 }}>
            Fetching latest tax rates, rounding rules & payment methods
          </p>
        </div>
      ) : configError ? (
        /* ── API Failure Handling Error Card ── */
        <div
          className="cart-error-card animate-fade-in"
          style={{
            background: '#ffffff',
            border: '1.5px solid #fecaca',
            borderRadius: '20px',
            padding: '36px 24px',
            textAlign: 'center',
            boxShadow: '0 8px 24px rgba(220, 38, 38, 0.08)',
            marginTop: '12px',
          }}
        >
          <div
            style={{
              width: '64px',
              height: '64px',
              borderRadius: '50%',
              background: '#fef2f2',
              border: '1.5px solid #fee2e2',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              margin: '0 auto 16px',
            }}
          >
            <HiExclamationTriangle size={34} color="#dc2626" />
          </div>

          <h3 style={{ fontSize: '19px', fontWeight: 800, color: '#0f172a', marginBottom: '8px' }}>
            Unable to Load Checkout Settings
          </h3>

          <p style={{ fontSize: '14px', color: '#64748b', lineHeight: 1.5, maxWidth: '440px', margin: '0 auto 18px' }}>
            Something went wrong while retrieving your order tax, rounding, and payment configurations. To prevent incorrect billing calculations, checkout cannot proceed until these are loaded.
          </p>

          {/* Actual API & Error Details Box */}
          <div
            style={{
              background: '#f8fafc',
              border: '1px solid #e2e8f0',
              borderRadius: '12px',
              padding: '12px 16px',
              textAlign: 'left',
              maxWidth: '460px',
              margin: '0 auto 24px',
              fontSize: '13px',
            }}
          >
            <div style={{ fontWeight: 800, color: '#b91c1c', marginBottom: '6px', display: 'flex', alignItems: 'center', gap: '6px', flexWrap: 'wrap' }}>
              <span>Failed API:</span>
              <code style={{ background: '#fee2e2', color: '#991b1b', padding: '2px 8px', borderRadius: '4px', fontSize: '12px', fontWeight: 700 }}>
                {configError.api || 'Cart Config API (/api/smart-order/cart-config)'}
              </code>
            </div>
            <div style={{ color: '#475569', wordBreak: 'break-word', marginTop: '4px', lineHeight: 1.4 }}>
              <span style={{ fontWeight: 700 }}>Error Message:</span>{' '}
              <span style={{ color: '#0f172a', fontWeight: 600 }}>
                {typeof configError === 'string' ? configError : (configError.message || 'Unknown server error')}
              </span>
            </div>
          </div>

          {/* Actions: Go Back to Menu & Try Again */}
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px', maxWidth: '340px', margin: '0 auto' }}>
            <button
              type="button"
              onClick={onBackToMenu}
              className="submit-btn"
              style={{
                width: '100%',
                minHeight: '48px',
                padding: '12px 20px',
                borderRadius: '14px',
                fontSize: '15px',
                fontWeight: 700,
                background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
                color: '#ffffff',
                border: 'none',
                cursor: 'pointer',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: '8px',
                boxShadow: '0 4px 14px rgba(16, 185, 129, 0.3)',
              }}
            >
              <HiArrowLeft size={18} />
              <span>Go Back to Menu</span>
            </button>

            {onRetryConfig && (
              <button
                type="button"
                onClick={onRetryConfig}
                style={{
                  width: '100%',
                  minHeight: '44px',
                  padding: '10px 20px',
                  borderRadius: '14px',
                  fontSize: '14px',
                  fontWeight: 700,
                  background: '#f1f5f9',
                  color: '#334155',
                  border: '1.5px solid #cbd5e1',
                  cursor: 'pointer',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '8px',
                }}
              >
                <HiArrowPath size={16} />
                <span>Try Again</span>
              </button>
            )}
          </div>
        </div>
      ) : (
        <>
          {/* Takeaway Info Pill */}
          {isTakeaway && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '8px',
                padding: '10px 14px',
                background: '#ecfdf5',
                border: '1.5px solid #a7f3d0',
                borderRadius: '12px',
                color: '#065f46',
                fontSize: '13px',
                fontWeight: 700,
                marginBottom: '18px',
              }}
            >
              <HiOutlineShoppingBag size={18} color="#059669" />
              <span>Takeaway Order • Complete payment to send order directly to kitchen</span>
            </div>
          )}

          {/* Error Alert */}
          {orderError && (
            <div className="auth-alert error" style={{ marginBottom: '18px' }}>
              ⚠️ {orderError}
            </div>
          )}

          {/* Empty State */}
          {cart.length === 0 ? (
            <div
              style={{
                textAlign: 'center',
                padding: '60px 20px',
                background: '#ffffff',
                borderRadius: '20px',
                border: '1.5px dashed #cbd5e1',
              }}
            >
              <div style={{ fontSize: '48px', marginBottom: '12px', opacity: 0.6 }}>🛒</div>
              <h3 style={{ fontSize: '18px', fontWeight: 800, color: '#0f172a', marginBottom: '6px' }}>
                Your cart is currently empty
              </h3>
              <p style={{ fontSize: '13.5px', color: '#64748b', marginBottom: '22px' }}>
                Browse our menu to select delicious dishes and drinks.
              </p>
              <button
                type="button"
                onClick={onBackToMenu}
                className="submit-btn"
                style={{ maxWidth: '240px', margin: '0 auto', padding: '12px 20px', fontSize: '14.5px' }}
              >
                Browse Menu
              </button>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '18px' }}>
          {/* Cart Item Cards */}
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
            {cart.map((item) => (
              <div
                key={item.cartKey}
                style={{
                  background: '#ffffff',
                  border: '1.5px solid #e2e8f0',
                  borderRadius: '16px',
                  padding: '16px',
                  boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  gap: '12px',
                }}
              >
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontSize: '15px', fontWeight: 800, color: '#0f172a', marginBottom: '3px' }}>
                    {item.product_name}
                  </div>
                  {item.modifiers && item.modifiers.length > 0 && (
                    <div style={{ fontSize: '12px', color: '#64748b', marginBottom: '2px' }}>
                      + {item.modifiers.map((m) => m.name).join(', ')}
                    </div>
                  )}
                  {item.product_type === 'combo' && item.combo_items && (
                    <div style={{ fontSize: '12px', color: '#64748b', marginBottom: '2px' }}>
                      Combo: {item.combo_items.map((ci) => ci.name).join(', ')}
                    </div>
                  )}
                  <div style={{ fontSize: '13.5px', fontWeight: 700, color: '#059669', marginTop: '2px' }}>
                    ₹{item.unitPrice.toFixed(2)} each
                  </div>
                </div>

                {/* Qty Counter, Delete Button & Item Total */}
                <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                  <div className="qty-counter">
                    <button
                      type="button"
                      className="qty-btn"
                      onClick={() => onUpdateCartQty(item.cartKey, -1)}
                      title="Decrease"
                    >
                      −
                    </button>
                    <span className="qty-val" style={{ fontWeight: 800 }}>{item.quantity}</span>
                    <button
                      type="button"
                      className="qty-btn"
                      onClick={() => onUpdateCartQty(item.cartKey, 1)}
                      title="Increase"
                    >
                      +
                    </button>
                  </div>
                  <button
                    type="button"
                    onClick={() => onUpdateCartQty(item.cartKey, -item.quantity)}
                    title="Remove item"
                    style={{
                      background: '#fef2f2',
                      border: '1px solid #fee2e2',
                      color: '#ef4444',
                      padding: '7px',
                      borderRadius: '8px',
                      cursor: 'pointer',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      transition: 'background 0.2s',
                    }}
                  >
                    <HiTrash size={15} />
                  </button>
                  <span style={{ fontWeight: 800, fontSize: '15px', minWidth: '60px', textAlign: 'right', color: '#0f172a' }}>
                    ₹{item.total.toFixed(2)}
                  </span>
                </div>
              </div>
            ))}
          </div>

          {/* Totals & Price Breakdown Card */}
          <div
            style={{
              background: '#ffffff',
              border: '1.5px solid #e2e8f0',
              borderRadius: '16px',
              padding: '18px 20px',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
            }}
          >
            <div style={{ fontSize: '14px', fontWeight: 800, color: '#0f172a', marginBottom: '12px', paddingBottom: '8px', borderBottom: '1px solid #f1f5f9' }}>
              Bill Breakdown
            </div>
            <div className="current-order-totals">
              <div className="order-total-row">
                <span>Items Subtotal</span>
                <span>₹{cartSubtotal.toFixed(2)}</span>
              </div>
              <div className="order-total-row">
                <span>Tax ({taxPercentage}%)</span>
                <span>₹{cartTaxAmt.toFixed(2)}</span>
              </div>
              {hasRoundOff && (
                <div
                  className="order-total-row"
                  style={{
                    color: cartRoundOffAmt > 0 ? '#10b981' : '#ef4444',
                    fontWeight: 600,
                  }}
                >
                  <span>Round-Off ({cartRoundOffType || 'Round Up'})</span>
                  <span>
                    {cartRoundOffAmt > 0 ? '+' : ''}₹{cartRoundOffAmt.toFixed(2)}
                  </span>
                </div>
              )}
              <div className="order-total-row grand" style={{ marginTop: '8px', paddingTop: '8px', borderTop: '1px solid #e2e8f0' }}>
                <span style={{ fontSize: '16px', fontWeight: 800 }}>Total to Pay</span>
                <span style={{ fontSize: '18px', fontWeight: 800, color: '#059669' }}>₹{displayTotal.toFixed(2)}</span>
              </div>
            </div>
          </div>

          {/* Payment Method Selector (Only for Takeaway orders; Dine-In orders pay at the counter/table) */}
          {isTakeaway ? (
            <div
              style={{
                background: '#ffffff',
                border: '1.5px solid #e2e8f0',
                borderRadius: '16px',
                padding: '18px 20px',
                boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
              }}
            >
              <div style={{ fontWeight: 800, fontSize: '14px', color: '#0f172a', marginBottom: '12px' }}>
                Select Payment Method: <span style={{ color: '#ef4444' }}>*</span>
              </div>
              {paymentMethods.length === 0 ? (
                <div className="auth-alert error" style={{ fontSize: '13px' }}>
                  ⚠️ No payment methods are currently enabled for Smart Ordering. Please contact staff.
                </div>
              ) : (
                <div className="payment-methods-grid">
                  {paymentMethods.map((pm) => {
                    const isSelected = selectedPaymentMethod === pm.name;
                    return (
                      <div
                        key={pm.id}
                        className={`payment-method-chip ${isSelected ? 'selected' : ''}`}
                        onClick={() => onSelectPaymentMethod(pm.name)}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          gap: '8px',
                          cursor: 'pointer',
                          padding: '10px 14px',
                          borderRadius: '12px',
                          border: isSelected ? '2px solid #10b981' : '1.5px solid #e2e8f0',
                          background: isSelected ? '#ecfdf5' : '#ffffff',
                          fontWeight: isSelected ? 800 : 600,
                          transition: 'all 0.15s ease',
                        }}
                      >
                        <span style={{ display: 'flex', alignItems: 'center', color: isSelected ? '#059669' : '#64748b' }}>
                          {renderPaymentIcon(pm.code || pm.name)}
                        </span>
                        <span>{pm.name}</span>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          ) : (
            /* Dine-In Pay Later Notice */
            <div
              style={{
                background: '#f8fafc',
                border: '1.5px solid #e2e8f0',
                borderRadius: '16px',
                padding: '16px 20px',
                boxShadow: '0 2px 8px rgba(0, 0, 0, 0.03)',
                display: 'flex',
                alignItems: 'center',
                gap: '14px',
              }}
            >
              <div
                style={{
                  width: '40px',
                  height: '40px',
                  borderRadius: '12px',
                  background: '#ecfdf5',
                  border: '1.5px solid #a7f3d0',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                  fontSize: '20px',
                }}
              >
                🧾
              </div>
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontWeight: 800, fontSize: '14px', color: '#0f172a', marginBottom: '2px' }}>
                  Pay After Dining
                </div>
                <div style={{ fontSize: '12.5px', color: '#64748b', lineHeight: 1.4 }}>
                  Your order is sent directly to the kitchen. You can settle the payment with restaurant staff after your meal.
                </div>
              </div>
            </div>
          )}
        </div>
          )}
        </>
      )}

      {/* ── Fixed Place Order CTA Button above Bottom Navigation Menu (Portaled directly to document.body) ── */}
      {cart.length > 0 && !isLoadingConfig && !configError && typeof document !== 'undefined' && createPortal(
        <div className="fixed-cart-action-wrapper">
          <button
            type="button"
            className="fixed-cart-action-btn animate-floating-bar"
            disabled={cart.length === 0 || isPlacingOrder || (isTakeaway && (paymentMethods.length === 0 || !selectedPaymentMethod))}
            onClick={onPlaceOrder}
            title={isTakeaway ? 'Pay & Complete Order' : 'Place Table Order'}
          >
            {isPlacingOrder ? (
              <>
                <span className="spinner"></span>
                <span>{isTakeaway ? 'Completing Payment…' : 'Sending Order to Kitchen…'}</span>
              </>
            ) : isTakeaway ? (
              <>
                <HiOutlineCreditCard size={20} />
                <span>Pay & Complete Order • ₹{displayTotal.toFixed(2)}</span>
              </>
            ) : activeOrder ? (
              <span>Add to Table Order • ₹{displayTotal.toFixed(2)}</span>
            ) : (
              <span>Place Table Order • ₹{displayTotal.toFixed(2)}</span>
            )}
          </button>
        </div>,
        document.body
      )}
    </div>
  );
}
