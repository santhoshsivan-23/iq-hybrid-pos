import React from 'react';
import { HiMinus, HiPlus } from 'react-icons/hi2';
import { formatCurrency, formatSetRulesSummary } from '../utils/modifierSelection';

/**
 * Shared Modifier Set section with min/max enforcement and [- qty +] steppers
 * allowing the same modifier to be selected multiple times up to max_selection.
 * Mirrors POS Frontend `_ModifierSetSection`.
 */
export default function ModifierSetSection({
  resolvedSet,
  quantitiesByModifierId = {},
  onChanged,
  validationError = null,
}) {
  const mods = resolvedSet?.modifiers || [];
  const totalSelected = Object.values(quantitiesByModifierId).reduce(
    (sum, q) => sum + Math.max(0, parseInt(q, 10) || 0),
    0
  );
  const minSel = Math.max(0, parseInt(resolvedSet?.min_selection, 10) || 0);
  const maxSel = Math.max(1, parseInt(resolvedSet?.max_selection, 10) || 1);
  const isRequiredUnmet = totalSelected < minSel;
  const atMax = totalSelected >= maxSel;

  const badgeColors =
    minSel > 0
      ? totalSelected >= minSel
        ? { bg: '#dcfce7', color: '#15803d' }
        : { bg: '#fef3c7', color: '#b45309' }
      : { bg: '#eff6ff', color: '#1d4ed8' };

  const borderColor = validationError
    ? '#ef4444'
    : isRequiredUnmet
      ? '#f59e0b'
      : '#e2e8f0';

  const handleRowTap = (modId, qty) => {
    const next = { ...quantitiesByModifierId };
    if (maxSel === 1) {
      if (qty > 0) {
        delete next[modId];
      } else {
        Object.keys(next).forEach((k) => delete next[k]);
        next[modId] = 1;
      }
    } else if (!atMax) {
      next[modId] = qty + 1;
    } else if (qty > 0) {
      const updated = qty - 1;
      if (updated <= 0) delete next[modId];
      else next[modId] = updated;
    }
    onChanged(next);
  };

  const handleStep = (modId, qty, delta) => {
    const next = { ...quantitiesByModifierId };
    const updated = qty + delta;
    if (updated <= 0) delete next[modId];
    else next[modId] = updated;
    onChanged(next);
  };

  return (
    <div
      style={{
        marginBottom: '12px',
        padding: '12px',
        background: '#f8fafc',
        borderRadius: '12px',
        border: `${validationError ? '1.5px' : '1px'} solid ${borderColor}`,
      }}
    >
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: '8px',
        }}
      >
        <span
          style={{
            fontSize: '13.5px',
            fontWeight: 800,
            color: 'var(--text-main, #0f172a)',
          }}
        >
          {resolvedSet.name}
        </span>
        <span
          style={{
            padding: '3px 8px',
            borderRadius: '999px',
            fontSize: '11px',
            fontWeight: 700,
            background: badgeColors.bg,
            color: badgeColors.color,
            whiteSpace: 'nowrap',
          }}
        >
          {formatSetRulesSummary(resolvedSet)} ({totalSelected}/{maxSel})
        </span>
      </div>

      {validationError && (
        <div
          style={{
            marginTop: '6px',
            fontSize: '11.5px',
            fontWeight: 600,
            color: '#ef4444',
          }}
        >
          {validationError}
        </div>
      )}

      <div style={{ display: 'flex', flexDirection: 'column', gap: '6px', marginTop: '8px' }}>
        {mods.map((mod) => {
          const qty = Math.max(0, parseInt(quantitiesByModifierId[mod.id], 10) || 0);
          const canIncrement = !atMax;
          const canDecrement = qty > 0;
          const modPrice = parseFloat(mod.price) || 0;

          return (
            <div
              key={mod.id}
              onClick={() => handleRowTap(mod.id, qty)}
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                padding: '8px 10px',
                borderRadius: '10px',
                background: qty > 0 ? '#f3e8ff' : '#ffffff',
                border: `1px solid ${qty > 0 ? '#8b5cf6' : '#e5e7eb'}`,
                cursor: 'pointer',
                transition: 'all 0.15s ease',
              }}
            >
              <div style={{ display: 'flex', flexDirection: 'column', minWidth: 0, flex: 1 }}>
                <span
                  style={{
                    fontSize: '13px',
                    fontWeight: 700,
                    color: 'var(--text-main, #0f172a)',
                  }}
                >
                  {mod.name}
                </span>
                <span
                  style={{
                    fontSize: '11.5px',
                    fontWeight: 600,
                    color: 'var(--text-muted, #64748b)',
                  }}
                >
                  {modPrice > 0 ? `+${formatCurrency(modPrice)}` : 'No extra charge'}
                </span>
              </div>

              <div
                style={{ display: 'flex', alignItems: 'center', gap: '4px', flexShrink: 0 }}
                onClick={(e) => e.stopPropagation()}
              >
                <button
                  type="button"
                  aria-label={`Decrease ${mod.name}`}
                  disabled={!canDecrement}
                  onClick={() => handleStep(mod.id, qty, -1)}
                  style={{
                    width: '30px',
                    height: '30px',
                    borderRadius: '8px',
                    border: `1px solid ${canDecrement ? '#d1d5db' : '#e2e8f0'}`,
                    background: canDecrement ? '#ffffff' : '#f1f5f9',
                    color: canDecrement ? '#0f172a' : '#cbd5e1',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    cursor: canDecrement ? 'pointer' : 'not-allowed',
                    padding: 0,
                  }}
                >
                  <HiMinus size={14} />
                </button>
                <span
                  style={{
                    width: '32px',
                    textAlign: 'center',
                    fontSize: '13.5px',
                    fontWeight: 800,
                    color: qty > 0 ? '#7c3aed' : 'var(--text-muted, #64748b)',
                  }}
                >
                  {qty}
                </span>
                <button
                  type="button"
                  aria-label={`Increase ${mod.name}`}
                  disabled={!canIncrement}
                  onClick={() => handleStep(mod.id, qty, 1)}
                  style={{
                    width: '30px',
                    height: '30px',
                    borderRadius: '8px',
                    border: `1px solid ${canIncrement ? '#c4b5fd' : '#e2e8f0'}`,
                    background: canIncrement ? '#ede9fe' : '#f1f5f9',
                    color: canIncrement ? '#7c3aed' : '#cbd5e1',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    cursor: canIncrement ? 'pointer' : 'not-allowed',
                    padding: 0,
                  }}
                >
                  <HiPlus size={14} />
                </button>
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
