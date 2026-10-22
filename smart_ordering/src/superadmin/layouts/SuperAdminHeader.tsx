import React from 'react';
import { Menu, ShieldCheck, Activity, Globe } from 'lucide-react';
import { useSuperAdminAuth } from '../context/SuperAdminAuthContext';

interface SuperAdminHeaderProps {
  onToggleSidebar: () => void;
}

export const SuperAdminHeader: React.FC<SuperAdminHeaderProps> = ({ onToggleSidebar }) => {
  const { superAdmin } = useSuperAdminAuth();

  return (
    <header className="sa-header">
      <div style={{ display: 'flex', alignItems: 'center', gap: '16px' }}>
        <button
          onClick={onToggleSidebar}
          style={{
            background: 'none',
            border: 'none',
            color: '#f8fafc',
            cursor: 'pointer',
            padding: '6px',
            borderRadius: '8px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
          className="mobile-menu-btn"
        >
          <Menu size={22} />
        </button>

        <div>
          <div style={{ fontSize: '15px', fontWeight: 800, color: '#ffffff', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <ShieldCheck size={18} style={{ color: '#ef4444' }} />
            <span>Super Admin Platform Console</span>
          </div>
          <div style={{ fontSize: '11px', color: '#94a3b8' }}>
            Top-level system administration & centralized configurations
          </div>
        </div>
      </div>

      <div style={{ display: 'flex', alignItems: 'center', gap: '14px' }}>
        <div style={{
          display: 'flex',
          alignItems: 'center',
          gap: '6px',
          background: 'rgba(16, 185, 129, 0.1)',
          border: '1px solid rgba(16, 185, 129, 0.25)',
          padding: '6px 12px',
          borderRadius: '20px',
          fontSize: '12px',
          color: '#34d399',
          fontWeight: 700,
        }}>
          <span style={{
            width: '7px',
            height: '7px',
            borderRadius: '50%',
            background: '#10b981',
            boxShadow: '0 0 8px #10b981',
          }} />
          <span>System Live</span>
        </div>

        <div style={{
          display: 'flex',
          alignItems: 'center',
          gap: '6px',
          background: 'rgba(255, 255, 255, 0.04)',
          border: '1px solid #1e293b',
          padding: '6px 12px',
          borderRadius: '20px',
          fontSize: '12px',
          color: '#94a3b8',
        }}>
          <Globe size={14} />
          <span>Multi-Tenant</span>
        </div>
      </div>
    </header>
  );
};

export default SuperAdminHeader;
