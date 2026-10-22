import React from 'react';
import { Order, PaymentMethod } from '@/types';
import { CartItem } from '../context/CartContext';
import { X, CreditCard, Banknote, Smartphone, AlertCircle } from 'lucide-react';

interface CartDrawerProps {
  tableNameDisplay: string;
  activeOrder: Order | null;
  cart: CartItem[];
  cartSubtotal: number;
  cartTaxAmt: number;
  cartGrandTotal: number;
  taxPercentage: number;
  paymentMethods: PaymentMethod[];
  selectedPaymentMethod: string;
  onSelectPaymentMethod: (method: string) => void;
  onUpdateCartQty: (cartKey: string, delta: number) => void;
  onPlaceOrder: () => void;
  isPlacingOrder: boolean;
  orderError: string | null;
  onClose: () => void;
}

function getPaymentIcon(code = '') {
  const c = code.toLowerCase();
  if (c.includes('cash')) return <Banknote size={18} />;
  if (c.includes('upi') || c.includes('qr')) return <Smartphone size={18} />;
  return <CreditCard size={18} />;
}

export const CartDrawer: React.FC<CartDrawerProps> = ({
  tableNameDisplay,
  activeOrder,
  cart = [],
  cartSubtotal = 0,
  cartTaxAmt = 0,
  cartGrandTotal = 0,
  taxPercentage = 5,
  paymentMethods = [],
  selectedPaymentMethod = '',
  onSelectPaymentMethod,
  onUpdateCartQty,
  onPlaceOrder,
  isPlacingOrder = false,
  orderError = null,
  onClose,
}) => {
  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        {/* Header */}
        <div className="modal-sheet-header">
          <div>
            <h3 className="modal-sheet-title">Your Order Cart</h3>
            <span style={{ fontSize: '12px', color: 'var(--text-muted)' }}>
              {tableNameDisplay} · {activeOrder ? 'Adding to Table Order' : 'New Table Session'}
            </span>
          </div>
          <button
            style={{
              background: 'none',
              border: 'none',
              padding: '6px',
              cursor: 'pointer',
              color: 'var(--text-muted)',
              borderRadius: '50%',
            }}
            onClick={onClose}
            aria-label="Close"
          >
            <X size={20} />
          </button>
        </div>

        {/* Body */}
        <div className="modal-sheet-body" style={{ maxHeight: '65vh', overflowY: 'auto' }}>
          {orderError && (
            <div className="auth-alert error" style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '14px' }}>
              <AlertCircle size={18} />
              <span>{orderError}</span>
            </div>
          )}

          {cart.length === 0 ? (
            <div style={{ textAlign: 'center', padding: '40px 20px', color: 'var(--text-muted)' }}>
              <span style={{ fontSize: '36px', display: 'block', marginBottom: '8px' }}>🛒</span>
              <p style={{ fontWeight: 600, fontSize: '15px' }}>Your cart is empty.</p>
              <p style={{ fontSize: '13px', marginTop: '4px' }}>Browse the menu to add delicious dishes.</p>
            </div>
          ) : (
            <div>
              {/* Cart Items List */}
              <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
                {cart.map((item) => (
                  <div key={item.cartKey} className="order-item-row">
                    <div style={{ flex: 1, paddingRight: '8px' }}>
                      <div className="order-item-name">{item.product_name}</div>
                      {item.modifiers && item.modifiers.length > 0 && (
                        <div className="order-item-meta">
                          + {item.modifiers.map((m) => m.name).join(', ')}
                        </div>
                      )}
                      {item.product_type?.toLowerCase() === 'combo' && item.combo_items && (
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
                      <span style={{ fontWeight: 800, fontSize: '14px', minWidth: '60px', textAlign: 'right' }}>
                        ₹{item.total.toFixed(2)}
                      </span>
                    </div>
                  </div>
                ))}
              </div>

              {/* Summary Totals */}
              <div className="current-order-totals" style={{ marginTop: '18px' }}>
                <div className="order-total-row">
                  <span>Items Subtotal</span>
                  <span>₹{cartSubtotal.toFixed(2)}</span>
                </div>
                <div className="order-total-row">
                  <span>Tax ({taxPercentage}%)</span>
                  <span>₹{cartTaxAmt.toFixed(2)}</span>
                </div>
                <div className="order-total-row grand">
                  <span>Total to Pay</span>
                  <span>₹{cartGrandTotal.toFixed(2)}</span>
                </div>
              </div>

              {/* PAYMENT METHOD SELECTION */}
              <div style={{ marginTop: '20px' }}>
                <div style={{ fontWeight: 700, fontSize: '14px', color: 'var(--text-main)', marginBottom: '10px' }}>
                  Select Payment Method:
                </div>
                <div className="payment-methods-grid">
                  {paymentMethods.map((pm) => (
                    <div
                      key={pm.id}
                      className={`payment-method-chip ${selectedPaymentMethod === pm.name ? 'selected' : ''}`}
                      onClick={() => onSelectPaymentMethod(pm.name)}
                    >
                      <span>{getPaymentIcon(pm.code)}</span>
                      <span>{pm.name}</span>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}
        </div>

        {/* Footer Button */}
        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            disabled={cart.length === 0 || isPlacingOrder}
            onClick={onPlaceOrder}
          >
            {isPlacingOrder ? (
              <>
                <span className="spinner"></span>
                <span>Sending Order to Kitchen…</span>
              </>
            ) : activeOrder ? (
              `Add to Table Order · ₹${cartGrandTotal.toFixed(2)}`
            ) : (
              `Place Table Order · ₹${cartGrandTotal.toFixed(2)}`
            )}
          </button>
        </div>
      </div>
    </div>
  );
};

export default CartDrawer;
