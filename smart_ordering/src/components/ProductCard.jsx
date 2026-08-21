import React from 'react';

function getDishIcon(name = '', type = '') {
  if (type === 'combo') return '🍱';
  if (type === 'modifier') return '🍕';
  const lower = name.toLowerCase();
  if (lower.includes('pizza')) return '🍕';
  if (lower.includes('burger')) return '🍔';
  if (lower.includes('drink') || lower.includes('beverage') || lower.includes('cola') || lower.includes('water')) return '🥤';
  if (lower.includes('fries') || lower.includes('finger')) return '🍟';
  if (lower.includes('salad')) return '🥗';
  if (lower.includes('pasta')) return '🍝';
  if (lower.includes('sandwich')) return '🥪';
  if (lower.includes('taco')) return '🌮';
  if (lower.includes('cake') || lower.includes('ice cream')) return '🍰';
  if (lower.includes('coffee') || lower.includes('tea')) return '☕';
  return '🍽️';
}

export default function ProductCard({
  product,
  qtyInCart = 0,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
}) {
  const isModifier = product.product_type === 'modifier';
  const isCombo = product.product_type === 'combo';
  const isVeg = !product.name.toLowerCase().includes('chicken') && !product.name.toLowerCase().includes('meat') && !product.name.toLowerCase().includes('fish');

  return (
    <div className="product-card">
      {isModifier && <span className="product-type-badge modifier">Customizable</span>}
      {isCombo && <span className="product-type-badge combo">Combo Deal</span>}

      <div className="product-img-wrapper">
        {product.image_url ? (
          <img src={product.image_url} alt={product.name} className="product-img" />
        ) : (
          <span>{getDishIcon(product.name, product.product_type)}</span>
        )}
      </div>

      <div style={{ display: 'flex', alignItems: 'center', gap: '6px', marginBottom: '4px' }}>
        <span
          title={isVeg ? 'Vegetarian' : 'Non-Vegetarian'}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
            width: '14px',
            height: '14px',
            border: `1.5px solid ${isVeg ? '#10b981' : '#ef4444'}`,
            borderRadius: '3px',
            padding: '2px',
            flexShrink: 0,
          }}
        >
          <span
            style={{
              width: '6px',
              height: '6px',
              borderRadius: '50%',
              backgroundColor: isVeg ? '#10b981' : '#ef4444',
            }}
          />
        </span>
        <div className="product-name">{product.name}</div>
      </div>

      <div className="product-subtitle">{product.subtitle || 'Freshly prepared upon order.'}</div>

      <div className="product-footer">
        <div className="product-price">₹{parseFloat(product.price).toFixed(2)}</div>

        {isModifier ? (
          <button
            className="btn-add-item"
            onClick={() => onOpenModifierModal(product)}
          >
            {qtyInCart > 0 ? `Customize (${qtyInCart})` : 'Customize'}
          </button>
        ) : isCombo ? (
          <button
            className="btn-add-item"
            onClick={() => onOpenComboModal(product)}
          >
            {qtyInCart > 0 ? `Combo (${qtyInCart})` : 'View Combo'}
          </button>
        ) : qtyInCart > 0 ? (
          <div className="qty-counter">
            <button
              className="qty-btn"
              onClick={() => onUpdateCartQty(`${product.id}__item`, -1)}
            >
              −
            </button>
            <span className="qty-val">{qtyInCart}</span>
            <button
              className="qty-btn"
              onClick={() => onUpdateCartQty(`${product.id}__item`, 1)}
            >
              +
            </button>
          </div>
        ) : (
          <button
            className="btn-add-item"
            onClick={() => onAddToCart(product)}
          >
            Add +
          </button>
        )}
      </div>
    </div>
  );
}
