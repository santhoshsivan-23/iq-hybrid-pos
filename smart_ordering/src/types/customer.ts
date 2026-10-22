export interface Customer {
  id: string;
  name: string;
  phone: string;
  email?: string;
  notes?: string;
  total_orders?: number;
  total_spent?: number;
  created_at?: any;
  updated_at?: any;
}

export interface CustomerSession {
  customer: Customer;
  token?: string;
}
