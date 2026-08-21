import React from 'react';

export default function FloatingCartBar({
  cartItemCount = 0,
  cartGrandTotal = 0,
  hasActiveOrder = false,
  onOpenCart,
}) {
  if (cartItemCount === 0) return null;

  return (
    <div className="floating-cart-bar" onClick={onOpenCart}>
      <div className="cart-bar-info">
        <div className="cart-bar-badge">{cartItemCount}</div>
        <div className="cart-bar-label">
          {hasActiveOrder ? 'Adding to Table Order' : 'Items in Cart'}
        </div>
      </div>
      <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
        <span className="cart-bar-total">₹{cartGrandTotal.toFixed(2)}</span>
        <span style={{ fontSize: '13px', fontWeight: 800 }}>View Cart →</span>
      </div>
    </div>
  );
}
