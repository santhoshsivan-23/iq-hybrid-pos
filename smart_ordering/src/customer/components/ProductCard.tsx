import React, { useState } from 'react';
import { Product } from '@/types';

function getDishIcon(name = '', type = ''): string {
  const t = (type || '').toLowerCase();
  if (t === 'combo') return '🍱';
  if (t === 'modifier') return '🍕';
  const lower = name.toLowerCase();
  if (lower.includes('pizza')) return '🍕';
  if (lower.includes('burger')) return '🍔';
  if (lower.includes('drink') || lower.includes('beverage') || lower.includes('cola') || lower.includes('water') || lower.includes('juice')) return '🥤';
  if (lower.includes('fries') || lower.includes('finger') || lower.includes('snack')) return '🍟';
  if (lower.includes('salad')) return '🥗';
  if (lower.includes('pasta') || lower.includes('noodle')) return '🍝';
  if (lower.includes('sandwich') || lower.includes('toast')) return '🥪';
  if (lower.includes('taco') || lower.includes('wrap') || lower.includes('roll')) return '🌮';
  if (lower.includes('cake') || lower.includes('ice cream') || lower.includes('dessert')) return '🍰';
  if (lower.includes('coffee') || lower.includes('tea')) return '☕';
  if (lower.includes('biryani') || lower.includes('rice')) return '🍚';
  if (lower.includes('soup')) return '🍲';
  return '🍽️';
}

interface ProductCardProps {
  product: Product;
  qtyInCart?: number;
  onAddToCart: (product: Product) => void;
  onUpdateCartQty: (cartKey: string, delta: number) => void;
  onOpenModifierModal: (product: Product) => void;
  onOpenComboModal: (product: Product) => void;
}

export const ProductCard: React.FC<ProductCardProps> = ({
  product,
  qtyInCart = 0,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
}) => {
  const [imgError, setImgError] = useState(false);

  const productType = (product.product_type || 'Normal').toLowerCase();
  const isModifier = productType === 'modifier' || (product.modifier_groups && product.modifier_groups.length > 0);
  const isCombo = productType === 'combo' || (product.combo_items && product.combo_items.length > 0);

  const nameLower = product.name.toLowerCase();
  const isVeg =
    !nameLower.includes('chicken') &&
    !nameLower.includes('meat') &&
    !nameLower.includes('fish') &&
    !nameLower.includes('mutton') &&
    !nameLower.includes('egg') &&
    !nameLower.includes('beef') &&
    !nameLower.includes('pork');

  const showImage = Boolean(product.image_url) && !imgError;

  return (
    <div className="product-card">
      {/* ── LEFT: Product Image & Fallback ── */}
      <div className="product-card-left">
        <div className="product-img-frame">
          {showImage ? (
            <img
              src={product.image_url}
              alt={product.name}
              className="product-img"
              loading="lazy"
              onError={() => setImgError(true)}
            />
          ) : (
            <div className="product-img-fallback">
              <span className="product-fallback-emoji">
                {getDishIcon(product.name, product.product_type)}
              </span>
            </div>
          )}

          {/* Type Badge Tagged on Image Corner */}
          {isModifier && <span className="product-type-badge-sm modifier">Custom</span>}
          {isCombo && <span className="product-type-badge-sm combo">Combo</span>}
        </div>
      </div>

      {/* ── RIGHT: Product Details & Action ── */}
      <div className="product-card-right">
        <div className="product-info-top">
          {/* Veg / Non-Veg Indicator + Name */}
          <div className="product-title-row">
            <span
              className={`diet-dot ${isVeg ? 'veg' : 'non-veg'}`}
              title={isVeg ? 'Vegetarian' : 'Non-Vegetarian'}
            >
              <span className="diet-dot-inner" />
            </span>
            <h4 className="product-name" title={product.name}>
              {product.name}
            </h4>
          </div>

          {/* Description */}
          {product.description && product.description.trim() && (
            <p className="product-subtitle" title={product.description}>
              {product.description}
            </p>
          )}
        </div>

        {/* Price & Add Button Row */}
        <div className="product-action-row">
          <div className="product-price">
            ₹{parseFloat(String(product.price || 0)).toFixed(2)}
          </div>

          <div className="product-action-btn-wrap">
            {isModifier ? (
              <button
                className={`btn-add-item ${qtyInCart > 0 ? 'added' : ''}`}
                onClick={() => onOpenModifierModal(product)}
              >
                {qtyInCart > 0 ? `Custom (${qtyInCart})` : 'Custom +'}
              </button>
            ) : isCombo ? (
              <button
                className={`btn-add-item ${qtyInCart > 0 ? 'added' : ''}`}
                onClick={() => onOpenComboModal(product)}
              >
                {qtyInCart > 0 ? `Combo (${qtyInCart})` : 'Combo +'}
              </button>
            ) : qtyInCart > 0 ? (
              <div className="qty-counter">
                <button
                  className="qty-btn"
                  onClick={() => onUpdateCartQty(`${product.id}__item`, -1)}
                  aria-label="Decrease quantity"
                >
                  −
                </button>
                <span className="qty-val">{qtyInCart}</span>
                <button
                  className="qty-btn"
                  onClick={() => onUpdateCartQty(`${product.id}__item`, 1)}
                  aria-label="Increase quantity"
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
      </div>
    </div>
  );
};

export default ProductCard;
