import React, { useState } from 'react';
import { Product } from '@/types';
import { CartComboItem, CartModifier } from '../context/CartContext';
import { X, Check } from 'lucide-react';

interface ComboModalProps {
  product: Product | null;
  onClose: () => void;
  onAddCombo: (product: Product, modifiers?: CartModifier[], comboItems?: CartComboItem[]) => void;
}

export const ComboModal: React.FC<ComboModalProps> = ({
  product,
  onClose,
  onAddCombo,
}) => {
  const [selectedDrinks, setSelectedDrinks] = useState<string>('Cola');

  if (!product) return null;

  const comboItems: CartComboItem[] = (() => {
    if (product.combo_items && product.combo_items.length > 0) {
      return product.combo_items.map((ci: any) => ({
        id: ci.product_id || ci.id || ci.product_name || ci.name,
        name: ci.product_name || ci.name || 'Dish',
        quantity: ci.quantity || 1,
      }));
    }
    return [
      { id: 'item_1', name: 'Main Dish', quantity: 1 },
      { id: 'item_2', name: 'Crispy Side & Dip', quantity: 1 },
      { id: 'item_3', name: 'Chilled Drink', quantity: 1 },
    ];
  })();

  const handleAdd = () => {
    const customizedComboItems = comboItems.map((ci) => {
      if (ci.name.toLowerCase().includes('drink') || ci.name.toLowerCase().includes('beverage')) {
        return { ...ci, name: `${ci.name} (${selectedDrinks})` };
      }
      return ci;
    });

    onAddCombo(product, [], customizedComboItems);
    onClose();
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        {/* Header */}
        <div className="modal-sheet-header">
          <div>
            <h3 className="modal-sheet-title">🍱 {product.name}</h3>
            <span style={{ fontSize: '13px', color: 'var(--text-muted)' }}>
              Complete bundled combo meal
            </span>
          </div>
          <button
            style={{
              background: 'none',
              border: 'none',
              padding: '6px',
              cursor: 'pointer',
              color: 'var(--text-muted)',
              borderRadius: '50%',
            }}
            onClick={onClose}
            aria-label="Close"
          >
            <X size={20} />
          </button>
        </div>

        {/* Body */}
        <div className="modal-sheet-body">
          <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginBottom: '14px' }}>
            {product.description || 'Enjoy a complete meal combo curated with delicious pairings at great value.'}
          </p>

          <div style={{ fontWeight: 700, fontSize: '14px', marginBottom: '10px', color: 'var(--text-main)' }}>
            Items Included in this Combo:
          </div>

          <div style={{ display: 'flex', flexDirection: 'column', gap: '8px', marginBottom: '20px' }}>
            {comboItems.map((ci, idx) => (
              <div
                key={ci.id || idx}
                style={{
                  padding: '10px 14px',
                  background: '#f8fafc',
                  border: '1px solid var(--border)',
                  borderRadius: '10px',
                  display: 'flex',
                  alignItems: 'center',
                  gap: '10px',
                  fontSize: '13.5px',
                  fontWeight: 600,
                  color: 'var(--text-main)',
                }}
              >
                <div
                  style={{
                    width: '20px',
                    height: '20px',
                    borderRadius: '50%',
                    background: '#ecfdf5',
                    color: '#059669',
                    display: 'grid',
                    placeItems: 'center',
                    fontSize: '11px',
                    fontWeight: 800,
                  }}
                >
                  ✓
                </div>
                <span>
                  {ci.name} {ci.quantity && ci.quantity > 1 ? `(×${ci.quantity})` : ''}
                </span>
              </div>
            ))}
          </div>

          {/* Drink Selection */}
          <div style={{ marginBottom: '16px' }}>
            <label style={{ display: 'block', fontSize: '13.5px', fontWeight: 700, marginBottom: '8px', color: 'var(--text-main)' }}>
              Choose your beverage:
            </label>
            <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap' }}>
              {['Cola', 'Lemon Soda', 'Iced Tea', 'Orange Juice'].map((drink) => (
                <button
                  key={drink}
                  type="button"
                  onClick={() => setSelectedDrinks(drink)}
                  style={{
                    padding: '8px 14px',
                    borderRadius: '20px',
                    fontSize: '12.5px',
                    fontWeight: 600,
                    border: selectedDrinks === drink ? '1.5px solid var(--primary, #10b981)' : '1px solid var(--border)',
                    background: selectedDrinks === drink ? '#ecfdf5' : 'white',
                    color: selectedDrinks === drink ? '#059669' : 'var(--text-main)',
                    cursor: 'pointer',
                  }}
                >
                  {drink}
                </button>
              ))}
            </div>
          </div>
        </div>

        {/* Footer */}
        <div className="modal-sheet-footer">
          <button className="submit-btn" onClick={handleAdd}>
            Add Combo to Cart · ₹{parseFloat(String(product.price)).toFixed(2)}
          </button>
        </div>
      </div>
    </div>
  );
};

export default ComboModal;
