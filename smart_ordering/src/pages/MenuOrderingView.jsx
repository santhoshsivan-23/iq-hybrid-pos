import React from 'react';
import CategoryBar from '../components/CategoryBar';
import ProductGrid from '../components/ProductGrid';

export default function MenuOrderingView({
  activeOrder,
  categories = [],
  selectedCategory = 'all',
  onSelectCategory,
  groupedProducts = [],
  isLoadingProducts = false,
  isLoadingMore = false,
  hasMore = false,
  getProductCartQty,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
  onViewActiveOrder,
  observerTargetRef,
}) {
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

      {/* Categories Bar */}
      <CategoryBar
        categories={categories}
        selectedCategory={selectedCategory}
        onSelectCategory={onSelectCategory}
      />

      {/* Products Grid with Grouping and Infinite Scroll */}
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
    </div>
  );
}
