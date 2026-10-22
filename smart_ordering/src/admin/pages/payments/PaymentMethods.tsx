import React, { useState, useEffect } from 'react';
import { CreditCard, Plus, Edit2, Trash2, CheckCircle, XCircle } from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { paymentService } from '@/services/paymentService';
import { PaymentMethod } from '@/types';
import PaymentModal from './PaymentModal';

import { useBusiness } from '@/shared/context/BusinessContext';

export const PaymentMethods: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [methods, setMethods] = useState<PaymentMethod[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingMethod, setEditingMethod] = useState<PaymentMethod | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);

  const loadData = async () => {
    try {
      const list = await paymentService.getPaymentMethods(false, businessId);
      setMethods(list);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load payment methods:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [businessId]);

  const handleSave = async (data: Partial<PaymentMethod>) => {
    if (editingMethod) {
      await paymentService.updatePaymentMethod(editingMethod.id, data, businessId);
    } else {
      await paymentService.addPaymentMethod(data, businessId);
    }
    await loadData();
  };

  const handleToggle = async (method: PaymentMethod) => {
    // Optimistic UI
    setMethods((prev) =>
      prev.map((m) => (m.id === method.id ? { ...m, is_enabled: !m.is_enabled } : m))
    );
    await paymentService.togglePaymentMethod(method.id, method.is_enabled, businessId);
  };

  const handleDelete = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this payment method?')) {
      await paymentService.deletePaymentMethod(id, businessId);
      await loadData();
    }
  };

  const enabledCount = methods.filter((m) => m.is_enabled).length;

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Payment Methods & Gateways</h1>
          <p className="admin-page-subtitle">
            Configure available payment options for POS cashiers and contactless smart ordering checkout.
          </p>
        </div>

        <button
          onClick={() => {
            setEditingMethod(null);
            setIsModalOpen(true);
          }}
          className="admin-btn admin-btn-primary"
        >
          <Plus size={16} />
          <span>Add Payment Method</span>
        </button>
      </div>

      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <CreditCard size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Configured Gateways ({methods.length})</h2>
          </div>
          <span className="badge-pill badge-success">{enabledCount} Active Gateways</span>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th>Method Name</th>
                <th>Gateway Code</th>
                <th>Display Order</th>
                <th>Status</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={5} style={{ textAlign: 'center', padding: '40px' }}>
                    <div className="spinner-primary"></div>
                  </td>
                </tr>
              ) : methods.length === 0 ? (
                <tr>
                  <td colSpan={5} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-muted)' }}>
                    No payment methods configured.
                  </td>
                </tr>
              ) : (
                methods.map((m) => (
                  <tr key={m.id}>
                    <td>
                      <span style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                        {m.name}
                      </span>
                    </td>
                    <td>
                      <span className="code-chip">{m.code}</span>
                    </td>
                    <td>
                      <span className="code-chip">#{m.display_order}</span>
                    </td>
                    <td>
                      <button
                        onClick={() => handleToggle(m)}
                        className={`admin-btn admin-btn-sm ${m.is_enabled ? 'admin-btn-secondary' : 'admin-btn-danger'}`}
                        style={{ fontSize: '12px', gap: '4px' }}
                      >
                        {m.is_enabled ? (
                          <>
                            <CheckCircle size={13} style={{ color: '#10b981' }} />
                            <span>Enabled</span>
                          </>
                        ) : (
                          <>
                            <XCircle size={13} />
                            <span>Disabled</span>
                          </>
                        )}
                      </button>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: '6px' }}>
                        <button
                          onClick={() => {
                            setEditingMethod(m);
                            setIsModalOpen(true);
                          }}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          title="Edit method"
                        >
                          <Edit2 size={13} />
                        </button>
                        <button
                          onClick={() => handleDelete(m.id)}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          style={{ color: '#ef4444' }}
                          title="Delete method"
                        >
                          <Trash2 size={13} />
                        </button>
                      </div>
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      <PaymentModal
        method={editingMethod}
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        onSave={handleSave}
      />
    </div>
  );
};

export default PaymentMethods;
