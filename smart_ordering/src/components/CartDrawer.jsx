import React from 'react';
import {
  HiXMark,
  HiOutlineCreditCard,
  HiOutlineBanknotes,
  HiOutlineDevicePhoneMobile,
  HiOutlineShoppingBag,
} from 'react-icons/hi2';

export default function CartDrawer({
  isTakeaway = false,
  tableNameDisplay,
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
  onClose,
}) {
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
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        <div className="modal-sheet-header">
          <div>
            <h3 className="modal-sheet-title">Your Order Cart</h3>
            <span style={{ fontSize: '12px', color: 'var(--text-muted)' }}>
              {isTakeaway
                ? 'Takeaway Order · Self Pickup'
                : `${tableNameDisplay} · ${activeOrder ? 'Adding to Table Order' : 'New Table Session'}`}
            </span>
          </div>
          <button
            style={{
              background: '#f1f5f9',
              border: 'none',
              borderRadius: '50%',
              width: '32px',
              height: '32px',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              cursor: 'pointer',
              color: '#64748b',
            }}
            onClick={onClose}
            aria-label="Close Cart"
          >
            <HiXMark size={20} />
          </button>
        </div>

        <div className="modal-sheet-body">
          {isTakeaway && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '8px',
                padding: '8px 12px',
                background: '#ecfdf5',
                border: '1px solid #a7f3d0',
                borderRadius: '10px',
                color: '#065f46',
                fontSize: '12.5px',
                fontWeight: 700,
                marginBottom: '14px',
              }}
            >
              <HiOutlineShoppingBag size={18} color="#059669" />
              <span>Takeaway Order · Will be marked Completed on Card Payment</span>
            </div>
          )}

          {orderError && <div className="auth-alert error">⚠️ {orderError}</div>}

          {cart.length === 0 ? (
            <p style={{ textAlign: 'center', padding: '30px', color: 'var(--text-muted)' }}>
              Your cart is empty.
            </p>
          ) : (
            <div>
              {/* Cart Items */}
              <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
                {cart.map((item) => (
                  <div key={item.cartKey} className="order-item-row">
                    <div>
                      <div className="order-item-name">{item.product_name}</div>
                      {item.modifiers && item.modifiers.length > 0 && (
                        <div className="order-item-meta">
                          + {item.modifiers.map((m) => m.name).join(', ')}
                        </div>
                      )}
                      {item.product_type === 'combo' && item.combo_items && (
                        <div className="order-item-meta">
                          Combo: {item.combo_items.map((ci) => ci.name).join(', ')}
                        </div>
                      )}
                      <div style={{ fontSize: '13px', fontWeight: 700, color: 'var(--primary-hover)', marginTop: '2px' }}>
                        ₹{item.unitPrice.toFixed(2)} each
                      </div>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                      <div className="qty-counter">
                        <button className="qty-btn" onClick={() => onUpdateCartQty(item.cartKey, -1)}>
                          −
                        </button>
                        <span className="qty-val">{item.quantity}</span>
                        <button className="qty-btn" onClick={() => onUpdateCartQty(item.cartKey, 1)}>
                          +
                        </button>
                      </div>
                      <span style={{ fontWeight: 800, fontSize: '14px' }}>₹{item.total.toFixed(2)}</span>
                    </div>
                  </div>
                ))}
              </div>

              {/* Summary Totals — Exact POS Calculations */}
              <div className="current-order-totals" style={{ marginTop: '16px' }}>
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
                <div className="order-total-row grand">
                  <span>Total to Pay</span>
                  <span>₹{displayTotal.toFixed(2)}</span>
                </div>
              </div>

              {/* PAYMENT METHOD SELECTION (Only for Takeaway) */}
              {isTakeaway && (
                <div style={{ marginTop: '20px' }}>
                  <div style={{ fontWeight: 700, fontSize: '14px', color: 'var(--text-main)', marginBottom: '8px' }}>
                    Select Payment Method:
                  </div>
                  {paymentMethods.length === 0 ? (
                    <div className="auth-alert error" style={{ marginTop: '8px' }}>
                      ⚠️ No payment methods are currently enabled for Smart Ordering. Please contact restaurant staff.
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
                            style={{ display: 'flex', alignItems: 'center', gap: '8px', cursor: 'pointer' }}
                          >
                            <span style={{ display: 'flex', alignItems: 'center', color: isSelected ? 'var(--primary)' : 'var(--text-muted)' }}>
                              {renderPaymentIcon(pm.code || pm.name)}
                            </span>
                            <span>{pm.name}</span>
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </div>

        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            disabled={cart.length === 0 || isPlacingOrder || (isTakeaway && (paymentMethods.length === 0 || !selectedPaymentMethod))}
            onClick={onPlaceOrder}
            style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px' }}
          >
            {isPlacingOrder ? (
              <>
                <span className="spinner"></span>
                <span>{isTakeaway ? 'Completing Card Payment…' : 'Sending Order to Kitchen…'}</span>
              </>
            ) : isTakeaway ? (
              <>
                <HiOutlineCreditCard size={18} />
                <span>Pay & Complete Order · ₹{displayTotal.toFixed(2)}</span>
              </>
            ) : activeOrder ? (
              `Add to Table Order · ₹${displayTotal.toFixed(2)}`
            ) : (
              `Place Table Order · ₹${displayTotal.toFixed(2)}`
            )}
          </button>
        </div>
      </div>
    </div>
  );
}
