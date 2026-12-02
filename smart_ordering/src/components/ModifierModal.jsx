import React, { useState, useMemo } from 'react';
import { HiAdjustmentsHorizontal, HiMinus, HiPlus, HiShoppingCart } from 'react-icons/hi2';
import ModifierSetSection from './ModifierSetSection';
import {
  formatCurrency,
  getSelectableModifierSets,
  validateModifierSetsSelection,
} from '../utils/modifierSelection';
import { round2 } from '../utils/pricing';

export default function ModifierModal({
  product,
  onClose,
  onAddCustomized,
}) {
  const modifierSets = useMemo(() => getSelectableModifierSets(product), [product]);
  const usingModifierSets = modifierSets.length > 0;

  // Centralized Modifier Sets state: { [setId]: { [modId]: qty } }
  const [qtyBySetAndMod, setQtyBySetAndMod] = useState(() => {
    const init = {};
    for (const s of modifierSets) init[s.id] = {};
    return init;
  });
  const [showErrors, setShowErrors] = useState(false);

  // Legacy modifier-product fallback state: { [modId]: qty }
  const [legacyQuantities, setLegacyQuantities] = useState(() => {
    const initial = {};
    for (const m of product?.modifiers || []) {
      initial[m.id] = 1;
    }
    return initial;
  });

  if (!product) return null;

  const basePrice = round2(parseFloat(product.price) || 0);

  const currentSetEval = usingModifierSets
    ? validateModifierSetsSelection({ sets: modifierSets, qtyBySetAndMod })
    : null;

  const legacyTotal = !usingModifierSets
    ? (product.modifiers || []).reduce((acc, m) => {
        const qty = legacyQuantities[m.id] ?? 0;
        return acc + (parseFloat(m.price) || 0) * qty;
      }, 0)
    : 0;

  const finalPrice = round2(
    basePrice + (usingModifierSets ? currentSetEval.extrasTotal : legacyTotal)
  );

  const handleSubmit = () => {
    if (usingModifierSets) {
      const check = validateModifierSetsSelection({
        sets: modifierSets,
        qtyBySetAndMod,
      });
      if (!check.valid) {
        setShowErrors(true);
        return;
      }
      onAddCustomized(product, {
        modifierEntries: check.entries,
        quantity: 1,
      });
      onClose();
      return;
    }

    const finalSelectedMods = [];
    for (const mod of product.modifiers || []) {
      const qty = legacyQuantities[mod.id] ?? 0;
      for (let i = 0; i < qty; i++) {
        finalSelectedMods.push(mod);
      }
    }
    onAddCustomized(product, { legacyModifiers: finalSelectedMods, quantity: 1 });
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
                Base price: {formatCurrency(basePrice)}
              </p>
            </div>
          </div>
          <button
            type="button"
            aria-label="Close"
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
          {usingModifierSets ? (
            modifierSets.map((setObj) => (
              <ModifierSetSection
                key={setObj.id}
                resolvedSet={setObj}
                quantitiesByModifierId={qtyBySetAndMod[setObj.id] || {}}
                validationError={showErrors ? currentSetEval.errorsBySetId[setObj.id] || null : null}
                onChanged={(nextMap) => {
                  setQtyBySetAndMod((prev) => ({
                    ...prev,
                    [setObj.id]: nextMap,
                  }));
                }}
              />
            ))
          ) : product.modifiers && product.modifiers.length > 0 ? (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
              {product.modifiers.map((mod) => {
                const qty = legacyQuantities[mod.id] ?? 0;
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
                    }}
                  >
                    <div style={{ display: 'flex', flexDirection: 'column' }}>
                      <span style={{ fontWeight: 600, fontSize: '14px', color: 'var(--text-main, #0f172a)' }}>
                        {mod.name}
                      </span>
                      <span style={{ fontSize: '12px', fontWeight: 600, color: '#8b5cf6', marginTop: '2px' }}>
                        +{formatCurrency(mod.price)} each
                      </span>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                      <button
                        type="button"
                        aria-label="Decrease quantity"
                        disabled={qty <= 0}
                        onClick={() =>
                          setLegacyQuantities((prev) => ({
                            ...prev,
                            [mod.id]: Math.max(0, (prev[mod.id] ?? 0) - 1),
                          }))
                        }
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
                        }}
                      >
                        <HiMinus size={14} />
                      </button>
                      <div style={{ width: '36px', textAlign: 'center', fontSize: '14px', fontWeight: 800, color: qty > 0 ? '#8b5cf6' : '#94a3b8' }}>
                        {qty}
                      </div>
                      <button
                        type="button"
                        aria-label="Increase quantity"
                        onClick={() =>
                          setLegacyQuantities((prev) => ({
                            ...prev,
                            [mod.id]: (prev[mod.id] ?? 0) + 1,
                          }))
                        }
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
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '12px' }}>
            <span style={{ fontSize: '14px', fontWeight: 700, color: 'var(--text-main, #0f172a)' }}>
              Item Total:
            </span>
            <span style={{ fontSize: '18px', fontWeight: 800, color: '#059669' }}>
              {formatCurrency(finalPrice)}
            </span>
          </div>
          <div style={{ display: 'flex', gap: '10px' }}>
            <button
              type="button"
              onClick={onClose}
              style={{
                flex: '0 0 auto',
                padding: '12px 16px',
                borderRadius: '12px',
                border: '1px solid var(--border, #e2e8f0)',
                background: '#ffffff',
                color: 'var(--text-muted, #64748b)',
                fontWeight: 700,
                fontSize: '14px',
                cursor: 'pointer',
              }}
            >
              Cancel
            </button>
            <button
              type="button"
              className="submit-btn"
              onClick={handleSubmit}
              style={{
                flex: 1,
                padding: '12px 18px',
                borderRadius: '12px',
                fontWeight: 700,
                fontSize: '14.5px',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: '8px',
              }}
            >
              <HiShoppingCart size={17} />
              <span>Add to Cart · {formatCurrency(finalPrice)}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
