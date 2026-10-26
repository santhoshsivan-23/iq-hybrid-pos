import { SelectedModifier } from './modifier';
import { SelectedComboChoice } from './combo';

export type OrderStatus = 'Placed' | 'Processing' | 'KitchenIn' | 'Completed' | 'Cancelled';
export type PaymentStatus = 'Pending' | 'Paid' | 'PartiallyPaid' | 'Refunded';

export interface OrderItem {
  product_id: string;
  product_name: string;
  quantity: number;
  price: number;
  total: number;
  selected_modifiers?: SelectedModifier[];
  combo_selections?: SelectedComboChoice[];
  special_notes?: string;
  batch_id?: number;
}

export interface Order {
  id: string;
  order_number: string;
  table_id: string;
  table_number: string;
  customer_id?: string;
  customer_name?: string;
  customer_phone?: string;
  items: OrderItem[];
  subtotal: number;
  tax_percentage: number;
  tax_amount: number;
  discount_amount?: number;
  grand_total: number;
  order_type?: string;
  terminal_name?: string;
  terminal_type?: string;
  order_status: OrderStatus;
  payment_status?: PaymentStatus;
  payment_method?: string;
  created_at: any;
  updated_at?: any;
}
