export interface ComboItem {
  product_id: string;
  product_name: string;
  quantity: number;
  extra_price?: number;
}

export interface SelectedComboChoice {
  group_title?: string;
  product_id: string;
  product_name: string;
  extra_price?: number;
}
