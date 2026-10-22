export type CategoryStatus = 'Active' | 'Inactive';

export interface Category {
  id: string;
  name: string;
  description?: string;
  image_url?: string;
  sort_order: number;
  status: CategoryStatus;
  products_count?: number;
  created_at?: any;
  updated_at?: any;
}
