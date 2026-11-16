import React from 'react';
import { HiOutlineUser, HiUser } from 'react-icons/hi2';

export default function Header({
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

      {/* ── CENTER: Prominent Current Table Name ── */}
      <div className="header-center">
        {tableId ? (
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
