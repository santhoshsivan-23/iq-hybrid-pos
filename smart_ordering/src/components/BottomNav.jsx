import React from 'react';

export default function BottomNav({
  currentView,
  cartItemCount = 0,
  hasActiveOrder = false,
  onNavigateMenu,
  onNavigateCart,
  onNavigateOrders,
  onNavigateAccount,
}) {
  const isMenu = currentView === 'menu' || currentView === 'menu_continue' || currentView === 'table_available';
  const isCart = currentView === 'current_order' || currentView === 'cart';
  const isOrders = currentView === 'orders' || currentView === 'order_history';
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
            <svg
              className="bottom-nav-svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <rect x="3" y="3" width="7" height="7" rx="2" />
              <rect x="14" y="3" width="7" height="7" rx="2" />
              <rect x="14" y="14" width="7" height="7" rx="2" />
              <rect x="3" y="14" width="7" height="7" rx="2" />
            </svg>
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
            <svg
              className="bottom-nav-svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M6 2L3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4z" />
              <line x1="3" y1="6" x2="21" y2="6" />
              <path d="M16 10a4 4 0 0 1-8 0" />
            </svg>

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

        {/* 3. Orders Tab */}
        <button
          className={`bottom-nav-btn ${isOrders ? 'active' : ''}`}
          onClick={onNavigateOrders}
          title="Order History"
        >
          <div className="bottom-nav-icon-wrap">
            <svg
              className="bottom-nav-svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
              <polyline points="14 2 14 8 20 8" />
              <line x1="16" y1="13" x2="8" y2="13" />
              <line x1="16" y1="17" x2="8" y2="17" />
              <line x1="10" y1="9" x2="8" y2="9" />
            </svg>
          </div>
          <span className="bottom-nav-label">Orders</span>
        </button>

        {/* 4. Account Tab */}
        <button
          className={`bottom-nav-btn ${isAccount ? 'active' : ''}`}
          onClick={onNavigateAccount}
          title="Account / Profile"
        >
          <div className="bottom-nav-icon-wrap">
            <svg
              className="bottom-nav-svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2" />
              <circle cx="12" cy="7" r="4" />
            </svg>
          </div>
          <span className="bottom-nav-label">Account</span>
        </button>
      </div>
    </nav>
  );
}
