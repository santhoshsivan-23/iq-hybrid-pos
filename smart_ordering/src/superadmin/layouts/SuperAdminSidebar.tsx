import React from 'react';
import { NavLink } from 'react-router-dom';
import {
  LayoutDashboard,
  Building2,
  Mail,
  ShieldCheck,
  LogOut,
  X,
  UserCheck,
} from 'lucide-react';
import { useSuperAdminAuth } from '../context/SuperAdminAuthContext';
import { getInitials } from '@/shared/utils/formatters';

interface SuperAdminSidebarProps {
  isOpen: boolean;
  onClose: () => void;
}

const NAV_ITEMS = [
  { to: '/superadmin/dashboard', label: 'Dashboard & Metrics', icon: LayoutDashboard },
  { to: '/superadmin/businesses', label: 'Business Tenants', icon: Building2 },
  { to: '/superadmin/email-settings', label: 'Central Email Config', icon: Mail },
];

export const SuperAdminSidebar: React.FC<SuperAdminSidebarProps> = ({ isOpen, onClose }) => {
  const { superAdmin, logout } = useSuperAdminAuth();

  return (
    <>
      {isOpen && (
        <div
          style={{
            position: 'fixed',
            inset: 0,
            background: 'rgba(0,0,0,0.6)',
            zIndex: 49,
          }}
          onClick={onClose}
        />
      )}

      <aside className={`sa-sidebar ${isOpen ? 'open' : ''}`}>
        <div className="sa-sidebar-brand">
          <div className="sa-brand-badge">SA</div>
          <div>
            <div className="sa-brand-title">IQ Super Admin</div>
            <div className="sa-brand-sub">Platform Control</div>
          </div>
          <button
            onClick={onClose}
            style={{
              marginLeft: 'auto',
              background: 'none',
              border: 'none',
              color: '#94a3b8',
              cursor: 'pointer',
              display: isOpen ? 'block' : 'none',
            }}
          >
            <X size={20} />
          </button>
        </div>

        <nav className="sa-nav-list">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            return (
              <NavLink
                key={item.to}
                to={item.to}
                onClick={onClose}
                className={({ isActive }) => `sa-nav-item ${isActive ? 'active' : ''}`}
              >
                <Icon size={18} />
                <span>{item.label}</span>
              </NavLink>
            );
          })}
        </nav>

        <div className="sa-sidebar-footer">
          <div className="sa-admin-badge">
            <div className="sa-avatar">
              {getInitials(superAdmin?.username || 'SuperAdmin')}
            </div>
            <div>
              <div className="sa-admin-name">{superAdmin?.username || 'Super Admin'}</div>
              <div className="sa-admin-role">System Administrator</div>
            </div>
          </div>

          <button
            onClick={() => logout()}
            className="sa-btn sa-btn-secondary"
            style={{ width: '100%', padding: '9px 12px', fontSize: '13px' }}
          >
            <LogOut size={15} />
            <span>Sign Out</span>
          </button>
        </div>
      </aside>
    </>
  );
};

export default SuperAdminSidebar;
