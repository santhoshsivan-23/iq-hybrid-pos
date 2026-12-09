import React, { useEffect, useState } from 'react';
import {
  FiCheckCircle,
  FiDollarSign,
  FiLayers,
  FiPercent,
  FiPower,
  FiSave,
  FiSliders,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminSelect, useAdminFeedback } from '../adminUi';
import './CustomersPage.css';

export default function SalesCommissionPage({ businessId, onNavigate }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [isModuleEnabled, setIsModuleEnabled] = useState(true);
  const [isCommissionEnabled, setIsCommissionEnabled] = useState(false);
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
      const res = await AdminApi.get(
        `/api/sales-commission/config${bizQuery}`,
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      const c = res?.config || {};
      const modEnabled = c.module_enabled !== false;
      setIsModuleEnabled(modEnabled);
      setIsCommissionEnabled(modEnabled && Boolean(c.is_commission_enabled ?? c.sales_commission_enabled));
      setCommissionType(c.commission_type || 'None');
      setMinOrderAmount(String(c.minimum_order_amount ?? 0));
      setFixedAmount(String(c.fixed_commission_amount ?? 0));
      setPercentage(String(c.commission_percentage ?? 0));
      setStatus(c.status || 'Active');
    } catch (err) {
      toast(err.message || 'Failed to load Business Sales Commission Configuration.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadConfig();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const handleSave = async (e) => {
    e?.preventDefault();

    if (!isModuleEnabled) {
      return toast(
        'Sales Commission Module is turned OFF in Super Admin / Business Details. Enable it first to activate commission.',
        'error'
      );
    }

    if (!isCommissionEnabled) {
      setSaving(true);
      try {
        await AdminApi.put(
          `/api/sales-commission/config${bizQuery}`,
          {
            business_id: businessId,
            ...(writeLocationId ? { location_id: writeLocationId } : {}),
            is_commission_enabled: false,
          },
          writeLocationId ? { locationId: writeLocationId } : undefined
        );
        toast('Sales commission turned OFF for this business.', 'success');
        await loadConfig();
      } catch (err) {
        toast(err.message || 'Failed to save commission setting.', 'error');
      } finally {
        setSaving(false);
      }
      return;
    }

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
      await AdminApi.put(
        `/api/sales-commission/config${bizQuery}`,
        {
          business_id: businessId,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
          is_commission_enabled: true,
          commission_type: commissionType,
          minimum_order_amount: minVal,
          fixed_commission_amount: commissionType === 'Fixed' ? fixedVal : 0,
          commission_percentage: commissionType === 'Percentage' ? pctVal : 0,
          status,
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      toast('Business Sales Commission Configuration saved.', 'success');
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
            <h1>Business Sales Commission Configuration</h1>
            <p>Master switch &amp; business-standard Fixed or Percentage commission rule across completed orders.</p>
          </div>
        </div>
        {onNavigate ? (
          <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => onNavigate('commission-groups')}
            >
              <FiLayers />
              <span>Manage Commission Groups</span>
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => onNavigate('users')}
            >
              <span>Manage Users</span>
            </button>
          </div>
        ) : null}
      </header>

      <section className="usr-main-card" style={{ padding: 24 }}>
        {loading ? (
          <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
            Loading Business Sales Commission Configuration…
          </div>
        ) : (
          <form onSubmit={handleSave}>
            <div
              className="adm-modal-section"
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 16,
                flexWrap: 'wrap',
              }}
            >
              <div>
                <div className="adm-modal-section-title" style={{ marginBottom: 4 }}>
                  <FiPower /> Enable Business Sales Commission
                </div>
                <div style={{ fontSize: 13, color: '#64748b' }}>
                  {!isModuleEnabled
                    ? 'Sales Commission Module is turned OFF in Super Admin / Business Details. Enable it first to activate commission.'
                    : isCommissionEnabled
                      ? 'ON — POS syncs this flag at startup and evaluates Group, User, and Business rules on completed orders.'
                      : 'OFF — POS skips all sales commission queries on completed orders.'}
                </div>
              </div>
              <label
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 10,
                  cursor: isModuleEnabled ? 'pointer' : 'not-allowed',
                  fontWeight: 600,
                }}
              >
                <input
                  id="sc-master-enabled"
                  type="checkbox"
                  checked={isModuleEnabled && isCommissionEnabled}
                  disabled={!isModuleEnabled}
                  onChange={(e) => setIsCommissionEnabled(e.target.checked)}
                  style={{ width: 18, height: 18 }}
                />
                <span>{isModuleEnabled && isCommissionEnabled ? 'Enabled (ON)' : 'Disabled (OFF)'}</span>
              </label>
            </div>

            {isModuleEnabled && isCommissionEnabled ? (
              <div className="adm-modal-section">
                <div className="adm-modal-section-title">
                  <FiSliders /> Business-Standard Commission Rule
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
                      { value: 'None', label: 'None — No business-standard commission' },
                      { value: 'Fixed', label: 'Fixed Commission (Flat amount per qualifying order)' },
                      { value: 'Percentage', label: 'Percentage Commission (% on order total)' },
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
                        If a completed order total is below this amount, Business Commission saved is 0.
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
                          Applied once per completed order that reaches Minimum Order Amount.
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
            ) : null}

            <div
              style={{
                background: '#f8fafc',
                border: '1px solid #e2e8f0',
                borderRadius: 12,
                padding: '14px 16px',
                fontSize: 13,
                color: '#475569',
                marginBottom: 20,
                lineHeight: 1.5,
              }}
            >
              <strong>Three Independent Commission Types:</strong>
              <br />
              1. <strong>Commission Groups:</strong> Evaluated for groups assigned to the user — Product Groups first (Minimum Units &amp; Minimum Amount), then Category Groups on remaining eligible items only.
              <br />
              2. <strong>User Commission %:</strong> Applied on remaining items not covered by Product or Category groups (when user mode is <em>User</em> or <em>Both</em>).
              <br />
              3. <strong>Business Sales Commission Configuration:</strong> Always applied independently when enabled, Active, and user mode is <em>Business</em> or <em>Both</em>. Completed &amp; refunded historical orders are never recalculated.
            </div>

            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button
                type="submit"
                className="adm-btn adm-btn-primary"
                disabled={saving || !isModuleEnabled}
              >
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
