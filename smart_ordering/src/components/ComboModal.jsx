import React from 'react';

export default function ComboModal({
  product,
  onClose,
  onAddCombo,
}) {
  if (!product) return null;

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        <div className="modal-sheet-header">
          <h3 className="modal-sheet-title">🍱 {product.name}</h3>
          <button
            style={{ background: 'none', border: 'none', fontSize: '20px', cursor: 'pointer' }}
            onClick={onClose}
          >
            &times;
          </button>
        </div>

        <div className="modal-sheet-body">
          <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginBottom: '14px' }}>
            {product.subtitle || 'Complete bundled meal combo.'}
          </p>

          <div style={{ fontWeight: 700, fontSize: '14px', marginBottom: '10px' }}>Items Included in this Combo:</div>

          {product.combo_items && product.combo_items.length > 0 ? (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
              {product.combo_items.map((ci) => (
                <div
                  key={ci.id}
                  style={{
                    padding: '10px 12px',
                    background: '#f8fafc',
                    border: '1px solid var(--border)',
                    borderRadius: '8px',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '8px',
                    fontSize: '13.5px',
                    fontWeight: 600,
                  }}
                >
                  <span>✓</span>
                  <span>{ci.name}</span>
                </div>
              ))}
            </div>
          ) : (
            <p style={{ color: 'var(--text-muted)', fontSize: '13px' }}>Combo bundle items details.</p>
          )}
        </div>

        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            onClick={() => {
              onAddCombo(product);
              onClose();
            }}
          >
            Add Combo to Cart · ₹{parseFloat(product.price).toFixed(2)}
          </button>
        </div>
      </div>
    </div>
  );
}
