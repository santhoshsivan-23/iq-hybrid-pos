import React from 'react';

export default function CurrentOrderView({
  tableNameDisplay,
  activeOrder,
  onContinueOrdering,
}) {
  if (!activeOrder) return null;

  const isKitchenIn = activeOrder.order_status === 'KitchenIn' || activeOrder.order_status === 'Processing';
  const isCompleted = activeOrder.order_status === 'Completed';

  return (
    <div className="animate-fade-in">
      <div className="current-order-card">
        <div className="current-order-header">
          <div>
            <div style={{ fontSize: '12px', fontWeight: 800, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.6px' }}>
              {tableNameDisplay} · Live Dining
            </div>
            <h1 className="current-order-title">Current Order</h1>
          </div>
          <div className="current-order-num">Order #{activeOrder.order_number}</div>
        </div>

        {/* Live Order Timeline */}
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', background: '#f8fafc', border: '1px solid var(--border)', borderRadius: '12px', padding: '12px 16px', margin: '14px 0 20px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '13px', fontWeight: 700, color: '#065f46' }}>
            <span style={{ width: '8px', height: '8px', borderRadius: '50%', background: '#10b981' }}></span>
            <span>Order Sent</span>
          </div>
          <span style={{ color: 'var(--border)', fontSize: '16px' }}>➔</span>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '13px', fontWeight: 700, color: isKitchenIn ? '#b45309' : 'var(--text-muted)' }}>
            <span style={{ width: '8px', height: '8px', borderRadius: '50%', background: isKitchenIn ? '#f59e0b' : '#cbd5e1' }}></span>
            <span>Kitchen Preparing</span>
          </div>
          <span style={{ color: 'var(--border)', fontSize: '16px' }}>➔</span>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '13px', fontWeight: 700, color: isCompleted ? '#065f46' : 'var(--text-muted)' }}>
            <span style={{ width: '8px', height: '8px', borderRadius: '50%', background: isCompleted ? '#10b981' : '#cbd5e1' }}></span>
            <span>Served</span>
          </div>
        </div>

        {/* Items List (e.g. Pizza × 10, Burger × 2) */}
        <div className="order-items-list">
          {activeOrder.items && activeOrder.items.length > 0 ? (
            activeOrder.items.map((item, idx) => (
              <div key={idx} className="order-item-row">
                <div style={{ display: 'flex', alignItems: 'flex-start', gap: '10px' }}>
                  <span className="order-item-qty">× {item.quantity}</span>
                  <div>
                    <div className="order-item-name">{item.product_name}</div>
                    {item.price && (
                      <div className="order-item-meta">₹{parseFloat(item.price).toFixed(2)} each</div>
                    )}
                  </div>
                </div>
                <div className="order-item-price">
                  ₹{parseFloat(item.total || item.price * item.quantity).toFixed(2)}
                </div>
              </div>
            ))
          ) : (
            <div style={{ color: 'var(--text-muted)', fontSize: '13.5px', textAlign: 'center', padding: '20px' }}>
              Order placed. Kitchen is preparing your dishes.
            </div>
          )}
        </div>

        {/* Totals Summary */}
        <div className="current-order-totals">
          <div className="order-total-row">
            <span>Subtotal</span>
            <span>₹{parseFloat(activeOrder.subtotal || 0).toFixed(2)}</span>
          </div>
          <div className="order-total-row">
            <span>Tax ({activeOrder.tax_percentage || 5}%)</span>
            <span>₹{parseFloat(activeOrder.tax_amount || 0).toFixed(2)}</span>
          </div>
          {activeOrder.round_off_amount && Math.abs(parseFloat(activeOrder.round_off_amount)) > 0.0001 && (
            <div
              className="order-total-row"
              style={{
                color: parseFloat(activeOrder.round_off_amount) > 0 ? '#10b981' : '#ef4444',
                fontWeight: 600,
              }}
            >
              <span>Round-Off {activeOrder.round_off_type ? `(${activeOrder.round_off_type})` : ''}</span>
              <span>
                {parseFloat(activeOrder.round_off_amount) > 0 ? '+' : ''}₹{parseFloat(activeOrder.round_off_amount).toFixed(2)}
              </span>
            </div>
          )}
          <div className="order-total-row grand">
            <span>Total:</span>
            <span>₹{parseFloat(activeOrder.payable_amount || activeOrder.grand_total || 0).toFixed(2)}</span>
          </div>
        </div>

        {/* Status Indicator */}
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginTop: '20px' }}>
          <span style={{ fontSize: '13.5px', fontWeight: 700, color: 'var(--text-muted)' }}>Status:</span>
          <span className="status-badge-lg processing">
            <span className="spinner-primary" style={{ width: '14px', height: '14px', borderWidth: '2px' }}></span>
            <span>{activeOrder.order_status === 'KitchenIn' ? 'Processing' : activeOrder.order_status}</span>
          </span>
        </div>

        {/* CONTINUE ORDERING BUTTON */}
        <button
          className="btn-continue-ordering"
          onClick={onContinueOrdering}
        >
          <span>➕</span>
          <span>Continue Ordering</span>
        </button>
      </div>
    </div>
  );
}
