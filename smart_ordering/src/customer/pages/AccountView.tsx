import React from 'react';
import { Customer } from '@/types';
import { User, Phone, MapPin, LogOut, ArrowLeft, Utensils } from 'lucide-react';

interface AccountViewProps {
  customer: Customer | null;
  tableNameDisplay: string;
  tableId: string | null;
  onLogout: () => void;
  onBackToMenu: () => void;
}

export const AccountView: React.FC<AccountViewProps> = ({
  customer,
  tableNameDisplay,
  tableId,
  onLogout,
  onBackToMenu,
}) => {
  if (!customer) {
    return (
      <div className="table-status-hero-card animate-fade-in" style={{ maxWidth: '440px', margin: '32px auto 24px' }}>
        <div className="table-status-icon-lg occupied">
          <User size={32} />
        </div>
        <h2 className="table-status-title-lg">Not Signed In</h2>
        <p className="table-status-desc-lg">
          Please sign in to view your profile and active table orders.
        </p>
        <button
          className="submit-btn"
          style={{ maxWidth: '240px', margin: '16px auto 0' }}
          onClick={onBackToMenu}
        >
          Go to Menu
        </button>
      </div>
    );
  }

  return (
    <div className="animate-fade-in">
      <div className="current-order-card" style={{ padding: '32px 24px' }}>
        {/* Header */}
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            borderBottom: '1.5px solid var(--border)',
            paddingBottom: '18px',
            marginBottom: '24px',
          }}
        >
          <div>
            <div
              style={{
                fontSize: '12px',
                fontWeight: 800,
                color: 'var(--text-muted)',
                textTransform: 'uppercase',
                letterSpacing: '0.6px',
              }}
            >
              Customer Profile
            </div>
            <h1 className="current-order-title" style={{ fontSize: '24px', marginTop: '2px' }}>
              My Account
            </h1>
          </div>
          <button
            className="btn-view-active-order"
            style={{
              color: 'var(--text-main)',
              background: 'var(--bg-card-subtle)',
              borderColor: 'var(--border)',
              display: 'flex',
              alignItems: 'center',
              gap: '6px',
            }}
            onClick={onBackToMenu}
          >
            <ArrowLeft size={16} />
            <span>Back to Menu</span>
          </button>
        </div>

        {/* Customer Avatar & Hero */}
        <div style={{ textAlign: 'center', marginBottom: '28px' }}>
          <div
            style={{
              width: '80px',
              height: '80px',
              borderRadius: '50%',
              background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
              color: 'white',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              margin: '0 auto 16px',
              boxShadow: '0 6px 20px rgba(16, 185, 129, 0.35)',
            }}
          >
            <User size={38} />
          </div>
          <h2
            style={{
              fontFamily: 'var(--font-display)',
              fontSize: '22px',
              fontWeight: 800,
              color: 'var(--text-main)',
            }}
          >
            {customer.name}
          </h2>
          <span
            className="status-badge-lg completed"
            style={{ marginTop: '8px', padding: '4px 14px', fontSize: '12px' }}
          >
            ● Verified Customer
          </span>
        </div>

        {/* Details Card */}
        <div className="current-order-totals" style={{ padding: '20px', marginBottom: '28px' }}>
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              padding: '8px 0',
              borderBottom: '1px solid var(--border)',
            }}
          >
            <span style={{ fontSize: '13.5px', color: 'var(--text-muted)', fontWeight: 600 }}>
              Full Name:
            </span>
            <span style={{ fontSize: '15px', color: 'var(--text-main)', fontWeight: 800 }}>
              {customer.name}
            </span>
          </div>

          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              padding: '12px 0',
              borderBottom: '1px solid var(--border)',
            }}
          >
            <span style={{ fontSize: '13.5px', color: 'var(--text-muted)', fontWeight: 600 }}>
              Phone Number:
            </span>
            <span
              style={{
                fontSize: '15px',
                color: 'var(--text-main)',
                fontWeight: 800,
                letterSpacing: '0.5px',
                display: 'flex',
                alignItems: 'center',
                gap: '6px',
              }}
            >
              <Phone size={14} style={{ color: 'var(--primary, #10b981)' }} />
              {customer.phone}
            </span>
          </div>

          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              padding: '12px 0',
            }}
          >
            <span style={{ fontSize: '13.5px', color: 'var(--text-muted)', fontWeight: 600 }}>
              Current Table:
            </span>
            <span
              style={{
                fontSize: '14.5px',
                color: 'var(--primary-hover)',
                fontWeight: 800,
                display: 'flex',
                alignItems: 'center',
                gap: '6px',
              }}
            >
              <MapPin size={14} />
              {tableNameDisplay} (#{tableId || '—'})
            </span>
          </div>
        </div>

        {/* Action Buttons */}
        <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
          <button
            className="submit-btn"
            style={{
              background: 'linear-gradient(135deg, #ef4444 0%, #dc2626 100%)',
              boxShadow: '0 4px 16px rgba(239, 68, 68, 0.35)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '8px',
            }}
            onClick={onLogout}
          >
            <LogOut size={18} />
            <span>Sign Out</span>
          </button>

          <button
            className="btn-continue-ordering"
            style={{
              marginTop: '0',
              background: 'var(--bg-card-subtle)',
              color: 'var(--text-main)',
              border: '1.5px solid var(--border)',
              boxShadow: 'none',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '8px',
            }}
            onClick={onBackToMenu}
          >
            <Utensils size={18} />
            <span>Continue to Food Menu</span>
          </button>
        </div>
      </div>
    </div>
  );
};

export default AccountView;
