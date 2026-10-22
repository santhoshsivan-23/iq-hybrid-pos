export interface PaymentMethod {
  id: string;
  name: string;
  code: string;
  is_enabled: boolean;
  display_order: number;
}
