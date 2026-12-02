import React, { useState, useMemo } from 'react';
import { HiMinus, HiPlus, HiShoppingCart, HiChevronRight } from 'react-icons/hi2';
import { FaLayerGroup } from 'react-icons/fa6';
import ModifierSetSection from './ModifierSetSection';
import {
  formatCurrency,
  getSelectableModifierSets,
  validateModifierSetsSelection,
} from '../utils/modifierSelection';
import { round2 } from '../utils/pricing';

/**
 * Combo product customization dialog matching POS Frontend `ComboModifierSelectionDialog`:
 * renders all included items and independent modifier set sections per item.
 */
export default function ComboModal({
  product,
  onClose,
  onAddCombo,
}) {
  const comboItems = useMemo(
    () => (Array.isArray(product?.combo_items) ? product.combo_items : []),
    [product]
  );

  const setsByIndex = useMemo(
    () => comboItems.map((ci) => getSelectableModifierSets(ci)),
    [comboItems]
  );

  const anyModifiersExist = useMemo(
    () => setsByIndex.some((s) => s.length > 0),
    [setsByIndex]
  );

  const [selectionsByIndex, setSelectionsByIndex] = useState(() => {
    const init = {};
    setsByIndex.forEach((sets, idx) => {
      init[idx] = {};
      for (const s of sets) init[idx][s.id] = {};
    });
    return init;
  });
  const [comboQuantity, setComboQuantity] = useState(1);
  const [showErrors, setShowErrors] = useState(false);

  if (!product) return null;

  const basePrice = round2(parseFloat(product.price) || 0);

  const evaluateSelections = () => {
    let valid = true;
    let totalExtras = 0;
    const configs = [];
    const errorsByIndex = {};

    comboItems.forEach((ci, idx) => {
      const sets = setsByIndex[idx] || [];
      const qtyMap = selectionsByIndex[idx] || {};
      const res = validateModifierSetsSelection({
        sets,
        qtyBySetAndMod: qtyMap,
        includedProduct: ci,
      });
      if (!res.valid) {
        valid = false;
        errorsByIndex[idx] = res.errorsBySetId;
      }
      totalExtras = round2(totalExtras + res.extrasTotal);
      configs.push({
        included_product_id: parseInt(ci.id ?? ci.item_product_id, 10),
        included_product_name: String(ci.name || '').trim(),
        included_product_price: round2(parseFloat(ci.price) || 0),
        modifiers: res.entries,
      });
    });

    return {
      valid,
      totalExtras: round2(totalExtras),
      configs,
      errorsByIndex,
    };
  };

  const current = evaluateSelections();
  const unitPrice = round2(basePrice + current.totalExtras);
  const extendedTotal = round2(unitPrice * comboQuantity);

  const handleSubmit = () => {
    const check = evaluateSelections();
    if (!check.valid) {
      setShowErrors(true);
      return;
    }
    onAddCombo(product, {
      comboSelections: check.configs,
      quantity: comboQuantity,
    });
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
                background: '#fef3c7',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                color: '#d97706',
                flexShrink: 0,
              }}
            >
              <FaLayerGroup size={18} />
            </div>
            <div>
              <h3 className="modal-sheet-title" style={{ margin: 0, fontSize: '16px', fontWeight: 800 }}>
                {product.name}
              </h3>
              <p style={{ margin: '2px 0 0 0', fontSize: '12px', color: 'var(--text-muted, #64748b)' }}>
                {anyModifiersExist
                  ? `Combo Base: ${formatCurrency(basePrice)} · Customize included items`
                  : `Combo Package (${comboItems.length} items included)`}
              </p>
            </div>
          </div>
          <button
            type="button"
            aria-label="Close"
            style={{ background: 'none', border: 'none', fontSize: '24px', color: 'var(--text-muted)', cursor: 'pointer', padding: '4px', lineHeight: 1 }}
            onClick={onClose}
          >
            &times;
          </button>
        </div>

        <div className="modal-sheet-body" style={{ padding: '16px 20px', maxHeight: '58vh', overflowY: 'auto' }}>
          {product.subtitle && (
            <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginBottom: '12px' }}>
              {product.subtitle}
            </p>
          )}

          {comboItems.length > 0 ? (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
              {comboItems.map((ci, idx) => {
                const sets = setsByIndex[idx] || [];
                const itemErrors = current.errorsByIndex[idx] || {};

                return (
                  <div
                    key={`${ci.id ?? ci.item_product_id}_${idx}`}
                    style={{
                      padding: '12px',
                      background: '#ffffff',
                      border: '1px solid #e5e7eb',
                      borderRadius: '12px',
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '8px' }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                        <HiChevronRight size={17} color="#d97706" />
                        <span style={{ fontSize: '14px', fontWeight: 800, color: 'var(--text-main, #0f172a)' }}>
                          {ci.name}
                        </span>
                      </div>
                      {sets.length === 0 && (
                        <span style={{ fontSize: '11.5px', fontWeight: 600, color: '#16a34a' }}>
                          Included
                        </span>
                      )}
                    </div>

                    {sets.length > 0 && (
                      <div style={{ marginTop: '10px' }}>
                        {sets.map((s) => (
                          <ModifierSetSection
                            key={s.id}
                            resolvedSet={s}
                            quantitiesByModifierId={selectionsByIndex[idx]?.[s.id] || {}}
                            validationError={showErrors ? itemErrors[s.id] || null : null}
                            onChanged={(nextMap) => {
                              setSelectionsByIndex((prev) => ({
                                ...prev,
                                [idx]: {
                                  ...(prev[idx] || {}),
                                  [s.id]: nextMap,
                                },
                              }));
                            }}
                          />
                        ))}
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          ) : (
            <p style={{ color: 'var(--text-muted)', fontSize: '13px' }}>No sub-items configured for this combo.</p>
          )}

          {/* Combo Quantity Bar */}
          <div
            style={{
              marginTop: '12px',
              padding: '8px 12px',
              background: '#fffbeb',
              borderRadius: '10px',
              border: '1px solid #fde68a',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
            }}
          >
            <span style={{ fontSize: '12.5px', fontWeight: 700, color: '#92400e' }}>
              Combo Quantity
            </span>
            <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
              <button
                type="button"
                aria-label="Decrease combo quantity"
                disabled={comboQuantity <= 1}
                onClick={() => setComboQuantity((q) => Math.max(1, q - 1))}
                style={{
                  width: '30px',
                  height: '30px',
                  borderRadius: '8px',
                  border: `1px solid ${comboQuantity > 1 ? '#d1d5db' : '#e2e8f0'}`,
                  background: comboQuantity > 1 ? '#ffffff' : '#f1f5f9',
                  color: comboQuantity > 1 ? '#0f172a' : '#cbd5e1',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: comboQuantity > 1 ? 'pointer' : 'not-allowed',
                  padding: 0,
                }}
              >
                <HiMinus size={14} />
              </button>
              <span style={{ width: '36px', textAlign: 'center', fontSize: '14px', fontWeight: 800, color: '#92400e' }}>
                {comboQuantity}
              </span>
              <button
                type="button"
                aria-label="Increase combo quantity"
                onClick={() => setComboQuantity((q) => q + 1)}
                style={{
                  width: '30px',
                  height: '30px',
                  borderRadius: '8px',
                  border: '1px solid #c4b5fd',
                  background: '#ede9fe',
                  color: '#7c3aed',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                  padding: 0,
                }}
              >
                <HiPlus size={14} />
              </button>
            </div>
          </div>
        </div>

        <div className="modal-sheet-footer" style={{ padding: '14px 20px', borderTop: '1px solid var(--border)' }}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '12px' }}>
            <div>
              <div style={{ fontSize: '13.5px', fontWeight: 700, color: 'var(--text-main, #0f172a)' }}>
                {comboQuantity > 1 ? `Total (${comboQuantity} combos):` : 'Combo Price:'}
              </div>
              {current.totalExtras > 0 && (
                <div style={{ fontSize: '11px', color: 'var(--text-muted, #64748b)' }}>
                  Base {formatCurrency(basePrice)} + Extras {formatCurrency(current.totalExtras)}
                </div>
              )}
            </div>
            <span style={{ fontSize: '18px', fontWeight: 800, color: '#059669' }}>
              {formatCurrency(extendedTotal)}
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
              <span>Add to Cart · {formatCurrency(extendedTotal)}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
