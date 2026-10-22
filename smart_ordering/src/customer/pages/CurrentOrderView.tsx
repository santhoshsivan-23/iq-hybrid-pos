import React from 'react';
import { Order } from '@/types';
import { Plus, Check, Clock, Utensils, CheckCircle2 } from 'lucide-react';

interface CurrentOrderViewProps {
  tableNameDisplay: string;
  activeOrder: Order | null;
  onContinueOrdering: () => void;
}

export const CurrentOrderView: React.FC<CurrentOrderViewProps> = ({
  tableNameDisplay,
  activeOrder,
  onContinueOrdering,
}) => {
  if (!activeOrder) return null;

  const status = activeOrder.order_status;
  const isKitchenIn = status === 'KitchenIn' || status === 'Processing';
  const isCompleted = status === 'Completed';

  // Group items by batch if multiple kitchen rounds exist
  const batches = (() => {
    const map = new Map<number, typeof activeOrder.items>();
    (activeOrder.items || []).forEach((item) => {
      const bId = item.batch_id || 1;
      if (!map.has(bId)) map.set(bId, []);
      map.get(bId)!.push(item);
    });
    return Array.from(map.entries()).sort(([a], [b]) => a - b);
  })();

  const hasMultipleBatches = batches.length > 1;

  return (
    <div className="animate-fade-in">
      <div className="current-order-card">
        {/* Header */}
        <div className="current-order-header">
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
              {tableNameDisplay} · Live Dining
            </div>
            <h1 className="current-order-title">Current Order</h1>
          </div>
          <div className="current-order-num">Order #{activeOrder.order_number}</div>
        </div>

        {/* Dynamic 3-Step Live Order Timeline */}
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            background: '#f8fafc',
            border: '1px solid var(--border)',
            borderRadius: '12px',
            padding: '14px 16px',
            margin: '14px 0 20px',
          }}
        >
          {/* Step 1: Order Sent */}
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '12.5px', fontWeight: 700, color: '#065f46' }}>
            <span
              style={{
                width: '18px',
                height: '18px',
                borderRadius: '50%',
                background: '#10b981',
                color: 'white',
                display: 'grid',
                placeItems: 'center',
                fontSize: '11px',
              }}
            >
              ✓
            </span>
            <span>Order Sent</span>
          </div>

          <span style={{ color: 'var(--border)', fontSize: '14px' }}>➔</span>

          {/* Step 2: Kitchen Preparing */}
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '8px',
              fontSize: '12.5px',
              fontWeight: 700,
              color: isKitchenIn || isCompleted ? '#b45309' : 'var(--text-muted)',
            }}
          >
            <span
              style={{
                width: '18px',
                height: '18px',
                borderRadius: '50%',
                background: isKitchenIn ? '#f59e0b' : isCompleted ? '#10b981' : '#cbd5e1',
                color: 'white',
                display: 'grid',
                placeItems: 'center',
                fontSize: '10px',
              }}
            >
              {isKitchenIn ? '●' : isCompleted ? '✓' : '2'}
            </span>
            <span>Kitchen Preparing</span>
          </div>

          <span style={{ color: 'var(--border)', fontSize: '14px' }}>➔</span>

          {/* Step 3: Served */}
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '8px',
              fontSize: '12.5px',
              fontWeight: 700,
              color: isCompleted ? '#065f46' : 'var(--text-muted)',
            }}
          >
            <span
              style={{
                width: '18px',
                height: '18px',
                borderRadius: '50%',
                background: isCompleted ? '#10b981' : '#cbd5e1',
                color: 'white',
                display: 'grid',
                placeItems: 'center',
                fontSize: '10px',
              }}
            >
              {isCompleted ? '✓' : '3'}
            </span>
            <span>Served</span>
          </div>
        </div>

        {/* Items List (With Incremental Batches Support) */}
        <div className="order-items-list">
          {batches.map(([batchNum, items]) => (
            <div key={batchNum} style={{ marginBottom: hasMultipleBatches ? '16px' : '0' }}>
              {hasMultipleBatches && (
                <div
                  style={{
                    fontSize: '11.5px',
                    fontWeight: 800,
                    color: 'var(--primary, #10b981)',
                    background: 'rgba(16, 185, 129, 0.08)',
                    padding: '4px 10px',
                    borderRadius: '6px',
                    marginBottom: '8px',
                    display: 'inline-block',
                    textTransform: 'uppercase',
                    letterSpacing: '0.5px',
                  }}
                >
                  Round {batchNum} {batchNum === 1 ? '(Initial Order)' : '(Added Batch)'}
                </div>
              )}

              {items.map((item, idx) => (
                <div key={idx} className="order-item-row">
                  <div style={{ display: 'flex', alignItems: 'flex-start', gap: '10px' }}>
                    <span className="order-item-qty">× {item.quantity}</span>
                    <div>
                      <div className="order-item-name">{item.product_name}</div>
                      {item.price && (
                        <div className="order-item-meta">₹{parseFloat(String(item.price)).toFixed(2)} each</div>
                      )}
                    </div>
                  </div>
                  <div className="order-item-price">
                    ₹{parseFloat(String(item.total || item.price * item.quantity)).toFixed(2)}
                  </div>
                </div>
              ))}
            </div>
          ))}

          {(!activeOrder.items || activeOrder.items.length === 0) && (
            <div style={{ color: 'var(--text-muted)', fontSize: '13.5px', textAlign: 'center', padding: '20px' }}>
              Order placed. Kitchen is preparing your dishes.
            </div>
          )}
        </div>

        {/* Totals Summary */}
        <div className="current-order-totals">
          <div className="order-total-row">
            <span>Subtotal</span>
            <span>₹{parseFloat(String(activeOrder.subtotal || 0)).toFixed(2)}</span>
          </div>
          <div className="order-total-row">
            <span>Tax ({activeOrder.tax_percentage || 5}%)</span>
            <span>₹{parseFloat(String(activeOrder.tax_amount || 0)).toFixed(2)}</span>
          </div>
          <div className="order-total-row grand">
            <span>Total:</span>
            <span>₹{parseFloat(String(activeOrder.grand_total || 0)).toFixed(2)}</span>
          </div>
        </div>

        {/* Status Indicator */}
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            marginTop: '20px',
          }}
        >
          <span style={{ fontSize: '13.5px', fontWeight: 700, color: 'var(--text-muted)' }}>Status:</span>
          <span className={`status-badge-lg ${isCompleted ? 'completed' : 'processing'}`}>
            {!isCompleted && (
              <span className="spinner-primary" style={{ width: '14px', height: '14px', borderWidth: '2px' }}></span>
            )}
            <span>{isCompleted ? 'Served / Completed' : isKitchenIn ? 'Kitchen Preparing' : activeOrder.order_status}</span>
          </span>
        </div>

        {/* CONTINUE ORDERING / ADD MORE ITEMS BUTTON */}
        <button
          className="btn-continue-ordering"
          onClick={onContinueOrdering}
          style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px' }}
        >
          <Plus size={18} />
          <span>Continue Ordering / Add More Dishes</span>
        </button>
      </div>
    </div>
  );
};

export default CurrentOrderView;
