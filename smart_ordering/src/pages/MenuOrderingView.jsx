import React, { useEffect } from 'react';
import { createPortal } from 'react-dom';
import { HiMagnifyingGlass, HiXMark, HiShoppingCart, HiExclamationTriangle } from 'react-icons/hi2';
import { resetPageScroll } from '../utils/scroll';
import CategoryBar from '../components/CategoryBar';
import ProductGrid from '../components/ProductGrid';
import ProductCard from '../components/ProductCard';
import BannerCarousel from '../components/BannerCarousel';

export default function MenuOrderingView({
  activeOrder,
  config = null,
  banners = [],
  categories = [],
  selectedCategory = 'all',
  onSelectCategory,
  groupedProducts = [],
  isLoadingProducts = false,
  isLoadingMore = false,
  hasMore = false,
  searchQuery = '',
  onSearchChange,
  searchResults = [],
  isSearching = false,
  getProductCartQty,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
  onViewActiveOrder,
  cartCount = 0,
  cartTotal = 0,
  onViewCart,
  observerTargetRef,
  menuError = '',
  onRetryMenu,
}) {
  const isSearchActive = searchQuery.trim().length > 0;
  const productLayout = config?.product_layout || 'layout_1';
  const headlineLines = [
    {
      key: 'heading_1',
      className: 'menu-headline-1',
      text: typeof config?.heading_1 === 'string' ? config.heading_1.trim() : '',
      color: config?.color_1 || '#111827',
    },
    {
      key: 'heading_2',
      className: 'menu-headline-2',
      text: typeof config?.heading_2 === 'string' ? config.heading_2.trim() : '',
      color: config?.color_2 || '#16a34a',
    },
  ].filter((line) => line.text.length > 0);
  const hasBanners = Array.isArray(banners) && banners.length > 0;

  // Enforce independent page navigation: always open from top
  useEffect(() => {
    resetPageScroll();
  }, []);

  // ── Initial Loading State: ONLY show loader (no search, no categories, no banners) ──
  if (isLoadingProducts && groupedProducts.length === 0 && !menuError) {
    return (
      <div
        className="animate-fade-in menu-loading-container"
        style={{
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'center',
          justifyContent: 'center',
          minHeight: '65vh',
          textAlign: 'center',
          padding: '60px 20px',
        }}
      >
        <div className="spinner-primary" style={{ width: '42px', height: '42px', borderWidth: '3.5px' }}></div>
        <p style={{ marginTop: '16px', fontSize: '15px', fontWeight: 600, color: 'var(--text-muted, #64748b)' }}>
          Loading menu…
        </p>
      </div>
    );
  }

  // ── Network / Server Error State: Show dedicated Network Error screen ──
  if (menuError && groupedProducts.length === 0) {
    return (
      <div
        className="animate-fade-in menu-error-container"
        style={{
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'center',
          justifyContent: 'center',
          minHeight: '65vh',
          textAlign: 'center',
          padding: '40px 24px',
          maxWidth: '460px',
          margin: '0 auto',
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
            color: '#dc2626',
            marginBottom: '16px',
          }}
        >
          <HiExclamationTriangle size={34} />
        </div>

        <h3 style={{ fontSize: '20px', fontWeight: 800, color: '#0f172a', marginBottom: '8px' }}>
          Network Error
        </h3>

        <p style={{ fontSize: '14.5px', color: '#64748b', lineHeight: 1.5, marginBottom: '22px' }}>
          Unable to connect to the restaurant server. Please check your internet connection and try again.
        </p>

        {onRetryMenu && (
          <button
            type="button"
            onClick={onRetryMenu}
            className="submit-btn"
            style={{
              padding: '12px 28px',
              borderRadius: '12px',
              fontWeight: 700,
              fontSize: '14.5px',
              background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
              color: '#ffffff',
              border: 'none',
              cursor: 'pointer',
              boxShadow: '0 4px 14px rgba(16, 185, 129, 0.3)',
            }}
          >
            Try Again
          </button>
        )}
      </div>
    );
  }

  return (
    <div
      className="animate-fade-in menu-ordering-view"
      style={{
        paddingBottom: cartCount > 0 ? '70px' : '0px',
        transition: 'padding-bottom 0.2s ease',
      }}
    >
      {/* Active Table Order Banner when adding more items */}
      {activeOrder && (
        <div className="continue-banner" style={{ marginBottom: '14px' }}>
          <div className="continue-banner-info">
            Active Table Order <strong>#{activeOrder.order_number}</strong> (₹{activeOrder.grand_total})
          </div>
          <button
            type="button"
            className="btn-view-active-order"
            onClick={onViewActiveOrder}
          >
            View Current Order
          </button>
        </div>
      )}

      {/* ── TOP HERO SECTION: CONFIGURED HEADLINES & UPLOADED BANNERS ── */}
      {(headlineLines.length > 0 || hasBanners) && (
        <div
          className="collapsible-hero-section expanded"
          style={{
            paddingTop: activeOrder ? '0px' : '12px',
            maxHeight: 'none',
          }}
        >
          {headlineLines.length > 0 && (
            <div className="menu-headline-wrapper" style={{ marginBottom: '14px', lineHeight: 1.15 }}>
              {headlineLines.map((line) => (
                <span
                  key={line.key}
                  className={line.className}
                  style={{
                    display: 'block',
                    fontSize: '30px',
                    fontWeight: 900,
                    letterSpacing: '-0.6px',
                    color: line.color,
                    transition: 'color 0.2s ease',
                  }}
                >
                  {line.text}
                </span>
              ))}
            </div>
          )}

          {hasBanners && (
            <div className="menu-banner-carousel-wrapper" style={{ marginBottom: '12px' }}>
              <BannerCarousel banners={banners} />
            </div>
          )}
        </div>
      )}

      {/* ── STICKY SEARCH & CATEGORY BAR ── */}
      <div className="sticky-menu-controls">
        {/* Product Search Bar */}
        <div style={{ position: 'relative', display: 'flex', alignItems: 'center', marginBottom: '10px' }}>
          <HiMagnifyingGlass
            size={19}
            style={{
              position: 'absolute',
              left: '16px',
              color: 'var(--text-muted, #94a3b8)',
              pointerEvents: 'none',
            }}
          />
          <input
            type="text"
            placeholder="Search for food, cuisine…"
            className="form-input"
            style={{
              padding: '12px 42px 12px 44px',
              fontSize: '14.5px',
              borderRadius: '999px',
              background: '#ffffff',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
              border: '1.5px solid #e2e8f0',
              width: '100%',
              outline: 'none',
            }}
            value={searchQuery}
            onChange={(e) => onSearchChange(e.target.value)}
          />
          {searchQuery && (
            <button
              type="button"
              aria-label="Clear search"
              style={{
                position: 'absolute',
                right: '12px',
                top: '50%',
                transform: 'translateY(-50%)',
                background: '#f1f5f9',
                border: 'none',
                borderRadius: '50%',
                width: '24px',
                height: '24px',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                cursor: 'pointer',
                color: '#64748b',
                padding: 0,
              }}
              onClick={() => onSearchChange('')}
            >
              <HiXMark size={14} />
            </button>
          )}
        </div>

        {/* 6.3 Category Section (Shows only category names without images) */}
        {!isSearchActive && (
          <div style={{ marginTop: '4px' }}>
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '8px', padding: '0 2px' }}>
              <span style={{ fontSize: '15px', fontWeight: 800, color: '#0f172a' }}>Categories</span>
              {selectedCategory !== 'all' && (
                <button
                  type="button"
                  onClick={() => onSelectCategory('all')}
                  style={{
                    background: 'none',
                    border: 'none',
                    color: '#059669',
                    fontSize: '12.5px',
                    fontWeight: 700,
                    cursor: 'pointer',
                  }}
                >
                  See All
                </button>
              )}
            </div>
            <CategoryBar
              categories={categories}
              selectedCategory={selectedCategory}
              onSelectCategory={onSelectCategory}
            />
          </div>
        )}
      </div>

      {/* ── 6.4 PRODUCT DISPLAY / SEARCH RESULTS ── */}
      {isSearchActive ? (
        /* Search Results View */
        <div>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '14px', padding: '0 4px' }}>
            <h3 style={{ fontSize: '16px', fontWeight: 800, color: 'var(--text-main)' }}>
              Search Results for "{searchQuery}"
            </h3>
            <span style={{ fontSize: '12.5px', color: 'var(--text-muted)', fontWeight: 600 }}>
              {searchResults.length} item{searchResults.length === 1 ? '' : 's'} found
            </span>
          </div>

          {isSearching ? (
            <div style={{ textAlign: 'center', padding: '50px 0' }}>
              <div className="spinner-primary"></div>
              <p style={{ marginTop: '10px', fontSize: '13.5px', color: 'var(--text-muted)' }}>Searching menu…</p>
            </div>
          ) : searchResults.length === 0 ? (
            <div style={{ textAlign: 'center', padding: '50px 20px', background: 'white', borderRadius: '16px', border: '1px solid var(--border)' }}>
              <span style={{ fontSize: '36px' }}>🔍</span>
              <h4 style={{ fontSize: '16px', fontWeight: 800, color: 'var(--text-main)', marginTop: '8px' }}>No dishes matched your search</h4>
              <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginTop: '4px' }}>Try searching by item name or category.</p>
              <button
                className="category-pill active"
                style={{ marginTop: '16px' }}
                onClick={() => onSearchChange('')}
              >
                Clear Search
              </button>
            </div>
          ) : (
            <div className={`product-grid ${productLayout === 'layout_2' ? 'layout-2-grid' : 'layout-1-list'}`}>
              {searchResults.map((prod) => (
                <ProductCard
                  key={prod.id}
                  product={prod}
                  layout={productLayout}
                  qtyInCart={getProductCartQty(prod.id)}
                  onAddToCart={onAddToCart}
                  onUpdateCartQty={onUpdateCartQty}
                  onOpenModifierModal={onOpenModifierModal}
                  onOpenComboModal={onOpenComboModal}
                />
              ))}
            </div>
          )}
        </div>
      ) : (
        /* Standard Categories & 20-Product Infinite Scroll Grid */
        <ProductGrid
          groupedProducts={groupedProducts}
          selectedCategory={selectedCategory}
          isLoadingProducts={isLoadingProducts}
          isLoadingMore={isLoadingMore}
          hasMore={hasMore}
          getProductCartQty={getProductCartQty}
          onAddToCart={onAddToCart}
          onUpdateCartQty={onUpdateCartQty}
          onOpenModifierModal={onOpenModifierModal}
          onOpenComboModal={onOpenComboModal}
          observerTargetRef={observerTargetRef}
          layout={productLayout}
        />
      )}

      {/* Floating View Cart rounded icon fixed at right bottom above bottom nav */}
      {cartCount > 0 && onViewCart && typeof document !== 'undefined' && createPortal(
        <div className="floating-cart-icon-wrapper">
          <button
            type="button"
            className="floating-cart-round-btn animate-floating-bar"
            onClick={onViewCart}
            title={`View Cart (${cartCount} ${cartCount === 1 ? 'item' : 'items'})`}
            aria-label="View Cart"
          >
            <HiShoppingCart size={19} />
            <span className="floating-cart-round-badge">
              {cartCount}
            </span>
          </button>
        </div>,
        document.body
      )}
    </div>
  );
}
