import React from 'react';

export default function Header({
  tableId,
  tableNameDisplay,
  customer,
  onOpenAccount,
  onOpenAuth,
}) {
  return (
    <header className="app-header">
      <div className="header-brand">
        <div className="brand-badge">IQ</div>
        <div>
          <div className="brand-text">Smart Ordering</div>
          <div className="brand-subtext">Restaurant Dine-In</div>
        </div>
      </div>

      <div className="header-actions">
        {/* Static Table Indicator (only visible when table is identified) */}
        {tableId && (
          <div className="header-table-badge" style={{ cursor: 'default' }}>
            <span className="table-dot"></span>
            <span>{tableNameDisplay}</span>
          </div>
        )}

        {customer ? (
          <button className="header-user-btn" onClick={onOpenAccount} title="View My Account / Profile">
            <span>👤 {customer.name.split(' ')[0]}</span>
            <span style={{ fontSize: '11px', color: 'var(--primary-hover)', fontWeight: 800 }}>Account</span>
          </button>
        ) : (
          <button className="header-user-btn" onClick={onOpenAuth}>
            <span>Sign In</span>
          </button>
        )}
      </div>
    </header>
  );
}
