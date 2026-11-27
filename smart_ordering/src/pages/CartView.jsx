import React, { useState, useEffect } from 'react';
import { createPortal } from 'react-dom';
import { resetPageScroll } from '../utils/scroll';
import { fetchImageBlobUrl, fetchRecommendedProducts } from '../api/api';
import {
  HiArrowLeft,
  HiOutlineShoppingBag,
  HiOutlineCreditCard,
  HiOutlineBanknotes,
  HiOutlineDevicePhoneMobile,
  HiExclamationTriangle,
  HiArrowPath,
  HiXMark,
  HiPlus,
} from 'react-icons/hi2';
import { FaTrashCan, FaMinus, FaPlus } from 'react-icons/fa6';

function formatModifiers(mods) {
  if (!mods || mods.length === 0) return '';
  const countMap = new Map();
  for (const m of mods) {
    countMap.set(m.name, (countMap.get(m.name) || 0) + 1);
  }
  return Array.from(countMap.entries())
    .map(([name, count]) => (count > 1 ? `${name} (x${count})` : name))
    .join(', ');
}

function RecommendedProductCard({ product, onAdd }) {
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

  const handleAddClick = (e) => {
    e.stopPropagation();
    if (onAdd) {
      onAdd(product);
    }
  };

  const showImage = imgSrc && !imgError;

  return (
    <div
      style={{
        flex: '0 0 240px',
        width: '240px',
        height: '92px',
        background: '#ffffff',
        border: '1.5px solid #e2e8f0',
        borderRadius: '14px',
        padding: '9px 10px',
        display: 'flex',
        flexDirection: 'row',
        alignItems: 'center',
        gap: '10px',
        boxShadow: '0 1px 3px rgba(0, 0, 0, 0.04)',
        boxSizing: 'border-box',
        transition: 'transform 0.15s ease, box-shadow 0.15s ease',
      }}
    >
      {/* Left side: Product Image */}
      <div
        style={{
          width: '74px',
          height: '74px',
          minWidth: '74px',
          borderRadius: '10px',
          overflow: 'hidden',
          background: '#f8fafc',
          border: '1px solid #f1f5f9',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          position: 'relative',
        }}
      >
        {showImage ? (
          <img
            src={imgSrc}
            alt={product.name}
            style={{ width: '100%', height: '100%', objectFit: 'cover' }}
            loading="lazy"
            onError={() => setImgError(true)}
          />
        ) : (
          <HiOutlineShoppingBag size={28} style={{ color: '#94a3b8' }} />
        )}
      </div>

      {/* Right side: Product Name, Price, and Add Button */}
      <div
        style={{
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
          flex: 1,
          minWidth: 0,
          height: '74px',
        }}
      >
        <div
          title={product.name}
          style={{
            fontWeight: 700,
            fontSize: '12.5px',
            color: '#0f172a',
            lineHeight: 1.25,
            overflow: 'hidden',
            display: '-webkit-box',
            WebkitLineClamp: 2,
            WebkitBoxOrient: 'vertical',
          }}
        >
          {product.name}
        </div>

        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: '6px',
            marginTop: '4px',
          }}
        >
          <span style={{ fontWeight: 800, fontSize: '13.5px', color: '#059669', whiteSpace: 'nowrap' }}>
            ₹{parseFloat(product.price || 0).toFixed(2)}
          </span>
          <button
            type="button"
            onClick={handleAddClick}
            style={{
              background: '#ecfdf5',
              color: '#059669',
              border: '1.5px solid #a7f3d0',
              borderRadius: '7px',
              padding: '4px 9px',
              fontSize: '11.5px',
              fontWeight: 800,
              cursor: 'pointer',
              display: 'inline-flex',
              alignItems: 'center',
              gap: '3px',
              flexShrink: 0,
              transition: 'all 0.15s ease',
            }}
            title={`Add ${product.name} to cart`}
          >
            <HiPlus size={12} />
            <span>Add</span>
          </button>
        </div>
      </div>
    </div>
  );
}

export default function CartView({
  businessId = null,
  isTakeaway = false,
  useTakeawayPaymentFlow = false,
  tableNameDisplay = '',
  activeOrder,
  customer = null,
  cart = [],
  cartSubtotal = 0,
  cartTaxAmt = 0,
  cartOriginalAmt = 0,
  cartRoundOffAmt = 0,
  cartRoundOffType = 'Round Up',
  hasRoundOff = false,
  cartPayableAmt = 0,
  cartGrandTotal = 0,
  taxPercentage = 5,
  taxGroupName = null,
  cartTaxBreakdown = [],
  paymentMethods = [],
  selectedPaymentMethod = '',
  onSelectPaymentMethod,
  onUpdateCartQty,
  onPlaceOrder,
  isPlacingOrder = false,
  orderError = '',
  isLoadingConfig = false,
  configError = null,
  onRetryConfig = null,
  onBackToMenu,
  recommendedProducts: initialRecommendedProducts = [],
  recommendedProductsEnabled: initialRecommendedProductsEnabled = false,
  onAddToCart,
  onOpenModifierModal,
  onOpenComboModal,
}) {
  // Enforce independent page navigation: always open from top
  useEffect(() => {
    resetPageScroll();
  }, []);

  // Dedicated Recommended Products State (Fetched only inside Cart)
  const [recProducts, setRecProducts] = useState(initialRecommendedProducts || []);
  const [recEnabled, setRecEnabled] = useState(initialRecommendedProductsEnabled || false);
  const [showTaxModal, setShowTaxModal] = useState(false);
  const hasGroupTaxPopup = Boolean(taxGroupName && Array.isArray(cartTaxBreakdown) && cartTaxBreakdown.length > 0);

  // Dedicated Cart-only API call for Recommended Products (Top 5 from last 3 days)
  useEffect(() => {
    let isMounted = true;
    fetchRecommendedProducts(businessId)
      .then((res) => {
        if (!isMounted) return;
        if (res && res.enabled && Array.isArray(res.products) && res.products.length > 0) {
          setRecProducts(res.products);
          setRecEnabled(true);
        } else {
          setRecProducts([]);
          setRecEnabled(false);
        }
      })
      .catch((err) => {
        console.warn('Dedicated Cart recommended products fetch error:', err);
        if (isMounted) {
          setRecProducts([]);
          setRecEnabled(false);
        }
      });

    return () => {
      isMounted = false;
    };
  }, [businessId]);

  // Popup state for Takeaway payment method selection
  const [showPaymentModal, setShowPaymentModal] = useState(false);
  const [selectedMethodInModal, setSelectedMethodInModal] = useState(selectedPaymentMethod || '');

  // Keep modal selection synced when selectedPaymentMethod or paymentMethods change
  useEffect(() => {
    if (selectedPaymentMethod) {
      setSelectedMethodInModal(selectedPaymentMethod);
    } else if (paymentMethods && paymentMethods.length > 0) {
      const defaultMethod = paymentMethods[0].name;
      setSelectedMethodInModal(defaultMethod);
      onSelectPaymentMethod?.(defaultMethod);
    }
  }, [selectedPaymentMethod, paymentMethods]);

  const usesTakeawayPayment = isTakeaway || useTakeawayPaymentFlow;
  const displayTotal = cartPayableAmt || cartGrandTotal;

  const handlePayButtonClick = () => {
    if (!usesTakeawayPayment) {
      onPlaceOrder();
      return;
    }
    if (!customer) {
      // Trigger login / register modal
      onPlaceOrder();
      return;
    }
    // Open payment selection popup
    setShowPaymentModal(true);
  };

  const handleSelectInModal = (methodName) => {
    setSelectedMethodInModal(methodName);
    onSelectPaymentMethod?.(methodName);
  };

  const handleConfirmPayment = () => {
    if (!selectedMethodInModal) return;
    onPlaceOrder(selectedMethodInModal);
  };

  const renderPaymentIcon = (code = '') => {
    const c = code.toLowerCase();
    if (c.includes('cash')) return <HiOutlineBanknotes size={18} />;
    if (c.includes('card')) return <HiOutlineCreditCard size={18} />;
    if (c.includes('upi') || c.includes('qr') || c.includes('phone') || c.includes('pay')) {
      return <HiOutlineDevicePhoneMobile size={18} />;
    }
    return <HiOutlineCreditCard size={18} />;
  };

  return (
    <div
      className="animate-fade-in cart-page-container"
      style={{
        maxWidth: '640px',
        margin: '0 auto',
        padding: cart.length > 0 && !isLoadingConfig && !configError ? '0 16px 140px' : '0 16px 60px',
        boxSizing: 'border-box',
      }}
    >
      {/* ── Top Navigation & Cart Header ── */}
      <div
        className="cart-header-bar"
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: '12px',
          padding: '6px 0 16px',
          marginBottom: '20px',
          borderBottom: '1.5px solid var(--border, #e2e8f0)',
          minHeight: '46px',
        }}
      >
        <button
          type="button"
          onClick={onBackToMenu}
          className="cart-back-btn"
          style={{
            background: 'var(--bg-card-subtle, #f8fafc)',
            border: '1.5px solid var(--border, #e2e8f0)',
            borderRadius: '12px',
            padding: '9px 15px',
            display: 'inline-flex',
            alignItems: 'center',
            gap: '8px',
            fontSize: '13.5px',
            fontWeight: 700,
            color: 'var(--text-main, #0f172a)',
            cursor: 'pointer',
            flexShrink: 0,
            boxShadow: '0 1px 3px rgba(0, 0, 0, 0.04)',
            transition: 'all 0.15s ease',
          }}
          title="Return to Menu"
        >
          <HiArrowLeft size={16} />
          <span>Back to Menu</span>
        </button>

        <div
          className="cart-header-title-wrap"
          style={{
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'flex-end',
            justifyContent: 'center',
            textAlign: 'right',
            minWidth: 0,
            flex: 1,
          }}
        >
          <h1
            style={{
              fontSize: '18px',
              fontWeight: 800,
              color: 'var(--text-main, #0f172a)',
              margin: 0,
              lineHeight: 1.25,
              letterSpacing: '-0.2px',
              whiteSpace: 'nowrap',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              maxWidth: '100%',
            }}
          >
            Your Order Cart
          </h1>
          <span
            style={{
              fontSize: '12px',
              fontWeight: 600,
              color: 'var(--text-muted, #64748b)',
              marginTop: '2px',
              lineHeight: 1.2,
              whiteSpace: 'nowrap',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              maxWidth: '100%',
            }}
          >
            {isTakeaway
              ? 'Takeaway • Self Pickup'
              : usesTakeawayPayment
                ? `${tableNameDisplay || 'Table Order'} • Pay & Complete Order`
                : `${tableNameDisplay || 'Dine-In'} • ${activeOrder ? 'Adding to Table' : 'New Table Order'}`}
          </span>
        </div>
      </div>

      {/* ── Loader State While Fetching Tax, Rounding & Payment Methods via Sync Settings ── */}
      {isLoadingConfig ? (
        <div
          className="cart-loading-card animate-fade-in"
          style={{
            textAlign: 'center',
            padding: '54px 24px',
            background: '#ffffff',
            borderRadius: '20px',
            border: '1.5px solid #e2e8f0',
            boxShadow: '0 4px 16px rgba(0, 0, 0, 0.04)',
            marginTop: '12px',
          }}
        >
          <div
            className="spinner spinner-lg"
            style={{
              width: '42px',
              height: '42px',
              borderWidth: '3.5px',
              borderColor: '#e2e8f0',
              borderTopColor: '#10b981',
              margin: '0 auto 16px',
            }}
          />
          <h3 style={{ fontSize: '18px', fontWeight: 800, color: '#0f172a', marginBottom: '6px' }}>
            Loading Checkout Details...
          </h3>
          <p style={{ fontSize: '13.5px', color: '#64748b', margin: 0 }}>
            Fetching latest tax rates, rounding rules & payment methods
          </p>
        </div>
      ) : configError ? (
        /* ── API Failure Handling Error Card ── */
        <div
          className="cart-error-card animate-fade-in"
          style={{
            background: '#ffffff',
            border: '1.5px solid #fecaca',
            borderRadius: '20px',
            padding: '36px 24px',
            textAlign: 'center',
            boxShadow: '0 8px 24px rgba(220, 38, 38, 0.08)',
            marginTop: '12px',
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
              margin: '0 auto 16px',
            }}
          >
            <HiExclamationTriangle size={34} color="#dc2626" />
          </div>

          <h3 style={{ fontSize: '20px', fontWeight: 800, color: '#0f172a', marginBottom: '8px' }}>
            Network Error
          </h3>

          <p style={{ fontSize: '14.5px', color: '#64748b', lineHeight: 1.5, maxWidth: '440px', margin: '0 auto 24px' }}>
            Unable to connect to the restaurant server. Please check your internet connection and try again.
          </p>

          {/* Actions: Try Again & Go Back to Menu */}
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px', maxWidth: '340px', margin: '0 auto' }}>
            {onRetryConfig && (
              <button
                type="button"
                onClick={onRetryConfig}
                className="submit-btn"
                style={{
                  width: '100%',
                  minHeight: '48px',
                  padding: '12px 20px',
                  borderRadius: '14px',
                  fontSize: '15px',
                  fontWeight: 700,
                  background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
                  color: '#ffffff',
                  border: 'none',
                  cursor: 'pointer',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '8px',
                  boxShadow: '0 4px 14px rgba(16, 185, 129, 0.3)',
                }}
              >
                <span>Try Again</span>
              </button>
            )}

            <button
              type="button"
              onClick={onBackToMenu}
              style={{
                width: '100%',
                minHeight: '44px',
                padding: '10px 20px',
                borderRadius: '14px',
                fontSize: '14px',
                fontWeight: 700,
                background: '#f1f5f9',
                color: '#334155',
                border: '1.5px solid #cbd5e1',
                cursor: 'pointer',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: '8px',
              }}
            >
              <HiArrowLeft size={18} />
              <span>Go Back to Menu</span>
            </button>
          </div>
        </div>
      ) : (
        <>
          {/* Takeaway / Static QR Instant Payment Info Pill */}
          {usesTakeawayPayment && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '8px',
                padding: '10px 14px',
                background: '#ecfdf5',
                border: '1.5px solid #a7f3d0',
                borderRadius: '12px',
                color: '#065f46',
                fontSize: '13px',
                fontWeight: 700,
                marginBottom: '18px',
              }}
            >
              <HiOutlineShoppingBag size={18} color="#059669" />
              <span>
                {isTakeaway
                  ? 'Takeaway Order • Complete payment to send order directly to kitchen'
                  : `${tableNameDisplay || 'Table Order'} • Complete payment to send order directly to kitchen`}
              </span>
            </div>
          )}

          {/* Error Alert */}
          {orderError && (
            <div className="auth-alert error" style={{ marginBottom: '18px' }}>
              ⚠️ {orderError}
            </div>
          )}

          {/* Empty State */}
          {cart.length === 0 ? (
            <div
              style={{
                textAlign: 'center',
                padding: '60px 20px',
                background: '#ffffff',
                borderRadius: '20px',
                border: '1.5px dashed #cbd5e1',
              }}
            >
              <div style={{ fontSize: '48px', marginBottom: '12px', opacity: 0.6 }}>🛒</div>
              <h3 style={{ fontSize: '18px', fontWeight: 800, color: '#0f172a', marginBottom: '6px' }}>
                Your cart is currently empty
              </h3>
              <p style={{ fontSize: '13.5px', color: '#64748b', marginBottom: '22px' }}>
                Browse our menu to select delicious dishes and drinks.
              </p>
              <button
                type="button"
                onClick={onBackToMenu}
                className="submit-btn"
                style={{ maxWidth: '240px', margin: '0 auto', padding: '12px 20px', fontSize: '14.5px' }}
              >
                Browse Menu
              </button>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '18px' }}>
          {/* Cart Item Cards */}
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
            {cart.map((item) => (
              <div
                key={item.cartKey}
                style={{
                  background: '#ffffff',
                  border: '1.5px solid #e2e8f0',
                  borderRadius: '16px',
                  padding: '12px 14px',
                  boxShadow: '0 2px 8px rgba(0, 0, 0, 0.03)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  gap: '10px',
                }}
              >
                {/* Left Side: Product Name, Modifiers/Combos & Unit Price */}
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontSize: '15px', fontWeight: 700, color: '#0f172a', lineHeight: 1.3 }}>
                    {item.product_name}
                  </div>
                  {item.modifiers && item.modifiers.length > 0 && (
                    <div style={{ fontSize: '11.5px', color: '#64748b', marginTop: '2px' }}>
                      + {formatModifiers(item.modifiers)}
                    </div>
                  )}
                  {item.product_type === 'combo' && item.combo_items && (
                    <div style={{ fontSize: '11.5px', color: '#64748b', marginTop: '2px' }}>
                      Combo: {item.combo_items.map((ci) => ci.name).join(', ')}
                    </div>
                  )}
                  <div style={{ fontSize: '13px', fontWeight: 600, color: '#059669', marginTop: '3px' }}>
                    ₹{item.unitPrice.toFixed(2)} each
                  </div>
                </div>

                {/* Mild vertical divider line on left side of + and - buttons & price controls */}
                <div
                  style={{
                    width: '1px',
                    height: '54px',
                    background: '#e2e8f0',
                    margin: '0 6px',
                    flexShrink: 0,
                  }}
                />

                {/* Right Side: Total Price & Delete icon ABOVE, + and - Stepper Pill BELOW */}
                <div
                  style={{
                    display: 'flex',
                    flexDirection: 'column',
                    width: '115px',
                    gap: '6px',
                    flexShrink: 0,
                  }}
                >
                  {/* Top Row: Total Price and Delete Icon */}
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: '8px', width: '100%' }}>
                    <span style={{ fontWeight: 800, fontSize: '14.5px', color: '#0f172a', letterSpacing: '-0.2px', lineHeight: 1 }}>
                      ₹{item.total.toFixed(2)}
                    </span>
                    <button
                      type="button"
                      onClick={() => onUpdateCartQty(item.cartKey, -item.quantity)}
                      title="Remove item"
                      style={{
                        width: '26px',
                        height: '26px',
                        background: '#feecee',
                        border: 'none',
                        color: '#fc3842',
                        borderRadius: '7px',
                        cursor: 'pointer',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        transition: 'all 0.15s ease',
                        padding: 0,
                        flexShrink: 0,
                      }}
                    >
                      <FaTrashCan size={12} />
                    </button>
                  </div>

                  {/* Bottom Row: + and - buttons in rounded mint pill */}
                  <div
                    className="qty-counter"
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      width: '100%',
                      height: '30px',
                      background: '#f1fcf6',
                      border: '1.2px solid #a7f3d0',
                      borderRadius: '9999px',
                      padding: '2px',
                      boxShadow: 'none',
                      boxSizing: 'border-box',
                    }}
                  >
                    <button
                      type="button"
                      className="qty-btn"
                      onClick={() => onUpdateCartQty(item.cartKey, -1)}
                      title="Decrease quantity"
                      style={{
                        background: 'transparent',
                        border: 'none',
                        color: '#065f46',
                        width: '24px',
                        height: '24px',
                        cursor: 'pointer',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        borderRadius: '50%',
                        padding: 0,
                        flexShrink: 0,
                      }}
                    >
                      <FaMinus size={10} />
                    </button>
                    <span
                      className="qty-val"
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        flex: 1,
                        height: '24px',
                        background: '#ddf9ea',
                        borderRadius: '6px',
                        fontWeight: 800,
                        fontSize: '13px',
                        color: '#065f46',
                        textAlign: 'center',
                        margin: '0 2px',
                        lineHeight: 1,
                      }}
                    >
                      {item.quantity}
                    </span>
                    <button
                      type="button"
                      className="qty-btn"
                      onClick={() => onUpdateCartQty(item.cartKey, 1)}
                      title="Increase quantity"
                      style={{
                        background: 'transparent',
                        border: 'none',
                        color: '#065f46',
                        width: '24px',
                        height: '24px',
                        cursor: 'pointer',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        borderRadius: '50%',
                        padding: 0,
                        flexShrink: 0,
                      }}
                    >
                      <FaPlus size={10} />
                    </button>
                  </div>
                </div>
              </div>
            ))}
          </div>

          {/* ── Recommended Products Section (Top 5 Best-Sellers from Last 3 Days) ── */}
          {recEnabled && Array.isArray(recProducts) && recProducts.length > 0 && (
            <div
              className="recommended-products-section"
              style={{
                background: '#ffffff',
                border: '1.5px solid #e2e8f0',
                borderRadius: '16px',
                padding: '12px 14px',
                boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
                maxHeight: '30vh',
                display: 'flex',
                flexDirection: 'column',
                justifyContent: 'center',
                boxSizing: 'border-box',
              }}
            >
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  marginBottom: '10px',
                }}
              >
                <div>
                  <div style={{ fontSize: '13px', fontWeight: 800, color: '#0f172a', lineHeight: 1.2 }}>
                    Recommended For You
                  </div>
                  <div style={{ fontSize: '11px', color: '#64748b' }}>
                    Top 5 sellers from the last 3 days
                  </div>
                </div>
                <span
                  style={{
                    fontSize: '10.5px',
                    fontWeight: 700,
                    color: '#166534',
                    background: '#dcfce7',
                    padding: '2px 8px',
                    borderRadius: '999px',
                    border: '1px solid #bbf7d0',
                    whiteSpace: 'nowrap',
                  }}
                >
                  Top Sellers
                </span>
              </div>

              {/* Horizontal Scrollable Container (hidden scrollbar) */}
              <div
                className="recommended-products-scroll"
                style={{
                  display: 'flex',
                  gap: '10px',
                  overflowX: 'auto',
                  paddingBottom: '2px',
                  WebkitOverflowScrolling: 'touch',
                  scrollbarWidth: 'none',
                  msOverflowStyle: 'none',
                }}
              >
                {recProducts.map((p) => (
                  <RecommendedProductCard
                    key={`rec-prod-${p.id}`}
                    product={p}
                    onAdd={onAddToCart}
                  />
                ))}
              </div>
            </div>
          )}

          {/* Totals & Price Breakdown Card */}
          <div
            style={{
              background: '#ffffff',
              border: '1.5px solid #e2e8f0',
              borderRadius: '16px',
              padding: '18px 20px',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
            }}
          >
            <div style={{ fontSize: '14px', fontWeight: 800, color: '#0f172a', marginBottom: '12px', paddingBottom: '8px', borderBottom: '1px solid #f1f5f9' }}>
              Bill Breakdown
            </div>
            <div className="current-order-totals">
              <div className="order-total-row">
                <span>Items Subtotal</span>
                <span>₹{cartSubtotal.toFixed(2)}</span>
              </div>
              {hasGroupTaxPopup ? (
                <button
                  type="button"
                  className="order-total-row"
                  onClick={() => setShowTaxModal(true)}
                  style={{
                    width: '100%',
                    background: 'transparent',
                    border: 'none',
                    padding: '4px 0',
                    cursor: 'pointer',
                    textAlign: 'left',
                  }}
                >
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', color: '#059669', fontWeight: 700, textDecoration: 'underline', textUnderlineOffset: '2px' }}>
                    <span>{taxGroupName} ({taxPercentage}%)</span>
                    <span style={{ fontSize: '12px' }}>ⓘ</span>
                  </span>
                  <span>₹{cartTaxAmt.toFixed(2)}</span>
                </button>
              ) : (
                <div className="order-total-row">
                  <span>Tax ({taxPercentage}%)</span>
                  <span>₹{cartTaxAmt.toFixed(2)}</span>
                </div>
              )}
              {showTaxModal && hasGroupTaxPopup && (
                <div
                  className="modal-backdrop"
                  style={{ zIndex: 1200 }}
                  onClick={() => setShowTaxModal(false)}
                >
                  <div
                    className="modal-sheet animate-fade-in"
                    style={{ maxWidth: '380px', padding: '18px 20px', borderRadius: '16px' }}
                    onClick={(e) => e.stopPropagation()}
                  >
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '12px' }}>
                      <strong style={{ fontSize: '15px', color: '#0f172a' }}>{taxGroupName} Breakdown</strong>
                      <button type="button" onClick={() => setShowTaxModal(false)} style={{ background: 'none', border: 'none', fontSize: '18px', cursor: 'pointer', color: '#64748b' }}>×</button>
                    </div>
                    <div style={{ fontSize: '12px', color: '#64748b', marginBottom: '10px' }}>
                      Taxable Subtotal: ₹{cartSubtotal.toFixed(2)}
                    </div>
                    {cartTaxBreakdown.map((t, idx) => (
                      <div key={idx} className="order-total-row" style={{ padding: '6px 0', borderBottom: '1px dashed #e2e8f0' }}>
                        <span>{t.name || 'Tax'}{Number(t.percentage) > 0 ? ` (${parseFloat(Number(t.percentage).toFixed(4))}%)` : ''}</span>
                        <strong>₹{Number(t.tax_amount || 0).toFixed(2)}</strong>
                      </div>
                    ))}
                    <div className="order-total-row" style={{ paddingTop: '10px', fontWeight: 800, color: '#059669' }}>
                      <span>Total Tax ({taxPercentage}%)</span>
                      <span>₹{cartTaxAmt.toFixed(2)}</span>
                    </div>
                  </div>
                </div>
              )}
              {hasRoundOff && (
                <div
                  className="order-total-row"
                  style={{
                    color: cartRoundOffAmt > 0 ? '#10b981' : '#ef4444',
                    fontWeight: 600,
                  }}
                >
                  <span>Round-Off ({cartRoundOffType || 'Round Up'})</span>
                  <span>
                    {cartRoundOffAmt > 0 ? '+' : ''}₹{cartRoundOffAmt.toFixed(2)}
                  </span>
                </div>
              )}
              <div className="order-total-row grand" style={{ marginTop: '8px', paddingTop: '8px', borderTop: '1px solid #e2e8f0' }}>
                <span style={{ fontSize: '16px', fontWeight: 800 }}>Total to Pay</span>
                <span style={{ fontSize: '18px', fontWeight: 800, color: '#059669' }}>₹{displayTotal.toFixed(2)}</span>
              </div>
            </div>
          </div>

          {/* Dine-In Pay Later Notice (Only for Dynamic QR Table orders; Takeaway & Static QR select payment in popup) */}
          {!usesTakeawayPayment && (
            <div
              style={{
                background: '#f8fafc',
                border: '1.5px solid #e2e8f0',
                borderRadius: '16px',
                padding: '16px 20px',
                boxShadow: '0 2px 8px rgba(0, 0, 0, 0.03)',
                display: 'flex',
                alignItems: 'center',
                gap: '14px',
              }}
            >
              <div
                style={{
                  width: '40px',
                  height: '40px',
                  borderRadius: '12px',
                  background: '#ecfdf5',
                  border: '1.5px solid #a7f3d0',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                  fontSize: '20px',
                }}
              >
                🧾
              </div>
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontWeight: 800, fontSize: '14px', color: '#0f172a', marginBottom: '2px' }}>
                  Pay After Dining
                </div>
                <div style={{ fontSize: '12.5px', color: '#64748b', lineHeight: 1.4 }}>
                  Your order is sent directly to the kitchen. You can settle the payment with restaurant staff after your meal.
                </div>
              </div>
            </div>
          )}
        </div>
          )}
        </>
      )}

      {/* ── Fixed Place Order CTA Button above Bottom Navigation Menu (Portaled directly to document.body) ── */}
      {cart.length > 0 && !isLoadingConfig && !configError && typeof document !== 'undefined' && createPortal(
        <div className="fixed-cart-action-wrapper">
          <button
            type="button"
            className="fixed-cart-action-btn animate-floating-bar"
            disabled={cart.length === 0 || isPlacingOrder || (usesTakeawayPayment && paymentMethods.length === 0)}
            onClick={handlePayButtonClick}
            title={usesTakeawayPayment ? 'Pay & Complete Order' : 'Place Table Order'}
          >
            {isPlacingOrder ? (
              <>
                <span className="spinner"></span>
                <span>{usesTakeawayPayment ? 'Completing Payment…' : 'Sending Order to Kitchen…'}</span>
              </>
            ) : usesTakeawayPayment ? (
              <>
                <HiOutlineCreditCard size={20} />
                <span>Pay & Complete Order • ₹{displayTotal.toFixed(2)}</span>
              </>
            ) : activeOrder ? (
              <span>Add to Table Order • ₹{displayTotal.toFixed(2)}</span>
            ) : (
              <span>Place Table Order • ₹{displayTotal.toFixed(2)}</span>
            )}
          </button>
        </div>,
        document.body
      )}

      {/* ── Payment Method Selection Popup (Triggered by Pay & Complete Order) ── */}
      {showPaymentModal && typeof document !== 'undefined' && createPortal(
        <div
          className="modal-backdrop"
          onClick={() => {
            if (!isPlacingOrder) setShowPaymentModal(false);
          }}
          style={{ zIndex: 3000 }}
        >
          <div
            className="modal-sheet animate-fade-in"
            onClick={(e) => e.stopPropagation()}
            style={{ maxWidth: '480px', width: '92%' }}
          >
            {/* Modal Header */}
            <div
              className="modal-sheet-header"
              style={{
                padding: '16px 20px',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                borderBottom: '1px solid #e2e8f0',
                background: '#f8fafc',
              }}
            >
              <div>
                <h3 className="modal-sheet-title" style={{ fontSize: '18px', fontWeight: 800, margin: 0, color: '#0f172a' }}>
                  Select Payment Method
                </h3>
                <span style={{ fontSize: '12px', color: '#64748b', fontWeight: 600 }}>
                  {isTakeaway ? 'Takeaway Order · Self Pickup' : `${tableNameDisplay || 'Table Order'} · Instant Payment`}
                </span>
              </div>
              <button
                type="button"
                disabled={isPlacingOrder}
                onClick={() => setShowPaymentModal(false)}
                aria-label="Close"
                style={{
                  background: '#f1f5f9',
                  border: 'none',
                  borderRadius: '50%',
                  width: '32px',
                  height: '32px',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: isPlacingOrder ? 'not-allowed' : 'pointer',
                  color: '#64748b',
                  transition: 'background 0.15s',
                }}
              >
                <HiXMark size={18} />
              </button>
            </div>

            {/* Modal Body */}
            <div className="modal-sheet-body" style={{ padding: '20px' }}>
              {/* Total Payable Summary Card */}
              <div
                style={{
                  background: 'linear-gradient(135deg, #f0fdf4 0%, #ecfdf5 100%)',
                  border: '1.5px solid #a7f3d0',
                  borderRadius: '14px',
                  padding: '12px 16px',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  marginBottom: '16px',
                }}
              >
                <div>
                  <div style={{ fontSize: '11px', fontWeight: 700, color: '#065f46', textTransform: 'uppercase', letterSpacing: '0.5px' }}>
                    Total Payable Amount
                  </div>
                  <div style={{ fontSize: '12px', color: '#047857' }}>
                    {cart.reduce((s, i) => s + i.quantity, 0)} items in cart
                  </div>
                </div>
                <div style={{ fontSize: '20px', fontWeight: 900, color: '#059669' }}>
                  ₹{displayTotal.toFixed(2)}
                </div>
              </div>

              {/* Payment Methods Grid */}
              <div style={{ marginBottom: '8px' }}>
                <div style={{ fontSize: '13.5px', fontWeight: 800, color: '#0f172a', marginBottom: '10px' }}>
                  Choose Payment Method: <span style={{ color: '#ef4444' }}>*</span>
                </div>

                {paymentMethods.length === 0 ? (
                  <div className="auth-alert error" style={{ fontSize: '13px' }}>
                    ⚠️ No payment methods are currently configured for this restaurant. Please contact staff.
                  </div>
                ) : (
                  <div
                    className="payment-methods-grid"
                    style={{
                      display: 'grid',
                      gridTemplateColumns: 'repeat(auto-fill, minmax(130px, 1fr))',
                      gap: '10px',
                      marginTop: '4px',
                    }}
                  >
                    {paymentMethods.map((pm) => {
                      const isSelected = selectedMethodInModal === pm.name;
                      return (
                        <div
                          key={pm.id || pm.name}
                          className={`payment-method-chip ${isSelected ? 'selected' : ''}`}
                          onClick={() => !isPlacingOrder && handleSelectInModal(pm.name)}
                          style={{
                            padding: '14px 12px',
                            cursor: isPlacingOrder ? 'not-allowed' : 'pointer',
                            borderRadius: '12px',
                            border: isSelected ? '2px solid #10b981' : '1.5px solid #e2e8f0',
                            background: isSelected ? '#ecfdf5' : '#ffffff',
                            display: 'flex',
                            flexDirection: 'column',
                            alignItems: 'center',
                            gap: '8px',
                            boxShadow: isSelected ? '0 4px 12px rgba(16, 185, 129, 0.18)' : 'none',
                            transition: 'all 0.15s ease',
                          }}
                        >
                          <span
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              color: isSelected ? '#059669' : '#64748b',
                            }}
                          >
                            {renderPaymentIcon(pm.code || pm.name)}
                          </span>
                          <span style={{ fontWeight: isSelected ? 800 : 700, fontSize: '13.5px', color: isSelected ? '#065f46' : '#1e293b' }}>
                            {pm.name}
                          </span>
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>

              {/* Order Placement Error */}
              {orderError && (
                <div
                  className="auth-alert error"
                  style={{
                    marginTop: '16px',
                    fontSize: '13px',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '8px',
                  }}
                >
                  <HiExclamationTriangle size={18} style={{ flexShrink: 0 }} />
                  <span>{orderError}</span>
                </div>
              )}
            </div>

            {/* Modal Footer */}
            <div
              className="modal-sheet-footer"
              style={{
                padding: '10px 18px',
                display: 'flex',
                gap: '10px',
                background: '#f8fafc',
                borderTop: '1px solid #e2e8f0',
              }}
            >
              <button
                type="button"
                disabled={isPlacingOrder}
                onClick={() => setShowPaymentModal(false)}
                style={{
                  flex: 1,
                  padding: '9px 12px',
                  borderRadius: '10px',
                  border: '1.5px solid #cbd5e1',
                  background: '#ffffff',
                  color: '#475569',
                  fontSize: '13.5px',
                  fontWeight: 700,
                  cursor: isPlacingOrder ? 'not-allowed' : 'pointer',
                  transition: 'background 0.15s',
                }}
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={isPlacingOrder || !selectedMethodInModal || paymentMethods.length === 0}
                onClick={handleConfirmPayment}
                style={{
                  flex: 2,
                  padding: '9px 16px',
                  borderRadius: '10px',
                  border: 'none',
                  background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
                  color: '#ffffff',
                  fontSize: '13.5px',
                  fontWeight: 800,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '8px',
                  cursor: (isPlacingOrder || !selectedMethodInModal || paymentMethods.length === 0) ? 'not-allowed' : 'pointer',
                  opacity: (isPlacingOrder || !selectedMethodInModal || paymentMethods.length === 0) ? 0.6 : 1,
                  boxShadow: '0 4px 14px rgba(16, 185, 129, 0.35)',
                  transition: 'all 0.15s ease',
                }}
              >
                {isPlacingOrder ? (
                  <>
                    <span className="spinner" style={{ width: '16px', height: '16px', borderWidth: '2px' }}></span>
                    <span>Processing Payment…</span>
                  </>
                ) : (
                  <span>Confirm & Pay • ₹{displayTotal.toFixed(2)}</span>
                )}
              </button>
            </div>
          </div>
        </div>,
        document.body
      )}
    </div>
  );
}
