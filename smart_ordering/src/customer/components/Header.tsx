import React from 'react';
import { Customer } from '@/types';
import { User, UtensilsCrossed } from 'lucide-react';

interface HeaderProps {
  tableId: string | null;
  tableNameDisplay: string;
  customer: Customer | null;
  onOpenAccount: () => void;
  onOpenAuth: () => void;
  onOpenMenu: () => void;
}

export const Header: React.FC<HeaderProps> = ({
  tableId,
  tableNameDisplay,
  customer,
  onOpenAccount,
  onOpenAuth,
  onOpenMenu,
}) => {
  const userName = customer ? customer.name.split(' ')[0] : 'Sign In';

  return (
    <header className="app-header">
      {/* ── LEFT: Brand Logo ── */}
      <div className="header-left" onClick={onOpenMenu} title="IQ Smart Ordering" role="button" tabIndex={0}>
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
              <User size={15} />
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
              <User size={15} />
            </div>
          </button>
        )}
      </div>
    </header>
  );
};

export default Header;
