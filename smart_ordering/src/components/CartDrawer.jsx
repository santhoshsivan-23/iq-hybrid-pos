import React, { useState } from 'react';
import {
  HiXMark,
  HiOutlineCreditCard,
  HiOutlineBanknotes,
  HiOutlineDevicePhoneMobile,
  HiOutlineShoppingBag,
  HiOutlineInformationCircle,
} from 'react-icons/hi2';
import { FaTrashCan, FaMinus, FaPlus } from 'react-icons/fa6';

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
  taxGroupName = null,
  cartTaxBreakdown = [],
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
  const [showTaxModal, setShowTaxModal] = useState(false);
  const hasGroupTaxPopup = Boolean(taxGroupName && Array.isArray(cartTaxBreakdown) && cartTaxBreakdown.length > 0);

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
                  <div
                    key={item.cartKey}
                    style={{
                      background: '#ffffff',
                      border: '1.5px solid #e2e8f0',
                      borderRadius: '16px',
                      padding: '12px 14px',
                      boxShadow: '0 2px 8px rgba(0, 0, 0, 0.03)',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: '12px',
                    }}
                  >
                    {/* Left Side: Product Name, Modifiers/Combos & Unit Price */}
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div className="order-item-name" style={{ fontSize: '15px', fontWeight: 700, color: '#0f172a', lineHeight: 1.3 }}>
                        {item.product_name}
                      </div>
                      {item.modifiers && item.modifiers.length > 0 && (
                        <div className="order-item-meta" style={{ fontSize: '11.5px', color: '#64748b', marginTop: '2px' }}>
                          + {item.modifiers.map((m) => m.name).join(', ')}
                        </div>
                      )}
                      {item.product_type === 'combo' && item.combo_items && (
                        <div className="order-item-meta" style={{ fontSize: '11.5px', color: '#64748b', marginTop: '2px' }}>
                          Combo: {item.combo_items.map((ci) => ci.name).join(', ')}
                        </div>
                      )}
                      <div style={{ fontSize: '13px', fontWeight: 600, color: '#059669', marginTop: '3px' }}>
                        ₹{item.unitPrice.toFixed(2)} each
                      </div>
                    </div>

                    {/* Mild vertical divider line on left side of + and - buttons & price controls */}
                    <div
                      style={{
                        width: '1px',
                        height: '54px',
                        background: '#e2e8f0',
                        margin: '0 6px',
                        flexShrink: 0,
                      }}
                    />

                    {/* Right Side: Total Price & Delete icon ABOVE, + and - Stepper Pill BELOW */}
                    <div
                      style={{
                        display: 'flex',
                        flexDirection: 'column',
                        width: '115px',
                        gap: '6px',
                        flexShrink: 0,
                      }}
                    >
                      {/* Top Row: Total Price and Delete Icon */}
                      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: '8px', width: '100%' }}>
                        <span style={{ fontWeight: 800, fontSize: '14.5px', color: '#0f172a', letterSpacing: '-0.2px', lineHeight: 1 }}>
                          ₹{item.total.toFixed(2)}
                        </span>
                        <button
                          type="button"
                          onClick={() => onUpdateCartQty(item.cartKey, -item.quantity)}
                          title="Remove item"
                          style={{
                            width: '26px',
                            height: '26px',
                            background: '#feecee',
                            border: 'none',
                            color: '#fc3842',
                            borderRadius: '7px',
                            cursor: 'pointer',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            transition: 'all 0.15s ease',
                            padding: 0,
                            flexShrink: 0,
                          }}
                        >
                          <FaTrashCan size={12} />
                        </button>
                      </div>

                      {/* Bottom Row: + and - buttons in rounded mint pill */}
                      <div
                        className="qty-counter"
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          width: '100%',
                          height: '30px',
                          background: '#f1fcf6',
                          border: '1.2px solid #a7f3d0',
                          borderRadius: '9999px',
                          padding: '2px',
                          boxShadow: 'none',
                          boxSizing: 'border-box',
                        }}
                      >
                        <button
                          type="button"
                          className="qty-btn"
                          onClick={() => onUpdateCartQty(item.cartKey, -1)}
                          title="Decrease quantity"
                          style={{
                            background: 'transparent',
                            border: 'none',
                            color: '#065f46',
                            width: '24px',
                            height: '24px',
                            cursor: 'pointer',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            borderRadius: '50%',
                            padding: 0,
                            flexShrink: 0,
                          }}
                        >
                          <FaMinus size={10} />
                        </button>
                        <span
                          className="qty-val"
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            flex: 1,
                            height: '24px',
                            background: '#ddf9ea',
                            borderRadius: '6px',
                            fontWeight: 800,
                            fontSize: '13px',
                            color: '#065f46',
                            textAlign: 'center',
                            margin: '0 2px',
                            lineHeight: 1,
                          }}
                        >
                          {item.quantity}
                        </span>
                        <button
                          type="button"
                          className="qty-btn"
                          onClick={() => onUpdateCartQty(item.cartKey, 1)}
                          title="Increase quantity"
                          style={{
                            background: 'transparent',
                            border: 'none',
                            color: '#065f46',
                            width: '24px',
                            height: '24px',
                            cursor: 'pointer',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            borderRadius: '50%',
                            padding: 0,
                            flexShrink: 0,
                          }}
                        >
                          <FaPlus size={10} />
                        </button>
                      </div>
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
                {hasGroupTaxPopup ? (
                  <button
                    type="button"
                    className="order-total-row"
                    onClick={() => setShowTaxModal(true)}
                    style={{
                      width: '100%',
                      background: 'transparent',
                      border: 'none',
                      padding: '4px 0',
                      cursor: 'pointer',
                      textAlign: 'left',
                    }}
                  >
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', color: '#059669', fontWeight: 700, textDecoration: 'underline', textUnderlineOffset: '2px' }}>
                      <span>{taxGroupName} ({taxPercentage}%)</span>
                      <HiOutlineInformationCircle size={15} />
                    </span>
                    <span>₹{cartTaxAmt.toFixed(2)}</span>
                  </button>
                ) : (
                  <div className="order-total-row">
                    <span>Tax ({taxPercentage}%)</span>
                    <span>₹{cartTaxAmt.toFixed(2)}</span>
                  </div>
                )}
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
            </div>
          )}
        </div>

        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            disabled={cart.length === 0 || isPlacingOrder || (isTakeaway && paymentMethods.length === 0)}
            onClick={onPlaceOrder}
            style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px' }}
          >
            {isPlacingOrder ? (
              <>
                <span className="spinner"></span>
                <span>{isTakeaway ? 'Completing Payment…' : 'Sending Order to Kitchen…'}</span>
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

      {showTaxModal && hasGroupTaxPopup && (
        <div
          className="modal-overlay"
          style={{ zIndex: 1100 }}
          onClick={() => setShowTaxModal(false)}
        >
          <div
            className="modal-sheet"
            style={{ maxWidth: '360px', borderRadius: '18px', padding: '18px' }}
            onClick={(e) => e.stopPropagation()}
          >
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '12px' }}>
              <strong style={{ fontSize: '15px', color: '#0f172a' }}>{taxGroupName} Breakdown</strong>
              <button
                type="button"
                onClick={() => setShowTaxModal(false)}
                style={{ background: 'none', border: 'none', fontSize: '20px', lineHeight: 1, cursor: 'pointer', color: '#64748b' }}
              >
                ×
              </button>
            </div>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
              {cartTaxBreakdown.map((t, idx) => (
                <div
                  key={`${t.tax_id || idx}_${t.name}`}
                  style={{ display: 'flex', justifyContent: 'space-between', fontSize: '14px', color: '#334155' }}
                >
                  <span>{t.name} ({parseFloat(Number(t.percentage || 0).toFixed(4))}%)</span>
                  <strong>+ ₹{Number(t.tax_amount || 0).toFixed(2)}</strong>
                </div>
              ))}
              <div style={{ borderTop: '1px solid #e2e8f0', paddingTop: '8px', marginTop: '4px', display: 'flex', justifyContent: 'space-between', fontWeight: 700, fontSize: '14px', color: '#059669' }}>
                <span>Total {taxGroupName} ({taxPercentage}%)</span>
                <span>+ ₹{cartTaxAmt.toFixed(2)}</span>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
