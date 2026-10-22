export type TableStatus = 'Available' | 'Occupied' | 'Reserved';

export interface Table {
  id: string;
  table_number: string;
  floor_id: string;
  floor_name?: string;
  seating_capacity: number;
  status: TableStatus;
  active_order_id?: string | null;
  qr_code_url?: string;
  created_at?: any;
  updated_at?: any;
}

export interface Floor {
  id: string;
  name: string;
  level?: number;
  display_order?: number;
  tables_count?: number;
}

export interface TableQRData {
  tableId: string;
  tableNumber: string;
  businessId: string;
  qrUrl: string;
  qrImageDataUri?: string;
}
