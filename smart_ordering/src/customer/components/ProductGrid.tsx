import React from 'react';
import { Product } from '@/types';
import ProductCard from './ProductCard';

export interface ProductGroup {
  category_id: string | null;
  category_name: string;
  items: Product[];
}

interface ProductGridProps {
  groupedProducts?: ProductGroup[];
  selectedCategory?: string;
  isLoadingProducts?: boolean;
  isLoadingMore?: boolean;
  hasMore?: boolean;
  getProductCartQty: (productId: string) => number;
  onAddToCart: (product: Product) => void;
  onUpdateCartQty: (cartKey: string, delta: number) => void;
  onOpenModifierModal: (product: Product) => void;
  onOpenComboModal: (product: Product) => void;
  observerTargetRef?: React.RefObject<HTMLDivElement | null>;
}

export const ProductGrid: React.FC<ProductGridProps> = ({
  groupedProducts = [],
  selectedCategory = 'all',
  isLoadingProducts = false,
  isLoadingMore = false,
  hasMore = false,
  getProductCartQty,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
  observerTargetRef,
}) => {
  if (isLoadingProducts && groupedProducts.length === 0) {
    return (
      <div style={{ textAlign: 'center', padding: '60px 0' }}>
        <div className="spinner-primary"></div>
        <p style={{ marginTop: '12px', fontSize: '14px', color: 'var(--text-muted)' }}>Loading menu…</p>
      </div>
    );
  }

  if (groupedProducts.length === 0) {
    return (
      <div style={{ textAlign: 'center', padding: '60px 0', background: 'white', borderRadius: '16px' }}>
        <p style={{ fontSize: '15px', fontWeight: 600, color: 'var(--text-muted)' }}>
          No products found in this category.
        </p>
      </div>
    );
  }

  return (
    <div>
      {groupedProducts.map((group, gIdx) => (
        <section key={gIdx} className="category-section">
          {selectedCategory === 'all' && (
            <div className="category-section-header">
              <span>{group.category_name}</span>
              <span className="category-section-count">{group.items.length} items</span>
            </div>
          )}

          <div className="product-grid">
            {group.items.map((prod) => (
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
        </section>
      ))}

      {/* Infinite Scroll Trigger */}
      <div ref={observerTargetRef as any} className="infinite-loader">
        {isLoadingMore && (
          <div>
            <span className="spinner-primary" style={{ width: '18px', height: '18px' }}></span>
            <span style={{ marginLeft: '8px' }}>Loading more dishes…</span>
          </div>
        )}
        {!hasMore && groupedProducts.length > 0 && (
          <span>You have reached the end of the menu.</span>
        )}
      </div>
    </div>
  );
};

export default ProductGrid;
