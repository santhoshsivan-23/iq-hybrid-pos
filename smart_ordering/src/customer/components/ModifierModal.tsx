import React, { useState } from 'react';
import { Product, ModifierGroup, ModifierOption } from '@/types';
import { CartModifier } from '../context/CartContext';
import { X, Check } from 'lucide-react';

interface ModifierModalProps {
  product: Product | null;
  onClose: () => void;
  onAddCustomized: (product: Product, selectedModifiers: CartModifier[]) => void;
}

export const ModifierModal: React.FC<ModifierModalProps> = ({
  product,
  onClose,
  onAddCustomized,
}) => {
  // Store selected options by groupId or flat
  const [selectedMap, setSelectedMap] = useState<Record<string, ModifierOption[]>>({});

  if (!product) return null;

  const basePrice = Number(product.price) || 0;

  // Determine groups: if product.modifier_groups has items, use them;
  // otherwise if legacy product.modifiers exists, wrap in a default group;
  // otherwise provide default add-ons for custom dish experience.
  const groups: ModifierGroup[] = (() => {
    if (product.modifier_groups && product.modifier_groups.length > 0) {
      return product.modifier_groups;
    }
    const legacyMods = (product as any).modifiers;
    if (Array.isArray(legacyMods) && legacyMods.length > 0) {
      return [
        {
          id: 'group_addons',
          group_name: 'Choice of Add-ons',
          min_selection: 0,
          max_selection: 5,
          options: legacyMods.map((m: any) => ({
            id: m.id || m.name,
            name: m.name,
            price: Number(m.price || 0),
          })),
        },
      ];
    }
    // Fallback default customizations for dish
    return [
      {
        id: 'group_size',
        group_name: 'Choose Portion Size',
        min_selection: 1,
        max_selection: 1,
        options: [
          { id: 'opt_regular', name: 'Regular Size', price: 0 },
          { id: 'opt_large', name: 'Large Size (+₹60)', price: 60 },
        ],
      },
      {
        id: 'group_extras',
        group_name: 'Extra Toppings & Add-ons',
        min_selection: 0,
        max_selection: 4,
        options: [
          { id: 'opt_extra_cheese', name: 'Extra Melted Cheese', price: 40 },
          { id: 'opt_spicy_sauce', name: 'Signature Spicy Dip', price: 25 },
          { id: 'opt_jalapenos', name: 'Crispy Jalapeños', price: 30 },
        ],
      },
    ];
  })();

  const handleSelectOption = (group: ModifierGroup, option: ModifierOption) => {
    const isSingleChoice = group.max_selection === 1;

    setSelectedMap((prev) => {
      const currentList = prev[group.id] || [];
      if (isSingleChoice) {
        return {
          ...prev,
          [group.id]: [option],
        };
      } else {
        const exists = currentList.some((o) => o.id === option.id);
        if (exists) {
          return {
            ...prev,
            [group.id]: currentList.filter((o) => o.id !== option.id),
          };
        } else {
          if (group.max_selection && currentList.length >= group.max_selection) {
            return prev; // Reached max allowed selections
          }
          return {
            ...prev,
            [group.id]: [...currentList, option],
          };
        }
      }
    });
  };

  // Calculate modifier total
  const allSelectedOptions: CartModifier[] = [];
  groups.forEach((g) => {
    const sel = selectedMap[g.id] || [];
    sel.forEach((opt) => {
      allSelectedOptions.push({
        id: opt.id,
        name: opt.name,
        price: opt.price,
        group_id: g.id,
        group_name: g.group_name,
      });
    });
  });

  const modifierTotal = allSelectedOptions.reduce((acc, m) => acc + (Number(m.price) || 0), 0);
  const finalPrice = parseFloat((basePrice + modifierTotal).toFixed(2));

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        {/* Header */}
        <div className="modal-sheet-header">
          <div>
            <h3 className="modal-sheet-title">Customize {product.name}</h3>
            <span style={{ fontSize: '13px', color: 'var(--text-muted)' }}>
              Base Price: <strong>₹{basePrice.toFixed(2)}</strong>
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

        {/* Groups & Options */}
        <div className="modal-sheet-body" style={{ maxHeight: '60vh', overflowY: 'auto' }}>
          {groups.map((group) => {
            const isSingle = group.max_selection === 1;
            const currentSel = selectedMap[group.id] || [];

            return (
              <div key={group.id} style={{ marginBottom: '20px' }}>
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    marginBottom: '8px',
                  }}
                >
                  <span style={{ fontWeight: 700, fontSize: '14.5px', color: 'var(--text-main)' }}>
                    {group.group_name}
                  </span>
                  <span
                    style={{
                      fontSize: '11px',
                      fontWeight: 600,
                      padding: '2px 8px',
                      borderRadius: '12px',
                      background: isSingle ? '#eff6ff' : '#ecfdf5',
                      color: isSingle ? '#2563eb' : '#059669',
                    }}
                  >
                    {isSingle ? 'Choose 1 (Required)' : `Optional (Up to ${group.max_selection || 5})`}
                  </span>
                </div>

                <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
                  {group.options.map((opt) => {
                    const isChecked = currentSel.some((o) => o.id === opt.id);

                    return (
                      <div
                        key={opt.id}
                        className={`modifier-option-row ${isChecked ? 'selected' : ''}`}
                        onClick={() => handleSelectOption(group, opt)}
                        style={{
                          cursor: 'pointer',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          padding: '10px 14px',
                          borderRadius: '10px',
                          border: isChecked ? '1.5px solid var(--primary, #10b981)' : '1px solid var(--border)',
                          background: isChecked ? 'rgba(16, 185, 129, 0.05)' : 'white',
                          transition: 'all 0.15s ease',
                        }}
                      >
                        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                          <input
                            type={isSingle ? 'radio' : 'checkbox'}
                            name={`group_${group.id}`}
                            checked={isChecked}
                            onChange={() => handleSelectOption(group, opt)}
                            style={{ width: '16px', height: '16px', accentColor: 'var(--primary, #10b981)' }}
                          />
                          <span style={{ fontWeight: 600, fontSize: '13.5px', color: 'var(--text-main)' }}>
                            {opt.name}
                          </span>
                        </div>

                        <span style={{ fontWeight: 700, fontSize: '13px', color: 'var(--primary, #10b981)' }}>
                          {opt.price > 0 ? `+₹${opt.price.toFixed(2)}` : 'Free'}
                        </span>
                      </div>
                    );
                  })}
                </div>
              </div>
            );
          })}
        </div>

        {/* Footer Button */}
        <div className="modal-sheet-footer">
          <button
            className="submit-btn"
            onClick={() => {
              onAddCustomized(product, allSelectedOptions);
              onClose();
            }}
          >
            Add Customized to Cart · ₹{finalPrice.toFixed(2)}
          </button>
        </div>
      </div>
    </div>
  );
};

export default ModifierModal;
