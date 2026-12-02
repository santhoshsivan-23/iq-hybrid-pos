import React, { useState, useEffect } from 'react';
import { HiPlus, HiMinus } from 'react-icons/hi2';
import { fetchImageBlobUrl } from '../api/api';
import { getSelectableModifierSets, hasProductCustomizations } from '../utils/modifierSelection';

function getDishIcon(name = '', type = '') {
  if (type === 'combo') return '🍱';
  if (type === 'modifier') return '🍕';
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

export default function ProductCard({
  product,
  qtyInCart = 0,
  onAddToCart,
  onUpdateCartQty,
  onOpenModifierModal,
  onOpenComboModal,
  layout = 'layout_1',
}) {
  const [imgSrc, setImgSrc] = useState(null);
  const [imgError, setImgError] = useState(false);

  useEffect(() => {
    let isMounted = true;
    if (!product.image_url) {
      setImgError(true);
      return;
    }

    setImgError(false);

    fetchImageBlobUrl(product.image_url).then((url) => {
      if (isMounted) {
        if (url) {
          setImgSrc(url);
          setImgError(false);
        } else {
          setImgError(true);
        }
      }
    });

    return () => {
      isMounted = false;
    };
  }, [product.image_url]);

  const isCombo = product.product_type === 'combo';
  const hasModifierSets = getSelectableModifierSets(product).length > 0;
  const isLegacyModifier =
    product.product_type === 'modifier' &&
    Array.isArray(product.modifiers) &&
    product.modifiers.length > 0;
  const isModifier = !isCombo && (hasModifierSets || isLegacyModifier || hasProductCustomizations(product));
  const isVeg = !product.name.toLowerCase().includes('chicken') &&
    !product.name.toLowerCase().includes('meat') &&
    !product.name.toLowerCase().includes('fish') &&
    !product.name.toLowerCase().includes('mutton') &&
    !product.name.toLowerCase().includes('egg') &&
    !product.name.toLowerCase().includes('beef') &&
    !product.name.toLowerCase().includes('pork');

  const showImage = imgSrc && !imgError;

  const handleCardAction = () => {
    if (isCombo) {
      onOpenComboModal(product);
    } else if (isModifier) {
      onOpenModifierModal(product);
    } else {
      onAddToCart(product);
    }
  };

  // ── LAYOUT 2: Modern 2 in a Row Grid Design ──
  if (layout === 'layout_2') {
    return (
      <div
        className="product-card layout-2"
        onClick={handleCardAction}
        style={{ cursor: 'pointer' }}
      >
        {/* TOP: Image box with floating Veg/Type indicators */}
        <div className="product-img-frame-v2">
          {showImage ? (
            <img
              src={imgSrc}
              alt={product.name}
              className="product-img-v2"
              loading="lazy"
              onError={() => setImgError(true)}
            />
          ) : (
            <div className="product-img-fallback-v2">
              <span className="product-fallback-emoji-v2">
                {getDishIcon(product.name, product.product_type)}
              </span>
            </div>
          )}

          {/* Floating Veg / Non-Veg badge on top-left */}
          <span
            className={`diet-dot-floating ${isVeg ? 'veg' : 'non-veg'}`}
            title={isVeg ? 'Vegetarian' : 'Non-Vegetarian'}
          >
            <span className="diet-dot-inner" />
          </span>

          {/* Type Badge Tagged on Image Corner */}
          {isModifier && <span className="product-type-badge-sm modifier">Custom</span>}
          {isCombo && <span className="product-type-badge-sm combo">Combo</span>}
        </div>

        {/* MIDDLE & BOTTOM: Product Information & Action Footer */}
        <div className="product-body-v2">
          <div>
            <h4 className="product-name-v2" title={product.name}>
              {product.name}
            </h4>

            {product.subtitle && product.subtitle.trim() && (
              <p className="product-subtitle-v2" title={product.subtitle}>
                {product.subtitle}
              </p>
            )}
          </div>

          {/* Price & Add Button Row */}
          <div
            className="product-footer-v2"
            style={{
              display: 'flex',
              flexDirection: 'row',
              alignItems: 'center',
              justifyContent: 'space-between',
              width: '100%',
              gap: '6px',
              marginTop: 'auto',
              paddingTop: '8px',
              borderTop: '1px dashed #f1f5f9',
              boxSizing: 'border-box',
            }}
          >
            <div
              className="product-price-v2"
              style={{
                textAlign: 'left',
                marginRight: 'auto',
                flexShrink: 0,
                whiteSpace: 'nowrap',
                fontWeight: 800,
                fontSize: '14px',
                color: '#0f172a',
              }}
            >
              ₹{parseFloat(product.price || 0).toFixed(2)}
            </div>

            <div
              className="product-action-btn-wrap"
              onClick={(e) => e.stopPropagation()}
              style={{
                marginLeft: 'auto',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'flex-end',
                flexShrink: 0,
              }}
            >
              {isModifier ? (
                <button
                  type="button"
                  className={`btn-add-item-v2 ${qtyInCart > 0 ? 'added' : ''}`}
                  onClick={() => onOpenModifierModal(product)}
                >
                  {qtyInCart > 0 ? `Custom (${qtyInCart})` : 'Custom +'}
                </button>
              ) : isCombo ? (
                <button
                  type="button"
                  className={`btn-add-item-v2 ${qtyInCart > 0 ? 'added' : ''}`}
                  onClick={() => onOpenComboModal(product)}
                >
                  {qtyInCart > 0 ? `Combo (${qtyInCart})` : 'Combo +'}
                </button>
              ) : qtyInCart > 0 ? (
                <div
                  className="qty-counter"
                  style={{
                    height: '28px',
                    display: 'inline-flex',
                    alignItems: 'center',
                  }}
                >
                  <button
                    type="button"
                    className="qty-btn"
                    onClick={() => onUpdateCartQty(`${product.id}__item`, -1)}
                    aria-label="Decrease quantity"
                    style={{ width: '24px', height: '24px', padding: 0 }}
                  >
                    <HiMinus size={11} />
                  </button>
                  <span
                    className="qty-val"
                    style={{
                      minWidth: '22px',
                      fontSize: '12px',
                      fontWeight: 800,
                      textAlign: 'center',
                      lineHeight: '24px',
                    }}
                  >
                    {qtyInCart}
                  </span>
                  <button
                    type="button"
                    className="qty-btn"
                    onClick={() => onUpdateCartQty(`${product.id}__item`, 1)}
                    aria-label="Increase quantity"
                    style={{ width: '24px', height: '24px', padding: 0 }}
                  >
                    <HiPlus size={11} />
                  </button>
                </div>
              ) : (
                <button
                  type="button"
                  className="btn-add-item-v2"
                  onClick={() => onAddToCart(product)}
                >
                  + Add
                </button>
              )}
            </div>
          </div>
        </div>
      </div>
    );
  }

  // ── LAYOUT 1 (Default): Standard Horizontal Card ──
  return (
    <div
      className="product-card"
      onClick={handleCardAction}
      style={{ cursor: 'pointer' }}
    >
      {/* ── LEFT: Product Image & Fallback ── */}
      <div className="product-card-left">
        <div className="product-img-frame">
          {showImage ? (
            <img
              src={imgSrc}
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

          {/* Subtitle / Description */}
          {product.subtitle && product.subtitle.trim() && (
            <p className="product-subtitle" title={product.subtitle}>
              {product.subtitle}
            </p>
          )}
        </div>

        {/* Price & Add Button Row */}
        <div className="product-action-row">
          <div className="product-price">
            ₹{parseFloat(product.price || 0).toFixed(2)}
          </div>

          <div className="product-action-btn-wrap" onClick={(e) => e.stopPropagation()}>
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
                  type="button"
                  className="qty-btn"
                  onClick={() => onUpdateCartQty(`${product.id}__item`, -1)}
                  aria-label="Decrease quantity"
                >
                  <HiMinus size={13} />
                </button>
                <span className="qty-val">{qtyInCart}</span>
                <button
                  type="button"
                  className="qty-btn"
                  onClick={() => onUpdateCartQty(`${product.id}__item`, 1)}
                  aria-label="Increase quantity"
                >
                  <HiPlus size={13} />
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
}
