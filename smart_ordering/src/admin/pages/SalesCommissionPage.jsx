import React, { useEffect, useState } from 'react';
import {
  FiCheckCircle,
  FiDollarSign,
  FiLayers,
  FiPercent,
  FiSave,
  FiSliders,
} from 'react-icons/fi';
import { AdminApi } from '../adminApi';
import { AdminSelect, useAdminFeedback } from '../adminUi';
import './CustomersPage.css';

export default function SalesCommissionPage({ businessId, onNavigate }) {
  const { toast } = useAdminFeedback();

  const [commissionType, setCommissionType] = useState('None');
  const [minOrderAmount, setMinOrderAmount] = useState('0');
  const [fixedAmount, setFixedAmount] = useState('0');
  const [percentage, setPercentage] = useState('0');
  const [status, setStatus] = useState('Active');
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const loadConfig = async () => {
    setLoading(true);
    try {
      const res = await AdminApi.get(`/api/sales-commission/config${bizQuery}`);
      const c = res?.config || {};
      setCommissionType(c.commission_type || 'None');
      setMinOrderAmount(String(c.minimum_order_amount ?? 0));
      setFixedAmount(String(c.fixed_commission_amount ?? 0));
      setPercentage(String(c.commission_percentage ?? 0));
      setStatus(c.status || 'Active');
    } catch (err) {
      toast(err.message || 'Failed to load sales commission configuration.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadConfig();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId]);

  const handleSave = async (e) => {
    e?.preventDefault();
    const minVal = parseFloat(minOrderAmount || '0');
    const fixedVal = parseFloat(fixedAmount || '0');
    const pctVal = parseFloat(percentage || '0');

    if (!Number.isFinite(minVal) || minVal < 0) {
      return toast('Minimum Order Amount must be 0 or greater.', 'error');
    }
    if (commissionType === 'Fixed' && (!Number.isFinite(fixedVal) || fixedVal < 0)) {
      return toast('Fixed Commission Amount must be 0 or greater.', 'error');
    }
    if (commissionType === 'Percentage' && (!Number.isFinite(pctVal) || pctVal < 0 || pctVal > 100)) {
      return toast('Commission Percentage must be between 0 and 100.', 'error');
    }

    setSaving(true);
    try {
      await AdminApi.put(`/api/sales-commission/config${bizQuery}`, {
        business_id: businessId,
        commission_type: commissionType,
        minimum_order_amount: minVal,
        fixed_commission_amount: commissionType === 'Fixed' ? fixedVal : 0,
        commission_percentage: commissionType === 'Percentage' ? pctVal : 0,
        status,
      });
      toast('Sales commission configuration saved.', 'success');
      await loadConfig();
    } catch (err) {
      toast(err.message || 'Failed to save commission settings.', 'error');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="usr-page">
      <header className="usr-header">
        <div className="usr-header-left">
          <div className="usr-header-icon">
            <FiPercent />
          </div>
          <div>
            <h1>Sales Commission Configuration</h1>
            <p>Configure default Fixed or Percentage commission rules with minimum order thresholds.</p>
          </div>
        </div>
        {onNavigate ? (
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            onClick={() => onNavigate('commission-groups')}
          >
            <FiLayers />
            <span>Manage Commission Groups</span>
          </button>
        ) : null}
      </header>

      <section className="usr-main-card" style={{ padding: 24 }}>
        {loading ? (
          <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
            Loading commission configuration…
          </div>
        ) : (
          <form onSubmit={handleSave}>
            <div className="adm-modal-section">
              <div className="adm-modal-section-title">
                <FiSliders /> Order-Level Commission Rule
              </div>

              <div className="adm-field">
                <label className="adm-label" htmlFor="sc-type">
                  <FiSliders /> Commission Type
                </label>
                <AdminSelect
                  id="sc-type"
                  value={commissionType}
                  onChange={setCommissionType}
                  options={[
                    { value: 'None', label: 'None — No global fallback rule' },
                    { value: 'Fixed', label: 'Fixed Commission (Flat amount per qualifying order)' },
                    { value: 'Percentage', label: 'Percentage Commission (% on eligible amount)' },
                  ]}
                />
              </div>

              {commissionType !== 'None' ? (
                <>
                  <div className="adm-field">
                    <label className="adm-label" htmlFor="sc-min-amt">
                      <FiDollarSign /> Minimum Order Amount
                    </label>
                    <input
                      id="sc-min-amt"
                      type="number"
                      min="0"
                      step="0.01"
                      className="adm-input"
                      value={minOrderAmount}
                      onChange={(e) => setMinOrderAmount(e.target.value)}
                      placeholder="0.00"
                    />
                    <span className="adm-hint">
                      If a completed order total is below this amount, saved commission for this rule is 0.
                    </span>
                  </div>

                  {commissionType === 'Fixed' ? (
                    <div className="adm-field">
                      <label className="adm-label" htmlFor="sc-fixed-amt">
                        <FiDollarSign /> Fixed Commission Amount
                      </label>
                      <input
                        id="sc-fixed-amt"
                        type="number"
                        min="0"
                        step="0.01"
                        className="adm-input"
                        value={fixedAmount}
                        onChange={(e) => setFixedAmount(e.target.value)}
                        placeholder="0.00"
                      />
                      <span className="adm-hint">
                        Applied once per completed order that meets the minimum order amount.
                      </span>
                    </div>
                  ) : (
                    <div className="adm-field">
                      <label className="adm-label" htmlFor="sc-pct">
                        <FiPercent /> Commission Percentage (%)
                      </label>
                      <input
                        id="sc-pct"
                        type="number"
                        min="0"
                        max="100"
                        step="0.01"
                        className="adm-input"
                        value={percentage}
                        onChange={(e) => setPercentage(e.target.value)}
                        placeholder="0.00"
                      />
                    </div>
                  )}
                </>
              ) : null}

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label" htmlFor="sc-status">
                  <FiCheckCircle /> Status
                </label>
                <AdminSelect
                  id="sc-status"
                  value={status}
                  onChange={setStatus}
                  options={[
                    { value: 'Active', label: 'Active' },
                    { value: 'Inactive', label: 'Inactive' },
                  ]}
                />
              </div>
            </div>

            <div
              style={{
                background: '#f8fafc',
                border: '1px solid #e2e8f0',
                borderRadius: 12,
                padding: '14px 16px',
                fontSize: 13,
                color: '#475569',
                marginBottom: 20,
              }}
            >
              <strong>Calculation Priority:</strong> Product-based Commission Group &rarr; Category-based Commission Group &rarr; Staff Commission % (from Users) &rarr; Global Rule above (if Active) &rarr; ₹0.00. Historical completed orders and refunded orders never get recalculated.
            </div>

            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button type="submit" className="adm-btn adm-btn-primary" disabled={saving}>
                <FiSave />
                <span>{saving ? 'Saving…' : 'Save Configuration'}</span>
              </button>
            </div>
          </form>
        )}
      </section>
    </div>
  );
}
