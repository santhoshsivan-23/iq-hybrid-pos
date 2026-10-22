export type UserRole = 'Owner' | 'Admin' | 'Staff' | 'Cashier' | 'Waiter' | 'Kitchen';
export type UserStatus = 'Active' | 'Inactive';

export interface User {
  id: string;
  username: string;
  email: string;
  role: UserRole;
  status: UserStatus;
  pin_code?: string;
  business_id: string;
  company_name?: string;
  created_at?: any;
  last_login?: any;
}

export interface SuperAdmin {
  id: string;
  username: string;
  email: string;
  is_super_admin: boolean;
  created_at?: any;
}

export interface AdminSession {
  token: string;
  user: User;
}
