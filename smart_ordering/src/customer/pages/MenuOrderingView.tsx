import React from 'react';
import { Category, Product, Order } from '@/types';
import CategoryBar from '../components/CategoryBar';
import ProductGrid, { ProductGroup } from '../components/ProductGrid';
import ProductCard from '../components/ProductCard';
import { Search, X, UtensilsCrossed, AlertCircle, Sparkles } from 'lucide-react';

interface MenuOrderingViewProps {
  activeOrder: Order | null;
  categories: Category[];
  selectedCategory: string;
  onSelectCategory: (categoryId: string) => void;
  groupedProducts: ProductGroup[];
  isLoadingProducts: boolean;
  isLoadingMore: boolean;
  hasMore: boolean;
  searchQuery: string;
  onSearchChange: (val: string) => void;
  searchResults: Product[];
  isSearching: boolean;
  getProductCartQty: (productId: string) => number;
  onAddToCart: (product: Product) => void;
  onUpdateCartQty: (cartKey: string, delta: number) => void;
  onOpenModifierModal: (product: Product) => void;
  onOpenComboModal: (product: Product) => void;
  onViewActiveOrder: () => void;
  observerTargetRef: React.RefObject<HTMLDivElement | null>;
  categoryCounts?: Record<string, number>;
}

export const MenuOrderingView: React.FC<MenuOrderingViewProps> = ({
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
  categoryCounts = {},
}) => {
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
      <div style={{ position: 'relative', marginBottom: '16px' }}>
        <input
          type="text"
          placeholder="Search dishes, drinks, combos, or SKU…"
          className="form-input"
          style={{
            padding: '12px 40px 12px 42px',
            fontSize: '14.5px',
            borderRadius: 'var(--radius-full)',
            background: 'white',
            boxShadow: 'var(--shadow-xs)',
          }}
          value={searchQuery}
          onChange={(e) => onSearchChange(e.target.value)}
        />
        <div
          style={{
            position: 'absolute',
            left: '16px',
            top: '50%',
            transform: 'translateY(-50%)',
            color: 'var(--text-muted)',
            display: 'flex',
            alignItems: 'center',
          }}
        >
          <Search size={18} />
        </div>
        {searchQuery && (
          <button
            style={{
              position: 'absolute',
              right: '14px',
              top: '50%',
              transform: 'translateY(-50%)',
              background: 'none',
              border: 'none',
              padding: '4px',
              color: 'var(--text-muted)',
              cursor: 'pointer',
              display: 'flex',
              alignItems: 'center',
            }}
            onClick={() => onSearchChange('')}
            aria-label="Clear search"
          >
            <X size={18} />
          </button>
        )}
      </div>

      {isSearchActive ? (
        /* Search Results View */
        <div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              marginBottom: '14px',
              padding: '0 4px',
            }}
          >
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
              <p style={{ marginTop: '10px', fontSize: '13.5px', color: 'var(--text-muted)' }}>
                Searching menu…
              </p>
            </div>
          ) : searchResults.length === 0 ? (
            <div
              style={{
                textAlign: 'center',
                padding: '50px 20px',
                background: 'white',
                borderRadius: '16px',
                border: '1px solid var(--border)',
              }}
            >
              <UtensilsCrossed size={40} style={{ color: 'var(--text-muted)', margin: '0 auto 12px' }} />
              <h4 style={{ fontSize: '16px', fontWeight: 800, color: 'var(--text-main)' }}>
                No dishes matched your search
              </h4>
              <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginTop: '4px' }}>
                Try searching by dish name, combo, or ingredients.
              </p>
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
            categoryCounts={categoryCounts}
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
};

export default MenuOrderingView;
