import React, { useState, useEffect } from 'react';
import { X } from 'lucide-react';
import { PaymentMethod } from '@/types';

interface PaymentModalProps {
  method: PaymentMethod | null;
  isOpen: boolean;
  onClose: () => void;
  onSave: (data: Partial<PaymentMethod>) => Promise<void>;
}

export const PaymentModal: React.FC<PaymentModalProps> = ({
  method,
  isOpen,
  onClose,
  onSave,
}) => {
  const [name, setName] = useState('');
  const [code, setCode] = useState('');
  const [order, setOrder] = useState('1');
  const [enabled, setEnabled] = useState(true);

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (method) {
      setName(method.name || '');
      setCode(method.code || '');
      setOrder(String(method.display_order || 1));
      setEnabled(method.is_enabled ?? true);
    } else {
      setName('');
      setCode('');
      setOrder('1');
      setEnabled(true);
    }
    setError('');
  }, [method, isOpen]);

  if (!isOpen) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) {
      setError('Payment method name is required.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      await onSave({
        name: name.trim(),
        code: code.trim() ? code.trim().toUpperCase() : name.trim().toUpperCase().replace(/\s+/g, '_'),
        display_order: Number(order) || 1,
        is_enabled: enabled,
      });
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to save payment method.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">
            {method ? `Edit Payment Method · ${method.name}` : 'Add Payment Gateway'}
          </h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit}>
          <div className="admin-modal-body">
            {error && (
              <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                {error}
              </div>
            )}

            <div className="admin-form-group">
              <label className="admin-label">Method Name *</label>
              <input
                type="text"
                required
                placeholder="e.g. UPI QR, Cash, Credit Card, Stripe"
                className="admin-input"
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Gateway Code</label>
              <input
                type="text"
                placeholder="e.g. UPI, CASH, CARD"
                className="admin-input"
                value={code}
                onChange={(e) => setCode(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Display Order</label>
              <input
                type="number"
                className="admin-input"
                value={order}
                onChange={(e) => setOrder(e.target.value)}
              />
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: '10px', marginTop: '6px' }}>
              <input
                type="checkbox"
                id="method-enabled"
                checked={enabled}
                onChange={(e) => setEnabled(e.target.checked)}
                style={{ width: '18px', height: '18px', accentColor: 'var(--primary)', cursor: 'pointer' }}
              />
              <label htmlFor="method-enabled" style={{ fontSize: '13.5px', fontWeight: 600, cursor: 'pointer' }}>
                Enable this payment method for checkout
              </label>
            </div>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Saving…' : 'Save Method'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default PaymentModal;
