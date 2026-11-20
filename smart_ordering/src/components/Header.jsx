import React from 'react';
import { HiOutlineUser, HiUser } from 'react-icons/hi2';

export default function Header({
  logoUrl = '',
  config = null,
  isTakeaway = false,
  tableId,
  tableNameDisplay,
  customer,
  onOpenAccount,
  onOpenAuth,
  onOpenMenu,
}) {
  const userName = customer ? customer.name.split(' ')[0] : 'Sign In';

  return (
    <header className="app-header">
      {/* ── LEFT: Brand Logo with Rounded Corners ── */}
      <div className="header-left" onClick={onOpenMenu} title="Smart Ordering" style={{ cursor: 'pointer', display: 'flex', alignItems: 'center', gap: '8px' }}>
        {logoUrl ? (
          <img
            src={logoUrl}
            alt="Logo"
            style={{
              maxHeight: '36px',
              maxWidth: '120px',
              borderRadius: '10px',
              objectFit: 'contain',
              background: '#ffffff',
              padding: '2px 6px',
              border: '1px solid #e2e8f0',
              boxShadow: '0 2px 6px rgba(0, 0, 0, 0.05)',
            }}
          />
        ) : (
          <>
            <div className="header-brand-badge">IQ</div>
            <div className="header-brand-title">
              <span className="header-brand-name">Smart Ordering</span>
            </div>
          </>
        )}
      </div>

      {/* ── CENTER: Takeaway or Dine-In / Table Pill ── */}
      <div className="header-center">
        {isTakeaway ? (
          <div
            className="header-table-pill"
            title="Takeaway Mode · Self Pickup"
            style={{
              borderColor: '#a7f3d0',
              background: '#ecfdf5',
              color: '#065f46',
              boxShadow: '0 2px 6px rgba(16, 185, 129, 0.15)',
            }}
          >
            <span className="table-pulse-dot" style={{ background: '#10b981' }} />
            <span className="header-table-title" style={{ fontWeight: 800 }}>Takeaway</span>
          </div>
        ) : tableId ? (
          <div className="header-table-pill" title={`Ordering for ${tableNameDisplay}`}>
            <span className="table-pulse-dot" />
            <span className="header-table-title">{tableNameDisplay}</span>
          </div>
        ) : (
          <div className="header-table-pill neutral">
            <span>Select Table</span>
          </div>
        )}
      </div>

      {/* ── RIGHT: Logged-in Customer Name & Below Headline Texts ── */}
      <div className="header-right">
        {customer ? (
          <button
            className="header-profile-btn"
            onClick={onOpenAccount}
            title={`Account: ${customer.name}`}
            style={{ display: 'flex', alignItems: 'center', gap: '8px' }}
          >
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', lineHeight: 1.15 }}>
              <span className="header-user-name" style={{ fontWeight: 800, fontSize: '13.5px' }}>
                {customer.name}
              </span>
            </div>
            <div className="header-avatar-badge">
              <HiUser size={15} />
            </div>
          </button>
        ) : (
          <button
            className="header-profile-btn"
            onClick={onOpenAuth}
            title="Sign In / Register"
          >
            <span className="header-user-name">Sign In</span>
            <div className="header-avatar-badge guest">
              <HiOutlineUser size={15} />
            </div>
          </button>
        )}
      </div>
    </header>
  );
}
