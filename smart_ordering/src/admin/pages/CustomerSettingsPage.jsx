import React, { useEffect, useState } from 'react';
import {
  FiAward,
  FiCreditCard,
  FiLock,
  FiPhone,
  FiSave,
  FiSettings,
  FiShoppingCart,
  FiSliders,
  FiUsers,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { useAdminFeedback } from '../adminUi';
import './CustomersPage.css';

function parseBool(raw, fallback = false) {
  if (raw === undefined || raw === null || raw === '') return Boolean(fallback);
  if (typeof raw === 'boolean') return raw;
  if (typeof raw === 'number') return raw !== 0;
  const s = String(raw).trim().toLowerCase();
  if (s === 'true' || s === '1' || s === 'yes' || s === 'on') return true;
  if (s === 'false' || s === '0' || s === 'no' || s === 'off') return false;
  return Boolean(fallback);
}

export default function CustomerSettingsPage({ businessId, onNavigate }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [requirePassword, setRequirePassword] = useState(false);
  const [enableDelivery, setEnableDelivery] = useState(false);
  const [creditsEnabled, setCreditsEnabled] = useState(true);
  const [pointsEnabled, setPointsEnabled] = useState(true);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const loadSettings = async () => {
    setLoading(true);
    try {
      const res = await AdminApi.get(`/api/settings${bizQuery}`);
      const s = res?.settings || {};
      const nextPass = s.register_with_password !== undefined
        ? parseBool(s.register_with_password, false)
        : parseBool(res?.register_with_password, false);
      const nextDelivery = s.enable_delivery_module !== undefined
        ? parseBool(s.enable_delivery_module, false)
        : parseBool(res?.enable_delivery_module, false);
      const nextCredits = s.customer_credits_enabled !== undefined
        ? parseBool(s.customer_credits_enabled, true)
        : parseBool(res?.customer_credits_enabled, true);
      const nextPoints = s.customer_points_enabled !== undefined
        ? parseBool(s.customer_points_enabled, true)
        : parseBool(res?.customer_points_enabled, true);

      setRequirePassword(nextPass);
      setEnableDelivery(nextDelivery);
      setCreditsEnabled(nextCredits);
      setPointsEnabled(nextPoints);
    } catch (err) {
      toast(err.message || 'Failed to load customer settings.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadSettings();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const persistSettings = async ({
    nextPass = requirePassword,
    nextDelivery = enableDelivery,
    nextCredits = creditsEnabled,
    nextPoints = pointsEnabled,
  } = {}) => {
    setSaving(true);
    try {
      await AdminApi.post(
        `/api/settings${bizQuery}`,
        {
          business_id: businessId,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
          settings: {
            register_with_password: nextPass ? 'true' : 'false',
            phone_only: !nextPass ? 'true' : 'false',
            enable_delivery_module: nextDelivery ? 'true' : 'false',
            customer_credits_enabled: nextCredits ? 'true' : 'false',
            customer_points_enabled: nextPoints ? 'true' : 'false',
          },
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      toast('Customer settings saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save customer settings.', 'error');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="cus-page">
      <header className="cus-header">
        <div className="cus-header-left">
          <div className="cus-header-icon">
            <FiSliders />
          </div>
          <div>
            <h1>Customer Settings</h1>
            <p>Configure Smart Ordering customer sign-in rules, socket connectivity, and POS Credits &amp; Points.</p>
          </div>
        </div>
        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            onClick={() => onNavigate && onNavigate('business-settings')}
          >
            <FiSettings />
            <span>Business Settings</span>
          </button>
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            onClick={() => onNavigate && onNavigate('customers')}
          >
            <FiUsers />
            <span>Customers</span>
          </button>
        </div>
      </header>

      {loading ? (
        <section className="cus-card">
          <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
            Loading customer settings…
          </div>
        </section>
      ) : (
        <>
          {/* Smart Ordering Settings */}
          <section className="cus-card">
            <div className="cus-card-header">
              <div className="cus-card-header-left">
                <div className="cus-section-icon">
                  <FiSettings />
                </div>
                <h2>Smart Ordering Settings</h2>
              </div>
              <span className="cus-header-badge">
                {requirePassword ? 'Password Required' : 'Phone Only'}
              </span>
            </div>

            <div className="cus-settings-body">
              {/* 1. Phone Only */}
              <div className="cus-setting-row">
                <div className="cus-setting-left">
                  <div className="cus-setting-icon">
                    <FiPhone />
                  </div>
                  <div>
                    <h3>1. Phone Only</h3>
                    <p>
                      Customer registration and sign-in should use the phone number.
                    </p>
                  </div>
                </div>
                <label className="adm-switch">
                  <input
                    type="checkbox"
                    checked={!requirePassword}
                    onChange={(e) => {
                      const nextPass = !e.target.checked;
                      setRequirePassword(nextPass);
                      persistSettings({ nextPass });
                    }}
                  />
                  <span className="adm-switch-slider" />
                </label>
              </div>

              {/* 2. Register with Password */}
              <div className="cus-setting-row">
                <div className="cus-setting-left">
                  <div className="cus-setting-icon">
                    <FiLock />
                  </div>
                  <div>
                    <h3>2. Register with Password (Enable / Disable)</h3>
                    <p>
                      <strong>Enabled:</strong> Customers must register using Name, Phone Number, and Password. A password is required during login.
                    </p>
                    <p>
                      <strong>Disabled:</strong> Customers register using Name and Phone Number only. Sign-in is phone-based with instant lookup.
                    </p>
                  </div>
                </div>
                <label className="adm-switch">
                  <input
                    type="checkbox"
                    checked={requirePassword}
                    onChange={(e) => {
                      const nextPass = e.target.checked;
                      setRequirePassword(nextPass);
                      persistSettings({ nextPass });
                    }}
                  />
                  <span className="adm-switch-slider" />
                </label>
              </div>

              {/* 3. Smart Ordering / Delivery Module */}
              <div className="cus-setting-row" style={{ marginBottom: 0 }}>
                <div className="cus-setting-left">
                  <div className="cus-setting-icon blue">
                    <FiShoppingCart />
                  </div>
                  <div>
                    <h3>3. Smart Ordering / Delivery Module (Enable / Disable)</h3>
                    <p>
                      <strong>Enabled:</strong> The customer-facing Smart Ordering web application is active. Table sockets must connect in real time to support instant order and status updates.
                    </p>
                    <p>
                      <strong>Disabled (Default):</strong> Block all customer-facing table socket connections. Only staff POS, KDS, and ODS connections should remain active. This option is suitable for businesses operating purely with in-store POS.
                    </p>
                  </div>
                </div>
                <label className="adm-switch">
                  <input
                    type="checkbox"
                    checked={enableDelivery}
                    onChange={(e) => {
                      const nextDelivery = e.target.checked;
                      setEnableDelivery(nextDelivery);
                      persistSettings({ nextDelivery });
                    }}
                  />
                  <span className="adm-switch-slider" />
                </label>
              </div>
            </div>
          </section>

          {/* Customer Credits & Points Settings */}
          <section className="cus-card">
            <div className="cus-card-header">
              <div className="cus-card-header-left">
                <div className="cus-section-icon">
                  <FiCreditCard />
                </div>
                <div>
                  <h2>Customer Credits &amp; Points Settings</h2>
                </div>
              </div>
            </div>

            <div className="cus-settings-body">
              {/* 4. Customer Credits */}
              <div className="cus-setting-row">
                <div className="cus-setting-left">
                  <div className="cus-setting-icon">
                    <FiCreditCard />
                  </div>
                  <div>
                    <h3>4. Customer Credits (Enable / Disable)</h3>
                    <p>
                      <strong>Enabled:</strong> Display the Credits payment option in the POS payment type selection popup.
                    </p>
                    <p>
                      <strong>Disabled:</strong> Hide the Credits payment option button in the POS payment type selection popup.
                    </p>
                  </div>
                </div>
                <label className="adm-switch">
                  <input
                    type="checkbox"
                    checked={creditsEnabled}
                    onChange={(e) => {
                      const nextCredits = e.target.checked;
                      setCreditsEnabled(nextCredits);
                      persistSettings({ nextCredits });
                    }}
                  />
                  <span className="adm-switch-slider" />
                </label>
              </div>

              {/* 5. Customer Points */}
              <div className="cus-setting-row" style={{ marginBottom: 18 }}>
                <div className="cus-setting-left">
                  <div className="cus-setting-icon blue">
                    <FiAward />
                  </div>
                  <div>
                    <h3>5. Customer Points (Enable / Disable)</h3>
                    <p>
                      <strong>Enabled:</strong> Display the Points payment option in the POS payment type selection popup.
                    </p>
                    <p>
                      <strong>Disabled:</strong> Hide the Points payment option button in the POS payment type selection popup.
                    </p>
                  </div>
                </div>
                <label className="adm-switch">
                  <input
                    type="checkbox"
                    checked={pointsEnabled}
                    onChange={(e) => {
                      const nextPoints = e.target.checked;
                      setPointsEnabled(nextPoints);
                      persistSettings({ nextPoints });
                    }}
                  />
                  <span className="adm-switch-slider" />
                </label>
              </div>

              <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
                <button
                  type="button"
                  className="adm-btn adm-btn-primary"
                  disabled={saving}
                  onClick={() => persistSettings()}
                >
                  <FiSave />
                  <span>{saving ? 'Saving…' : 'Save Customer Settings'}</span>
                </button>
              </div>
            </div>
          </section>
        </>
      )}
    </div>
  );
}
