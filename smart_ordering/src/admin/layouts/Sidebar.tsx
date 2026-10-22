import React from 'react';
import { NavLink } from 'react-router-dom';
import {
  LayoutDashboard,
  QrCode,
  Package,
  Tags,
  Users,
  CreditCard,
  Monitor,
  UserCheck,
  Mail,
  ShieldCheck,
  LogOut,
  X,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { getInitials } from '@/shared/utils/formatters';

interface SidebarProps {
  isOpen: boolean;
  onClose: () => void;
}

const NAV_ITEMS = [
  { to: '/admin/dashboard', label: 'Dashboard', icon: LayoutDashboard },
  { to: '/admin/tables', label: 'Tables & QR Codes', icon: QrCode },
  { to: '/admin/products', label: 'Product Inventory', icon: Package },
  { to: '/admin/categories', label: 'Categories', icon: Tags },
  { to: '/admin/customers', label: 'Customers', icon: Users },
  { to: '/admin/payments', label: 'Payment Methods', icon: CreditCard },
  { to: '/admin/terminals', label: 'Terminals', icon: Monitor },
  { to: '/admin/users', label: 'Staff & Users', icon: UserCheck },
  { to: '/admin/email-settings', label: 'Email Settings', icon: Mail },
  { to: '/admin/superadmin', label: 'Super Admin', icon: ShieldCheck },
];

export const Sidebar: React.FC<SidebarProps> = ({ isOpen, onClose }) => {
  const { user, logout } = useAdminAuth();

  return (
    <>
      {isOpen && (
        <div
          style={{
            position: 'fixed',
            inset: 0,
            background: 'rgba(0,0,0,0.4)',
            zIndex: 49,
          }}
          onClick={onClose}
        />
      )}

      <aside className={`admin-sidebar ${isOpen ? 'open' : ''}`}>
        <div className="admin-sidebar-brand">
          <div className="brand-badge">IQ</div>
          <div>
            <div className="brand-title">Admin Panel</div>
            <div className="brand-sub">{user?.company_name || 'Restaurant POS'}</div>
          </div>
          <button
            onClick={onClose}
            className="mobile-menu-btn"
            style={{ marginLeft: 'auto', display: isOpen ? 'block' : 'none' }}
          >
            <X size={20} />
          </button>
        </div>

        <nav className="admin-nav-list">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            return (
              <NavLink
                key={item.to}
                to={item.to}
                onClick={onClose}
                className={({ isActive }) =>
                  `admin-nav-item ${isActive ? 'active' : ''}`
                }
              >
                <Icon size={18} />
                <span>{item.label}</span>
              </NavLink>
            );
          })}
        </nav>

        <div className="admin-sidebar-footer">
          <div className="admin-user-card">
            <div className="admin-avatar">
              {getInitials(user?.username || 'Admin')}
            </div>
            <div className="admin-user-info">
              <div className="admin-user-name">{user?.username || 'Admin User'}</div>
              <div className="admin-user-role">{user?.role || 'Admin'}</div>
            </div>
          </div>

          <button
            onClick={() => logout()}
            className="admin-btn admin-btn-secondary"
            style={{ width: '100%', fontSize: '13px', padding: '8px 12px' }}
          >
            <LogOut size={15} />
            <span>Sign Out</span>
          </button>
        </div>
      </aside>
    </>
  );
};

export default Sidebar;
