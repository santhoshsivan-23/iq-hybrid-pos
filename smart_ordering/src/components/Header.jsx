import React from 'react';
import { HiOutlineUser, HiUser } from 'react-icons/hi2';

export default function Header({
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
      {/* ── LEFT: Brand Logo ── */}
      <div className="header-left" onClick={onOpenMenu} title="IQ Smart Ordering">
        <div className="header-brand-badge">IQ</div>
        <div className="header-brand-title">
          <span className="header-brand-name">Smart Ordering</span>
        </div>
      </div>

      {/* ── CENTER: Prominent Current Table Name or Takeaway Pill ── */}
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

      {/* ── RIGHT: User Name & Profile Icon ── */}
      <div className="header-right">
        {customer ? (
          <button
            className="header-profile-btn"
            onClick={onOpenAccount}
            title={`Account: ${customer.name}`}
          >
            <span className="header-user-name">{userName}</span>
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
