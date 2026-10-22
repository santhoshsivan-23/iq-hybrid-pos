import React from 'react';
import { ShoppingBag, ArrowRight } from 'lucide-react';

interface FloatingCartBarProps {
  cartItemCount?: number;
  cartGrandTotal?: number;
  hasActiveOrder?: boolean;
  onOpenCart: () => void;
}

export const FloatingCartBar: React.FC<FloatingCartBarProps> = ({
  cartItemCount = 0,
  cartGrandTotal = 0,
  hasActiveOrder = false,
  onOpenCart,
}) => {
  if (cartItemCount === 0) return null;

  return (
    <div className="floating-cart-bar" onClick={onOpenCart} role="button" tabIndex={0}>
      <div className="cart-bar-info">
        <div className="cart-bar-badge">{cartItemCount}</div>
        <div className="cart-bar-label">
          {hasActiveOrder ? 'Adding to Table Order' : 'Items in Cart'}
        </div>
      </div>
      <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
        <span className="cart-bar-total">₹{cartGrandTotal.toFixed(2)}</span>
        <span style={{ fontSize: '13px', fontWeight: 800, display: 'flex', alignItems: 'center', gap: '4px' }}>
          View Cart <ArrowRight size={15} />
        </span>
      </div>
    </div>
  );
};

export default FloatingCartBar;
