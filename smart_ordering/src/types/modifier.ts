export interface ModifierOption {
  id: string;
  name: string;
  price: number;
  is_default?: boolean;
}

export interface ModifierGroup {
  id: string;
  group_name: string;
  min_selection: number; // 0 for optional, 1 for required
  max_selection: number; // 1 for single choice, >1 for multiple choices
  options: ModifierOption[];
}

export interface SelectedModifier {
  group_id: string;
  group_name: string;
  option_id: string;
  option_name: string;
  price: number;
}
