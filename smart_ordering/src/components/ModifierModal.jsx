import React, { useState } from 'react';
import { HiAdjustmentsHorizontal, HiMinus, HiPlus } from 'react-icons/hi2';

export default function ModifierModal({
  product,
  onClose,
  onAddCustomized,
}) {
  // Track quantity per modifier (matching Dine-In format, default 1 for all modifiers)
  const [modQuantities, setModQuantities] = useState(() => {
    const initial = {};
    for (const m of product?.modifiers || []) {
      initial[m.id] = 1;
    }
    return initial;
  });

  if (!product) return null;

  const basePrice = parseFloat(product.price) || 0;
  const modifierTotal = (product.modifiers || []).reduce((acc, m) => {
    const qty = modQuantities[m.id] ?? 0;
    return acc + (parseFloat(m.price) || 0) * qty;
  }, 0);
  const finalPrice = parseFloat((basePrice + modifierTotal).toFixed(2));

  const handleDecrement = (modId) => {
    setModQuantities((prev) => {
      const current = prev[modId] ?? 0;
      if (current <= 0) return prev;
      return { ...prev, [modId]: current - 1 };
    });
  };

  const handleIncrement = (modId) => {
    setModQuantities((prev) => {
      const current = prev[modId] ?? 0;
      return { ...prev, [modId]: current + 1 };
    });
  };

  const handleSubmit = () => {
    const finalSelectedMods = [];
    for (const mod of product.modifiers || []) {
      const qty = modQuantities[mod.id] ?? 0;
      for (let i = 0; i < qty; i++) {
        finalSelectedMods.push(mod);
      }
    }
    onAddCustomized(product, finalSelectedMods);
    onClose();
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        <div
          className="modal-sheet-header"
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '16px 20px',
            borderBottom: '1px solid var(--border)',
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <div
              style={{
                width: '40px',
                height: '40px',
                borderRadius: '10px',
                background: '#f3e8ff',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                color: '#8b5cf6',
                flexShrink: 0,
              }}
            >
              <HiAdjustmentsHorizontal size={22} />
            </div>
            <div>
              <h3
                className="modal-sheet-title"
                style={{ fontSize: '16px', fontWeight: 800, margin: 0, color: 'var(--text-main, #0f172a)' }}
              >
                Customize {product.name}
              </h3>
              <p style={{ fontSize: '12px', color: 'var(--text-muted, #64748b)', margin: '2px 0 0 0' }}>
                Adjust modifier quantities below:
              </p>
            </div>
          </div>
          <button
            style={{
              background: 'none',
              border: 'none',
              fontSize: '24px',
              color: 'var(--text-muted, #64748b)',
              cursor: 'pointer',
              padding: '4px',
              lineHeight: 1,
            }}
            onClick={onClose}
          >
            &times;
          </button>
        </div>

        <div className="modal-sheet-body" style={{ padding: '16px 20px', maxHeight: '60vh', overflowY: 'auto' }}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              color: 'var(--text-muted, #64748b)',
              letterSpacing: '0.5px',
              textTransform: 'uppercase',
              marginBottom: '12px',
            }}
          >
            BASE PRICE: ₹{basePrice.toFixed(2)}
          </div>

          {product.modifiers && product.modifiers.length > 0 ? (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
              {product.modifiers.map((mod) => {
                const qty = modQuantities[mod.id] ?? 0;
                const isSelected = qty > 0;
                return (
                  <div
                    key={mod.id}
                    className={`modifier-option-row ${isSelected ? 'selected' : ''}`}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      padding: '12px 14px',
                      borderRadius: '12px',
                      border: isSelected ? '1.5px solid #8b5cf6' : '1.5px solid var(--border, #e2e8f0)',
                      background: isSelected ? '#faf5ff' : '#ffffff',
                      transition: 'all 0.15s ease',
                    }}
                  >
                    <div style={{ display: 'flex', flexDirection: 'column' }}>
                      <span
                        style={{
                          fontWeight: 600,
                          fontSize: '14px',
                          color: isSelected ? 'var(--text-main, #0f172a)' : 'var(--text-muted, #64748b)',
                        }}
                      >
                        {mod.name}
                      </span>
                      <span
                        style={{
                          fontSize: '12px',
                          fontWeight: 600,
                          color: '#8b5cf6',
                          marginTop: '2px',
                        }}
                      >
                        +₹{parseFloat(mod.price).toFixed(2)} each
                      </span>
                    </div>

                    {/* Quantity Stepper: [-] [qty] [+] */}
                    <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                      <button
                        type="button"
                        aria-label="Decrease quantity"
                        disabled={qty <= 0}
                        onClick={(e) => {
                          e.stopPropagation();
                          handleDecrement(mod.id);
                        }}
                        style={{
                          width: '32px',
                          height: '32px',
                          borderRadius: '8px',
                          border: '1px solid #e2e8f0',
                          background: '#f8fafc',
                          color: qty > 0 ? '#1e293b' : '#94a3b8',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          cursor: qty > 0 ? 'pointer' : 'not-allowed',
                          opacity: qty > 0 ? 1 : 0.45,
                          transition: 'all 0.15s ease',
                        }}
                      >
                        <HiMinus size={14} />
                      </button>

                      <div
                        style={{
                          width: '36px',
                          textAlign: 'center',
                          fontSize: '14px',
                          fontWeight: 800,
                          color: qty > 0 ? '#8b5cf6' : 'var(--text-muted, #94a3b8)',
                        }}
                      >
                        {qty}
                      </div>

                      <button
                        type="button"
                        aria-label="Increase quantity"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleIncrement(mod.id);
                        }}
                        style={{
                          width: '32px',
                          height: '32px',
                          borderRadius: '8px',
                          border: '1px solid #c4b5fd',
                          background: '#f3e8ff',
                          color: '#8b5cf6',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          cursor: 'pointer',
                          transition: 'all 0.15s ease',
                        }}
                      >
                        <HiPlus size={14} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          ) : (
            <p style={{ color: 'var(--text-muted)', fontSize: '13px' }}>No modifier options configured.</p>
          )}
        </div>

        <div className="modal-sheet-footer" style={{ padding: '14px 20px', borderTop: '1px solid var(--border)' }}>
          <button
            className="submit-btn"
            onClick={handleSubmit}
            style={{
              width: '100%',
              padding: '12px 18px',
              borderRadius: '12px',
              fontWeight: 700,
              fontSize: '14.5px',
            }}
          >
            Add Customized to Cart · ₹{finalPrice.toFixed(2)}
          </button>
        </div>
      </div>
    </div>
  );
}
