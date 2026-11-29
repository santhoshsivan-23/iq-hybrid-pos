import React from 'react';
import { HiCheckCircle, HiOutlineShoppingBag, HiOutlineCreditCard } from 'react-icons/hi2';
import { MdRestaurantMenu } from 'react-icons/md';
import OrderCustomizationLines from '../components/OrderCustomizationLines';
import { extractOrderItemDisplay } from '../utils/modifierSelection';

export default function TakeawayOrderSuccessView({
  order,
  isTakeaway,
  onStartNewOrder,
}) {
  if (!order) return null;

  const isTakeawayOrder =
    isTakeaway !== undefined
      ? Boolean(isTakeaway)
      : order.is_takeaway !== undefined
        ? Boolean(order.is_takeaway)
        : true;

  const items = order.items || [];
  const grandTotal = Number(order.grand_total || order.payable_amount || 0).toFixed(2);
  const subtotal = Number(order.subtotal || 0).toFixed(2);
  const taxAmount = Number(order.tax_amount || 0).toFixed(2);
  const roundOffAmount = Number(order.round_off_amount || 0);

  return (
    <div className="animate-fade-in" style={{ maxWidth: '580px', margin: '0 auto', padding: '12px 0 32px' }}>
      <div className="current-order-card" style={{ padding: '36px 24px', textAlign: 'center' }}>
        {/* Success Icon */}
        <div
          style={{
            width: '76px',
            height: '76px',
            borderRadius: '50%',
            background: 'linear-gradient(135deg, #ecfdf5 0%, #d1fae5 100%)',
            color: '#059669',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            margin: '0 auto 16px',
            border: '2px solid #a7f3d0',
            boxShadow: '0 4px 16px rgba(16, 185, 129, 0.25)',
          }}
        >
          <HiCheckCircle size={48} />
        </div>

        <div
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: '6px',
            padding: '5px 14px',
            background: '#ecfdf5',
            color: '#065f46',
            borderRadius: '999px',
            fontSize: '12.5px',
            fontWeight: 800,
            textTransform: 'uppercase',
            letterSpacing: '0.6px',
            border: '1px solid #a7f3d0',
            marginBottom: '10px',
          }}
        >
          <HiOutlineShoppingBag size={14} />
          <span>Takeaway · Quick Sale Completed</span>
        </div>

        <h1
          style={{
            fontFamily: 'var(--font-display)',
            fontSize: '26px',
            fontWeight: 800,
            color: 'var(--text-main)',
            marginBottom: '6px',
          }}
        >
          Payment & Order Completed!
        </h1>

        <p style={{ fontSize: '14px', color: 'var(--text-muted)', marginBottom: '24px', lineHeight: 1.5 }}>
          Your takeaway order has been confirmed, paid via Card, and sent directly to the kitchen counter.
        </p>

        {/* Highlight Order Number Box */}
        <div
          style={{
            background: '#f8fafc',
            border: '2px dashed #cbd5e1',
            borderRadius: '16px',
            padding: '18px',
            marginBottom: '24px',
          }}
        >
          <div style={{ fontSize: '12px', fontWeight: 700, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.5px' }}>
            Pickup Token / Order Number
          </div>
          <div
            style={{
              fontFamily: 'var(--font-display)',
              fontSize: '32px',
              fontWeight: 800,
              color: '#059669',
              letterSpacing: '1px',
              marginTop: '4px',
            }}
          >
            {order.order_number || `ORD-${order.id}`}
          </div>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px', marginTop: '6px', fontSize: '13px', color: '#475569' }}>
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: '4px', fontWeight: 600 }}>
              <HiOutlineCreditCard size={15} color="#059669" /> Paid via {order.payment_method || 'Card'}
            </span>
            <span>•</span>
            <span>{order.created_at ? new Date(order.created_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : 'Just now'}</span>
          </div>
        </div>

        {/* Customer Details */}
        {(order.customer_name || order.customer_phone) && (
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              padding: '12px 16px',
              background: '#f1f5f9',
              borderRadius: '12px',
              marginBottom: '20px',
              fontSize: '13.5px',
            }}
          >
            <div style={{ textAlign: 'left' }}>
              <span style={{ color: 'var(--text-muted)', display: 'block', fontSize: '11px', textTransform: 'uppercase', fontWeight: 700 }}>
                Customer
              </span>
              <strong style={{ color: 'var(--text-main)' }}>{order.customer_name || 'Customer'}</strong>
            </div>
            {order.customer_phone && (
              <div style={{ textAlign: 'right' }}>
                <span style={{ color: 'var(--text-muted)', display: 'block', fontSize: '11px', textTransform: 'uppercase', fontWeight: 700 }}>
                  Phone
                </span>
                <strong style={{ color: 'var(--text-main)' }}>{order.customer_phone}</strong>
              </div>
            )}
          </div>
        )}

        {/* Order Items */}
        <div style={{ textAlign: 'left', marginBottom: '20px' }}>
          <div style={{ fontSize: '13px', fontWeight: 800, color: 'var(--text-muted)', textTransform: 'uppercase', marginBottom: '10px' }}>
            Order Items ({items.length})
          </div>
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
            {items.map((it, idx) => {
              const { mainName } = extractOrderItemDisplay(it);
              return (
              <div
                key={idx}
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'flex-start',
                  padding: '8px 0',
                  borderBottom: idx === items.length - 1 ? 'none' : '1px solid #f1f5f9',
                }}
              >
                <div style={{ minWidth: 0, flex: 1, paddingRight: '10px' }}>
                  <div style={{ fontSize: '14.5px', fontWeight: 700, color: 'var(--text-main)' }}>
                    {mainName}
                  </div>
                  <OrderCustomizationLines item={it} compact />
                  <div style={{ fontSize: '12px', color: 'var(--text-muted)' }}>
                    Qty: {it.quantity} × ₹{Number(it.price || 0).toFixed(2)}
                  </div>
                </div>
                <div style={{ fontWeight: 800, fontSize: '14px', color: 'var(--text-main)' }}>
                  ₹{Number(it.total || (it.price * it.quantity) || 0).toFixed(2)}
                </div>
              </div>
              );
            })}
          </div>
        </div>

        {/* Bill Summary */}
        <div className="current-order-totals" style={{ padding: '16px', marginBottom: '24px', textAlign: 'left' }}>
          <div className="order-total-row">
            <span>Subtotal</span>
            <span>₹{subtotal}</span>
          </div>
          {Array.isArray(order.tax_breakdown) && order.tax_breakdown.length > 0 && (order.tax_breakdown.length > 1 || !order.tax_breakdown[0].is_default) ? (
            order.tax_breakdown.map((t, idx) => (
              <div key={idx} className="order-total-row">
                <span>{t.name || 'Tax'}{Number(t.percentage) > 0 ? ` (${parseFloat(Number(t.percentage).toFixed(4))}%)` : ''}</span>
                <span>₹{Number(t.tax_amount || 0).toFixed(2)}</span>
              </div>
            ))
          ) : (
            <div className="order-total-row">
              <span>Tax ({order.tax_percentage || 5}%)</span>
              <span>₹{taxAmount}</span>
            </div>
          )}
          {roundOffAmount !== 0 && (
            <div className="order-total-row" style={{ color: roundOffAmount > 0 ? '#10b981' : '#ef4444' }}>
              <span>Round-Off</span>
              <span>{roundOffAmount > 0 ? '+' : ''}₹{roundOffAmount.toFixed(2)}</span>
            </div>
          )}
          <div className="order-total-row grand">
            <span>Total Paid (Card)</span>
            <span>₹{grandTotal}</span>
          </div>
        </div>

        {/* Notice */}
        <div
          style={{
            padding: '12px 16px',
            background: '#fffbeb',
            border: '1px solid #fef3c7',
            borderRadius: '12px',
            fontSize: '12.5px',
            color: '#92400e',
            lineHeight: 1.5,
            marginBottom: '24px',
            textAlign: 'center',
          }}
        >
          🔔 <strong>Kitchen Notification:</strong> Your food is being prepared at the counter. Please keep this screen open or quote <strong>{order.order_number || `ORD-${order.id}`}</strong> when collecting.
        </div>

        {/* Actions */}
        <button
          className="submit-btn"
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: '8px',
            margin: '0 auto',
          }}
          onClick={onStartNewOrder}
        >
          <MdRestaurantMenu size={20} />
          <span>{isTakeawayOrder ? 'Start Another Takeaway Order' : 'Start Another Dine-In Order'}</span>
        </button>
      </div>
    </div>
  );
}
