export type TableStatus = 'Available' | 'Occupied' | 'Reserved';

export interface Table {
  id: string;
  table_number: string;
  table_name?: string;
  floor_id: string;
  floor_name?: string;
  seating_capacity: number;
  status: TableStatus;
  has_active_order?: boolean;
  active_order_id?: string | null;
  active_order_number?: string | null;
  qr_code_url?: string;
  doc_id?: string;
  created_at?: any;
  updated_at?: any;
}

export interface Floor {
  id: string;
  name: string;
  floor_name?: string;
  level?: number;
  display_order?: number;
  tables_count?: number;
  table_count?: number;
  doc_id?: string;
  created_at?: any;
  updated_at?: any;
}

export interface TableQRData {
  tableId: string;
  tableNumber: string;
  businessId: string;
  qrUrl: string;
  qrImageDataUri?: string;
}
