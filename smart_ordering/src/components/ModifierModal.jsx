import React, { useState } from 'react';

export default function ModifierModal({
  product,
  onClose,
  onAddCustomized,
}) {
  const [selectedModifiers, setSelectedModifiers] = useState([]);

  if (!product) return null;

  const basePrice = parseFloat(product.price) || 0;
  const modifierTotal = selectedModifiers.reduce((acc, m) => acc + (parseFloat(m.price) || 0), 0);
  const finalPrice = parseFloat((basePrice + modifierTotal).toFixed(2));

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        <div className="modal-sheet-header">
          <h3 className="modal-sheet-title">Customize {product.name}</h3>
          <button
            style={{ background: 'none', border: 'none', fontSize: '20px', cursor: 'pointer' }}
            onClick={onClose}
          >
            &times;
          </button>
        </div>

        <div className="modal-sheet-body">
          <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginBottom: '14px' }}>
            Base Price: <strong>₹{basePrice.toFixed(2)}</strong>
          </p>

          <div style={{ fontWeight: 700, fontSize: '14px', marginBottom: '10px' }}>Select Modifiers & Add-ons:</div>

          {product.modifiers && product.modifiers.length > 0 ? (
            product.modifiers.map((mod) => {
              const isChecked = selectedModifiers.some((m) => m.id === mod.id);
              return (
                <div
                  key={mod.id}
                  className={`modifier-option-row ${isChecked ? 'selected' : ''}`}
                  onClick={() => {
                    if (isChecked) {
                      setSelectedModifiers(selectedModifiers.filter((m) => m.id !== mod.id));
                    } else {
                      setSelectedModifiers([...selectedModifiers, mod]);
                    }
                  }}
                >
                  <div className="modifier-option-info">
                    <input type="checkbox" checked={isChecked} readOnly style={{ width: '16px', height: '16px' }} />
                    <span style={{ fontWeight: 600, fontSize: '13.5px' }}>{mod.name}</span>
                  </div>
                  <span style={{ fontWeight: 700, color: 'var(--primary)' }}>
                    +₹{parseFloat(mod.price).toFixed(2)}
                  </span>
                </div>
              );
            })
          ) : (
            <p style={{ color: 'var(--text-muted)', fontSize: '13px' }}>No modifier options configured.</p>
          )}
        </div>

        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            onClick={() => {
              onAddCustomized(product, selectedModifiers);
              onClose();
            }}
          >
            Add Customized to Cart · ₹{finalPrice.toFixed(2)}
          </button>
        </div>
      </div>
    </div>
  );
}
