import React from 'react';
import { Sparkles, Utensils, Zap, FileText, CreditCard } from 'lucide-react';

interface TableAvailableViewProps {
  tableNameDisplay: string;
  restaurantName?: string;
  onStartNewOrder: () => void;
}

export const TableAvailableView: React.FC<TableAvailableViewProps> = ({
  tableNameDisplay,
  restaurantName = 'IQ Smart Restaurant',
  onStartNewOrder,
}) => {
  return (
    <div className="table-status-hero-card animate-fade-in" style={{ maxWidth: '440px', margin: '32px auto 24px' }}>
      <div className="table-status-icon-lg available">
        <Sparkles size={34} style={{ color: '#10b981' }} />
      </div>

      <div style={{ fontSize: '13px', fontWeight: 800, color: 'var(--primary, #10b981)', textTransform: 'uppercase', letterSpacing: '0.6px', marginBottom: '4px' }}>
        {restaurantName}
      </div>

      <h2 className="table-status-title-lg" style={{ fontSize: '26px' }}>{tableNameDisplay}</h2>
      
      <p className="table-status-desc-lg">
        Welcome! Table is ready & available
        <br />
        for your dining order.
      </p>

      <div className="hero-feature-tags">
        <span className="hero-feature-tag">
          <Zap size={14} style={{ color: '#f59e0b', display: 'inline', marginRight: '4px' }} />
          Instant Kitchen Sync
        </span>
        <span className="hero-feature-tag">
          <FileText size={14} style={{ color: '#3b82f6', display: 'inline', marginRight: '4px' }} />
          Live Bill Tracking
        </span>
        <span className="hero-feature-tag">
          <CreditCard size={14} style={{ color: '#10b981', display: 'inline', marginRight: '4px' }} />
          Flexible Payments
        </span>
      </div>

      <button
        className="submit-btn"
        style={{ maxWidth: '280px', margin: '20px auto 0', display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px' }}
        onClick={onStartNewOrder}
      >
        <Utensils size={18} />
        <span>Start New Order</span>
      </button>
    </div>
  );
};

export default TableAvailableView;
