import React from 'react';
import { extractOrderItemDisplay, formatCurrency } from '../utils/modifierSelection';
import { round2 } from '../utils/pricing';

/**
 * Shared customization display lines for Cart items AND submitted Orders
 * (mirrors POS Frontend `CartCustomizationLinesView` & `ReceiptItem`).
 */
export default function OrderCustomizationLines({ item, compact = false }) {
  if (!item) return null;

  const isCombo = item.product_type === 'combo';
  const comboSelections = Array.isArray(item.combo_selections) ? item.combo_selections : [];
  const modifierEntries = Array.isArray(item.modifier_entries) ? item.modifier_entries : [];
  const legacyModifiers = Array.isArray(item.modifiers) ? item.modifiers : [];
  const fontSize = compact ? '11px' : '11.5px';

  // Cart item with structured combo_selections
  if (isCombo && comboSelections.length > 0) {
    return (
      <div style={{ marginTop: '3px', paddingLeft: '4px' }}>
        {comboSelections.map((ci, idx) => (
          <div key={`${ci.included_product_id}_${idx}`} style={{ marginBottom: '2px' }}>
            <div style={{ fontSize, fontWeight: 700, color: '#d97706' }}>
              &gt; {ci.included_product_name || ci.name}
            </div>
            {(ci.modifiers || []).map((m, mIdx) => {
              const qty = parseInt(m.quantity, 10) || 1;
              const unitP = parseFloat(m.unit_price) || 0;
              const qtyTxt = qty > 1 ? ` x${qty}` : '';
              const priceTxt = unitP > 0 ? ` (+${formatCurrency(round2(unitP * qty))})` : '';
              return (
                <div
                  key={`${m.modifier_id ?? mIdx}_${mIdx}`}
                  style={{ fontSize, fontWeight: 600, color: '#475569', paddingLeft: '10px' }}
                >
                  • {m.modifier_name}{qtyTxt}{priceTxt}
                </div>
              );
            })}
          </div>
        ))}
      </div>
    );
  }

  // Cart item with structured modifier_entries
  if (!isCombo && modifierEntries.length > 0) {
    return (
      <div style={{ marginTop: '3px', paddingLeft: '4px' }}>
        {modifierEntries.map((m, idx) => {
          const qty = parseInt(m.quantity, 10) || 1;
          const unitP = parseFloat(m.unit_price) || 0;
          const qtyTxt = qty > 1 ? ` (x${qty})` : '';
          const priceTxt = unitP > 0 ? ` (+${formatCurrency(round2(unitP * qty))})` : '';
          return (
            <div
              key={`${m.modifier_set_id ?? 0}_${m.modifier_id ?? idx}`}
              style={{ fontSize, fontWeight: 600, color: '#6d28d9' }}
            >
              • {m.modifier_name}{qtyTxt}{priceTxt}
            </div>
          );
        })}
      </div>
    );
  }

  // Submitted order item (or legacy cart item)
  if (typeof item.product_name === 'string' && item.product_name.includes('\n')) {
    const { subLines } = extractOrderItemDisplay(item);
    if (subLines.length > 0) {
      return (
        <div style={{ marginTop: '2px', paddingLeft: '4px' }}>
          {subLines.map((line, idx) => {
            const isComboLine = line.trim().startsWith('>');
            const indented = line.startsWith('  ');
            return (
              <div
                key={idx}
                style={{
                  fontSize,
                  fontWeight: isComboLine ? 700 : 600,
                  color: isComboLine ? '#d97706' : '#6d28d9',
                  paddingLeft: indented ? '10px' : '0px',
                }}
              >
                {line.trim()}
              </div>
            );
          })}
        </div>
      );
    }
  }

  // Structured backend order item (`combo_items` / `modifiers`) or legacy cart fallback
  if (isCombo && Array.isArray(item.combo_items) && item.combo_items.length > 0) {
    return (
      <div style={{ marginTop: '3px', paddingLeft: '4px' }}>
        {item.combo_items.map((ci, idx) => (
          <div key={`${ci.id ?? ci.product_id ?? idx}_${idx}`} style={{ marginBottom: '2px' }}>
            <div style={{ fontSize, fontWeight: 700, color: '#d97706' }}>
              &gt; {ci.name}
            </div>
            {(ci.modifiers || []).map((m, mIdx) => {
              const qty = parseInt(m.quantity, 10) || 1;
              const unitP = parseFloat(m.unit_price ?? m.price) || 0;
              const qtyTxt = qty > 1 ? ` x${qty}` : '';
              const priceTxt = unitP > 0 ? ` (+${formatCurrency(round2(unitP * qty))})` : '';
              return (
                <div key={mIdx} style={{ fontSize, fontWeight: 600, color: '#475569', paddingLeft: '10px' }}>
                  • {m.modifier_name || m.name}{qtyTxt}{priceTxt}
                </div>
              );
            })}
          </div>
        ))}
      </div>
    );
  }

  if (legacyModifiers.length > 0) {
    const agg = new Map();
    for (const m of legacyModifiers) {
      if (m.included_product_id != null) continue;
      const name = String(m.modifier_name ?? m.name ?? '').trim();
      if (!name) continue;
      const qty = parseInt(m.quantity, 10) || 1;
      const unitP = parseFloat(m.unit_price ?? m.price) || 0;
      const prev = agg.get(name);
      agg.set(name, { qty: (prev?.qty || 0) + qty, unitP });
    }
    if (agg.size > 0) {
      return (
        <div style={{ marginTop: '3px', paddingLeft: '4px' }}>
          {Array.from(agg.entries()).map(([name, info]) => {
            const qtyTxt = info.qty > 1 ? ` (x${info.qty})` : '';
            const priceTxt = info.unitP > 0 ? ` (+${formatCurrency(round2(info.unitP * info.qty))})` : '';
            return (
              <div key={name} style={{ fontSize, fontWeight: 600, color: '#6d28d9' }}>
                • {name}{qtyTxt}{priceTxt}
              </div>
            );
          })}
        </div>
      );
    }
  }

  return null;
}
