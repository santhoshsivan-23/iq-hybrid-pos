export type TerminalType = 'Primary' | 'Sub';
export type TerminalStatus = 'Active' | 'Inactive';

export interface Terminal {
  id: string;
  terminal_name: string;
  terminal_code: string;
  terminal_type: TerminalType;
  status: TerminalStatus;
  print_receipt: boolean;
  created_by_username?: string;
  ip_address?: string;
  last_active?: any;
  created_at?: any;
  updated_at?: any;
}
