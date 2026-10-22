export interface CustomerSettings {
  register_with_password: boolean;
  enable_delivery_module: boolean;
  base_url?: string;
}

export interface TaxSettings {
  tax_percentage: number;
  tax_label?: string;
  inclusive?: boolean;
}

export interface BusinessSettings {
  business_id: string;
  store_name: string;
  currency_symbol: string;
  address?: string;
  phone?: string;
}

export interface EmailConfig {
  business_id: string;
  business_name?: string;
  sender_email?: string;
  client_id?: string;
  client_secret?: string;
  refresh_token?: string;
  sendgrid_api_key?: string;
  is_connected: boolean;
  last_tested?: any;
  status: 'Connected' | 'Pending' | 'Unconfigured';
}

export interface ReportJob {
  id: string;
  business_id: string;
  report_type: string;
  recipient_email: string;
  file_name: string;
  status: 'QUEUED' | 'DELIVERED' | 'FAILED';
  file_base64?: string;
  created_at: any;
  email_sent_at?: any;
  error_message?: string;
}
