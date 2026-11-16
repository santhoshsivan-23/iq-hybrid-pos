import React from 'react';
import { MdTableRestaurant, MdRestaurantMenu } from 'react-icons/md';
import { HiBolt, HiOutlineClipboardDocumentCheck, HiOutlineCreditCard } from 'react-icons/hi2';

export default function TableAvailableView({
  tableNameDisplay,
  onStartNewOrder,
}) {
  return (
    <div className="table-status-hero-card animate-fade-in">
      <div className="table-status-icon-lg available">
        <MdTableRestaurant size={42} />
      </div>
      <h2 className="table-status-title-lg">{tableNameDisplay}</h2>
      <p className="table-status-desc-lg">
        Table is available
        <br />
        for a new order.
      </p>

      <div className="hero-feature-tags">
        <span className="hero-feature-tag">
          <HiBolt size={15} style={{ color: '#f59e0b', flexShrink: 0 }} />
          <span>Instant Kitchen Sync</span>
        </span>
        <span className="hero-feature-tag">
          <HiOutlineClipboardDocumentCheck size={16} style={{ color: '#10b981', flexShrink: 0 }} />
          <span>Live Bill Tracking</span>
        </span>
        <span className="hero-feature-tag">
          <HiOutlineCreditCard size={16} style={{ color: '#6366f1', flexShrink: 0 }} />
          <span>Flexible Payments</span>
        </span>
      </div>

      <button
        className="submit-btn"
        style={{
          maxWidth: '280px',
          margin: '0 auto',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: '8px',
        }}
        onClick={onStartNewOrder}
      >
        <MdRestaurantMenu size={20} />
        <span>Start New Order</span>
      </button>
    </div>
  );
}
