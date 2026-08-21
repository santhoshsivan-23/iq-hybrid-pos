import React from 'react';

export default function TableAvailableView({
  tableNameDisplay,
  onStartNewOrder,
}) {
  return (
    <div className="table-status-hero-card animate-fade-in">
      <div className="table-status-icon-lg available">✨</div>
      <h2 className="table-status-title-lg">{tableNameDisplay}</h2>
      <p className="table-status-desc-lg">
        Table is available
        <br />
        for a new order.
      </p>

      <div className="hero-feature-tags">
        <span className="hero-feature-tag">⚡ Instant Kitchen Sync</span>
        <span className="hero-feature-tag">📋 Live Bill Tracking</span>
        <span className="hero-feature-tag">💳 Flexible Payments</span>
      </div>

      <button
        className="submit-btn"
        style={{ maxWidth: '280px', margin: '0 auto' }}
        onClick={onStartNewOrder}
      >
        <span>🍽️</span>
        <span>Start New Order</span>
      </button>
    </div>
  );
}
