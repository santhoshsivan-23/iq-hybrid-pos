import React from 'react';
import { HiMagnifyingGlass, HiXMark } from 'react-icons/hi2';
import CategoryBar from '../components/CategoryBar';
import ProductGrid from '../components/ProductGrid';
import ProductCard from '../components/ProductCard';

export default function MenuOrderingView({
  activeOrder,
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
  observerTargetRef,
}) {
  const isSearchActive = searchQuery.trim().length > 0;

  return (
    <div className="animate-fade-in">
      {/* Active Table Order Banner when adding more items */}
      {activeOrder && (
        <div className="continue-banner">
          <div className="continue-banner-info">
            Active Table Order <strong>#{activeOrder.order_number}</strong> (₹{activeOrder.grand_total})
          </div>
          <button
            className="btn-view-active-order"
            onClick={onViewActiveOrder}
          >
            View Current Order
          </button>
        </div>
      )}

      {/* Product Search Bar */}
        <div style={{ position: 'relative', marginBottom: '16px', display: 'flex', alignItems: 'center' }}>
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
            placeholder="Search dishes, drinks, combos, or SKU…"
            className="form-input"
            style={{
              padding: '12px 42px 12px 44px',
              fontSize: '14.5px',
              borderRadius: 'var(--radius-full)',
              background: 'white',
              boxShadow: 'var(--shadow-xs)',
              width: '100%',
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
              <div className="product-grid">
                {searchResults.map((prod) => (
                  <ProductCard
                    key={prod.id}
                    product={prod}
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
          <>
            <CategoryBar
              categories={categories}
              selectedCategory={selectedCategory}
              onSelectCategory={onSelectCategory}
            />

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
            />
          </>
        )}
      </div>
      );
}
