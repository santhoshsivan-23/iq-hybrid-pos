import { ComboItem } from './combo';
import { ModifierGroup } from './modifier';

export type ProductType = 'Normal' | 'Combo' | 'Modifier';

export interface Product {
  id: string;
  name: string;
  description?: string;
  price: number;
  cost_price?: number;
  barcode?: string;
  sku?: string;
  category_id: string;
  category_name?: string;
  product_type: ProductType;
  is_in_stock: boolean;
  stock_quantity?: number;
  tax_percentage?: number;
  image_url?: string;
  combo_items?: ComboItem[];
  modifier_groups?: ModifierGroup[];
  created_at?: any;
  updated_at?: any;
}

export type ProductDraft = Partial<Omit<Product, 'id'>> & {
  name: string;
  price: number;
  category_id: string;
  product_type: ProductType;
};

export interface BulkProductRow {
  key: string;
  name: string;
  category_id: string;
  price: string | number;
  cost_price?: string | number;
  barcode?: string;
  sku?: string;
  product_type: ProductType;
  is_in_stock: boolean;
  error?: string;
}
