import React from 'react';
import { LayoutGrid, ShoppingBag, User } from 'lucide-react';

interface BottomNavProps {
  currentView: string;
  cartItemCount?: number;
  hasActiveOrder?: boolean;
  onNavigateMenu: () => void;
  onNavigateCart: () => void;
  onNavigateAccount: () => void;
}

export const BottomNav: React.FC<BottomNavProps> = ({
  currentView,
  cartItemCount = 0,
  hasActiveOrder = false,
  onNavigateMenu,
  onNavigateCart,
  onNavigateAccount,
}) => {
  const isMenu =
    currentView === 'menu' || currentView === 'menu_continue' || currentView === 'table_available';
  const isCart = currentView === 'current_order' || currentView === 'cart';
  const isAccount = currentView === 'account';

  return (
    <nav className="bottom-nav-container">
      <div className="bottom-nav-bar">
        {/* 1. Menu Tab */}
        <button
          className={`bottom-nav-btn ${isMenu ? 'active' : ''}`}
          onClick={onNavigateMenu}
          title="Food Menu"
        >
          <div className="bottom-nav-icon-wrap">
            <LayoutGrid size={20} />
          </div>
          <span className="bottom-nav-label">Menu</span>
        </button>

        {/* 2. Cart / Current Order Tab */}
        <button
          className={`bottom-nav-btn ${isCart ? 'active' : ''}`}
          onClick={onNavigateCart}
          title="Current Order / Cart"
        >
          <div className="bottom-nav-icon-wrap">
            <ShoppingBag size={20} />
            {/* Badge for items in cart */}
            {cartItemCount > 0 && (
              <span className="bottom-nav-badge animate-scale">
                {cartItemCount}
              </span>
            )}
            {/* Dot for active live table order when cart is 0 */}
            {cartItemCount === 0 && hasActiveOrder && (
              <span className="bottom-nav-live-dot" />
            )}
          </div>
          <span className="bottom-nav-label">
            {hasActiveOrder && cartItemCount === 0 ? 'Order' : 'Cart'}
          </span>
        </button>

        {/* 3. Account Tab */}
        <button
          className={`bottom-nav-btn ${isAccount ? 'active' : ''}`}
          onClick={onNavigateAccount}
          title="Account / Profile"
        >
          <div className="bottom-nav-icon-wrap">
            <User size={20} />
          </div>
          <span className="bottom-nav-label">Account</span>
        </button>
      </div>
    </nav>
  );
};

export default BottomNav;
