import React, { createContext, useContext, useState, useEffect } from 'react';
import { Product, ProductType } from '@/types';
import { settingsService } from '@/services/settingsService';
import { DEFAULT_BUSINESS_ID } from '@/config/firebase';

export interface CartModifier {
  id: string;
  name: string;
  price: number;
  group_id?: string;
  group_name?: string;
}

export interface CartComboItem {
  id: string;
  name: string;
  quantity?: number;
}

export interface CartItem {
  cartKey: string;
  product_id: string;
  product_name: string;
  product_type: ProductType | string;
  unitPrice: number;
  quantity: number;
  total: number;
  modifiers?: CartModifier[];
  combo_items?: CartComboItem[];
  image_url?: string;
}

export interface CartContextType {
  cart: CartItem[];
  cartSubtotal: number;
  cartTaxAmt: number;
  cartGrandTotal: number;
  cartItemCount: number;
  taxPercentage: number;
  showCartDrawer: boolean;
  setShowCartDrawer: (show: boolean) => void;
  toggleCartDrawer: () => void;
  modifierModalItem: Product | null;
  setModifierModalItem: (p: Product | null) => void;
  comboModalItem: Product | null;
  setComboModalItem: (p: Product | null) => void;
  addToCart: (product: Product, modifiers?: CartModifier[], comboItems?: CartComboItem[]) => void;
  updateCartQty: (cartKey: string, delta: number) => void;
  removeFromCart: (cartKey: string) => void;
  clearCart: () => void;
  getProductCartQty: (productId: string) => number;
}

const CartContext = createContext<CartContextType | undefined>(undefined);

export const CartProvider: React.FC<{ children: React.ReactNode; businessId?: string }> = ({
  children,
  businessId = DEFAULT_BUSINESS_ID,
}) => {
  const [cart, setCart] = useState<CartItem[]>(() => {
    try {
      const saved = localStorage.getItem('smart_ordering_cart');
      return saved ? JSON.parse(saved) : [];
    } catch {
      return [];
    }
  });

  const [taxPercentage, setTaxPercentage] = useState<number>(5.0);
  const [showCartDrawer, setShowCartDrawer] = useState<boolean>(false);
  const [modifierModalItem, setModifierModalItem] = useState<Product | null>(null);
  const [comboModalItem, setComboModalItem] = useState<Product | null>(null);

  // Sync cart to localStorage whenever changed
  useEffect(() => {
    localStorage.setItem('smart_ordering_cart', JSON.stringify(cart));
  }, [cart]);

  // Load dynamic tax percentage from business settings
  useEffect(() => {
    async function loadTax() {
      try {
        const taxSettings = await settingsService.getTaxSettings(businessId);
        if (taxSettings && typeof taxSettings.tax_percentage === 'number') {
          setTaxPercentage(taxSettings.tax_percentage);
        }
      } catch (err) {
        console.warn('Error loading tax settings in cart:', err);
      }
    }
    loadTax();
  }, [businessId]);

  const addToCart = (product: Product, modifiers: CartModifier[] = [], comboItems: CartComboItem[] = []) => {
    const isCombo = product.product_type?.toLowerCase() === 'combo';
    const modifierTotal = modifiers.reduce((acc, m) => acc + (Number(m.price) || 0), 0);
    const unitPrice = parseFloat((Number(product.price) + modifierTotal).toFixed(2));
    const modKey = modifiers.map((m) => m.id).sort().join('-');
    const cartKey = `${product.id}_${modKey}_${isCombo ? 'combo' : 'item'}`;

    setCart((prev) => {
      const existingIndex = prev.findIndex((item) => item.cartKey === cartKey);
      if (existingIndex !== -1) {
        const updated = [...prev];
        const newQty = updated[existingIndex].quantity + 1;
        updated[existingIndex].quantity = newQty;
        updated[existingIndex].total = parseFloat((newQty * updated[existingIndex].unitPrice).toFixed(2));
        return updated;
      } else {
        return [
          ...prev,
          {
            cartKey,
            product_id: product.id,
            product_name: product.name,
            product_type: product.product_type || 'Normal',
            unitPrice,
            quantity: 1,
            total: unitPrice,
            modifiers,
            combo_items: comboItems.length > 0 ? comboItems : (product.combo_items as any[]) || [],
            image_url: product.image_url,
          },
        ];
      }
    });
  };

  const updateCartQty = (cartKey: string, delta: number) => {
    setCart((prev) => {
      return prev
        .map((item) => {
          if (item.cartKey === cartKey) {
            const newQty = item.quantity + delta;
            if (newQty <= 0) return null;
            return {
              ...item,
              quantity: newQty,
              total: parseFloat((newQty * item.unitPrice).toFixed(2)),
            };
          }
          return item;
        })
        .filter(Boolean) as CartItem[];
    });
  };

  const removeFromCart = (cartKey: string) => {
    setCart((prev) => prev.filter((item) => item.cartKey !== cartKey));
  };

  const clearCart = () => {
    setCart([]);
  };

  const getProductCartQty = (productId: string) => {
    return cart
      .filter((item) => item.product_id === productId)
      .reduce((sum, item) => sum + item.quantity, 0);
  };

  const toggleCartDrawer = () => {
    setShowCartDrawer((prev) => !prev);
  };

  // Cart Calculations
  const cartSubtotal = parseFloat(cart.reduce((sum, item) => sum + item.total, 0).toFixed(2));
  const cartTaxAmt = parseFloat(((cartSubtotal * taxPercentage) / 100).toFixed(2));
  const cartGrandTotal = parseFloat((cartSubtotal + cartTaxAmt).toFixed(2));
  const cartItemCount = cart.reduce((sum, item) => sum + item.quantity, 0);

  return (
    <CartContext.Provider
      value={{
        cart,
        cartSubtotal,
        cartTaxAmt,
        cartGrandTotal,
        cartItemCount,
        taxPercentage,
        showCartDrawer,
        setShowCartDrawer,
        toggleCartDrawer,
        modifierModalItem,
        setModifierModalItem,
        comboModalItem,
        setComboModalItem,
        addToCart,
        updateCartQty,
        removeFromCart,
        clearCart,
        getProductCartQty,
      }}
    >
      {children}
    </CartContext.Provider>
  );
};

export function useCart(): CartContextType {
  const context = useContext(CartContext);
  if (!context) {
    throw new Error('useCart must be used within a CartProvider');
  }
  return context;
}

export default CartContext;
