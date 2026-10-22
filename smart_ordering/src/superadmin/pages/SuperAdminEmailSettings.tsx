import React, { useState, useEffect } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  Mail,
  Copy,
  Check,
  Send,
  Save,
  ShieldCheck,
  AlertCircle,
  ExternalLink,
  KeyRound,
  CheckCircle2,
  RefreshCw,
  Building2,
  Lock,
  Eye,
  EyeOff,
} from 'lucide-react';
import {
  superAdminService,
  BusinessSummary,
  EmailSettingItem,
} from '@/services/superAdminService';

export const SuperAdminEmailSettings: React.FC = () => {
  const [searchParams, setSearchParams] = useSearchParams();
  const queryBusinessId = searchParams.get('businessId') || '100';

  const [businesses, setBusinesses] = useState<BusinessSummary[]>([]);
  const [allConfigs, setAllConfigs] = useState<EmailSettingItem[]>([]);
  const [selectedBusinessId, setSelectedBusinessId] = useState(queryBusinessId);

  const [senderEmail, setSenderEmail] = useState('');
  const [clientId, setClientId] = useState('');
  const [clientSecret, setClientSecret] = useState('');
  const [showSecret, setShowSecret] = useState(false);
  const [isConnected, setIsConnected] = useState(false);
  const [status, setStatus] = useState<string>('Unconfigured');
  const [lastTestedAt, setLastTestedAt] = useState<string | null>(null);

  const [copiedRedirect, setCopiedRedirect] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [testing, setTesting] = useState(false);
  const [testEmail, setTestEmail] = useState('');
  const [feedback, setFeedback] = useState<{ message: string; type: 'success' | 'error' } | null>(null);

  const redirectUri = `${window.location.origin}/superadmin/oauth-callback`;

  // 1. Load initial directory and all configs
  const loadInitialData = async () => {
    try {
      const [bList, cList] = await Promise.all([
        superAdminService.getBusinesses(),
        superAdminService.getAllEmailConfigs(),
      ]);
      setBusinesses(bList);
      setAllConfigs(cList);
    } catch (err) {
      console.error('Failed to load initial email settings data:', err);
    }
  };

  // 2. Load configuration for selected business
  const loadBusinessConfig = async (bId: string) => {
    setLoading(true);
    setFeedback(null);
    try {
      const cfg = await superAdminService.getEmailConfig(bId);
      setSenderEmail(cfg.sender_email || '');
      setClientId(cfg.client_id || '');
      setClientSecret(cfg.client_secret || '');
      setIsConnected(Boolean(cfg.is_connected));
      setStatus(cfg.status || (cfg.is_connected ? 'Connected' : (cfg.client_id ? 'Pending OAuth' : 'Unconfigured')));
      setLastTestedAt(cfg.last_tested_at || null);
      if (cfg.sender_email && !testEmail) {
        setTestEmail(cfg.sender_email);
      }
    } catch (err) {
      console.error('Failed to load business email config:', err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadInitialData();
  }, []);

  useEffect(() => {
    loadBusinessConfig(selectedBusinessId);
    setSearchParams({ businessId: selectedBusinessId });
  }, [selectedBusinessId]);

  // 3. Listen for OAuth popup completion
  useEffect(() => {
    const handleMessage = (event: MessageEvent) => {
      if (event.data?.type === 'GMAIL_CONNECTED' || event.data?.type === 'GMAIL_OAUTH_SUCCESS') {
        loadBusinessConfig(selectedBusinessId);
        loadInitialData();
        setFeedback({
          message: 'Google Gmail OAuth 2.0 authorized and connected successfully!',
          type: 'success',
        });
      }
    };

    window.addEventListener('message', handleMessage);
    return () => window.removeEventListener('message', handleMessage);
  }, [selectedBusinessId]);

  const handleCopyRedirect = () => {
    navigator.clipboard.writeText(redirectUri);
    setCopiedRedirect(true);
    setTimeout(() => setCopiedRedirect(false), 2500);
  };

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    setSaving(true);
    setFeedback(null);

    try {
      await superAdminService.saveEmailConfig({
        business_id: selectedBusinessId,
        sender_email: senderEmail.trim(),
        client_id: clientId.trim(),
        client_secret: clientSecret.trim() || undefined,
      });

      setFeedback({
        message: 'Email configuration saved successfully! You can now click "Connect Gmail" to authorize.',
        type: 'success',
      });
      loadBusinessConfig(selectedBusinessId);
      loadInitialData();
    } catch (err: any) {
      setFeedback({ message: err.message || 'Failed to save email configuration.', type: 'error' });
    } finally {
      setSaving(false);
    }
  };

  const handleConnectGmail = () => {
    if (!clientId.trim()) {
      setFeedback({ message: 'Please enter and save your Google Client ID first.', type: 'error' });
      return;
    }
    superAdminService.initiateGmailOAuth(clientId.trim(), selectedBusinessId);
  };

  const handleSendTestEmail = async () => {
    if (!testEmail || !testEmail.includes('@')) {
      setFeedback({ message: 'Please enter a valid recipient email address for testing.', type: 'error' });
      return;
    }

    setTesting(true);
    setFeedback(null);

    try {
      const msg = await superAdminService.testEmailConfig(selectedBusinessId, testEmail.trim());
      setFeedback({ message: msg, type: 'success' });
      setLastTestedAt(new Date().toISOString());
    } catch (err: any) {
      setFeedback({ message: err.message || 'Test email failed to send.', type: 'error' });
    } finally {
      setTesting(false);
    }
  };

  const selectedBusinessName =
    businesses.find((b) => String(b.business_id) === String(selectedBusinessId))?.business_name ||
    `Business ${selectedBusinessId}`;

  return (
    <div>
      {/* Page Header */}
      <div style={{
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        flexWrap: 'wrap',
        gap: '16px',
        marginBottom: '28px',
      }}>
        <div>
          <h1 style={{ fontSize: '26px', fontWeight: 800, color: '#ffffff', letterSpacing: '-0.5px', margin: 0 }}>
            Centralized Email Configuration
          </h1>
          <p style={{ fontSize: '13px', color: '#94a3b8', margin: '4px 0 0 0' }}>
            System-wide Gmail API OAuth 2.0 credentials & automated PDF report delivery settings
          </p>
        </div>

        {/* Business Selector Pill */}
        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
          <label className="sa-label" style={{ margin: 0 }}>Configuring Tenant:</label>
          <select
            value={selectedBusinessId}
            onChange={(e) => setSelectedBusinessId(e.target.value)}
            className="sa-select"
            style={{ width: 'auto', minWidth: '220px', height: '40px', padding: '6px 12px' }}
          >
            {businesses.map((b) => (
              <option key={b.business_id} value={b.business_id}>
                {b.business_name} (ID: {b.business_id})
              </option>
            ))}
          </select>
        </div>
      </div>

      {feedback && (
        <div style={{
          background: feedback.type === 'success' ? 'rgba(16, 185, 129, 0.1)' : 'rgba(239, 68, 68, 0.1)',
          border: `1px solid ${feedback.type === 'success' ? 'rgba(16, 185, 129, 0.3)' : 'rgba(239, 68, 68, 0.3)'}`,
          color: feedback.type === 'success' ? '#34d399' : '#fca5a5',
          padding: '14px 18px',
          borderRadius: '12px',
          fontSize: '13.5px',
          fontWeight: 700,
          marginBottom: '24px',
          display: 'flex',
          alignItems: 'center',
          gap: '10px',
        }}>
          {feedback.type === 'success' ? <CheckCircle2 size={18} /> : <AlertCircle size={18} />}
          <span>{feedback.message}</span>
        </div>
      )}

      {/* Main Grid: Settings Form & Status Card */}
      <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1.6fr) minmax(0, 1fr)', gap: '24px', marginBottom: '32px' }}>
        {/* Credentials Form */}
        <div className="sa-card">
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px', marginBottom: '20px' }}>
            <div style={{
              width: '42px',
              height: '42px',
              borderRadius: '10px',
              background: 'rgba(239, 68, 68, 0.15)',
              color: '#ef4444',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}>
              <KeyRound size={22} />
            </div>
            <div>
              <h3 style={{ fontSize: '17px', fontWeight: 800, color: '#ffffff', margin: 0 }}>
                Gmail OAuth 2.0 Credentials
              </h3>
              <p style={{ fontSize: '12px', color: '#94a3b8', margin: '2px 0 0 0' }}>
                Configuring sender account for <strong>{selectedBusinessName}</strong>
              </p>
            </div>
          </div>

          <form onSubmit={handleSave} style={{ display: 'flex', flexDirection: 'column', gap: '18px' }}>
            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Sender Gmail Address *</label>
              <input
                type="email"
                required
                placeholder="e.g. restaurant.reports@gmail.com"
                className="sa-input"
                value={senderEmail}
                onChange={(e) => setSenderEmail(e.target.value)}
              />
              <span style={{ fontSize: '11px', color: '#64748b' }}>
                Must match the Gmail account added under Google Auth Platform → Audience → Test Users.
              </span>
            </div>

            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Google Client ID *</label>
              <input
                type="text"
                required
                placeholder="e.g. 123456789-abcdefg.apps.googleusercontent.com"
                className="sa-input"
                value={clientId}
                onChange={(e) => setClientId(e.target.value)}
              />
            </div>

            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Google Client Secret *</label>
              <div style={{ position: 'relative' }}>
                <input
                  type={showSecret ? 'text' : 'password'}
                  placeholder={isConnected ? '•••••••••••••••••••• (Encrypted on server)' : 'Enter Client Secret from Google Console'}
                  className="sa-input"
                  style={{ paddingRight: '40px' }}
                  value={clientSecret}
                  onChange={(e) => setClientSecret(e.target.value)}
                />
                <button
                  type="button"
                  onClick={() => setShowSecret(!showSecret)}
                  style={{
                    position: 'absolute',
                    right: '12px',
                    top: '50%',
                    transform: 'translateY(-50%)',
                    background: 'none',
                    border: 'none',
                    color: '#64748b',
                    cursor: 'pointer',
                  }}
                >
                  {showSecret ? <EyeOff size={16} /> : <Eye size={16} />}
                </button>
              </div>
              <span style={{ fontSize: '11px', color: '#64748b' }}>
                Secret is encrypted with AES-256-GCM before database storage.
              </span>
            </div>

            {/* Redirect URI with One-Click Copy */}
            <div style={{
              background: '#070a12',
              border: '1px solid #1e293b',
              borderRadius: '10px',
              padding: '14px',
            }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '6px' }}>
                <span style={{ fontSize: '12px', fontWeight: 700, color: '#cbd5e1' }}>
                  Authorized Redirect URI (Required in Google Console)
                </span>
                <button
                  type="button"
                  onClick={handleCopyRedirect}
                  style={{
                    background: 'none',
                    border: 'none',
                    color: copiedRedirect ? '#34d399' : '#ef4444',
                    fontSize: '12px',
                    fontWeight: 700,
                    cursor: 'pointer',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '4px',
                  }}
                >
                  {copiedRedirect ? <Check size={13} /> : <Copy size={13} />}
                  <span>{copiedRedirect ? 'Copied URI' : 'Copy URI'}</span>
                </button>
              </div>
              <code style={{
                fontSize: '12px',
                color: '#38bdf8',
                wordBreak: 'break-all',
                fontFamily: 'monospace',
              }}>
                {redirectUri}
              </code>
            </div>

            <div style={{ display: 'flex', gap: '12px', marginTop: '6px' }}>
              <button
                type="submit"
                disabled={saving}
                className="sa-btn sa-btn-primary"
                style={{ flex: 1, padding: '12px' }}
              >
                <Save size={16} />
                <span>{saving ? 'Saving...' : 'Save Configuration'}</span>
              </button>

              <button
                type="button"
                onClick={handleConnectGmail}
                className="sa-btn sa-btn-secondary"
                style={{
                  flex: 1,
                  padding: '12px',
                  background: isConnected ? 'rgba(16, 185, 129, 0.15)' : '#1e293b',
                  borderColor: isConnected ? '#10b981' : '#334155',
                  color: isConnected ? '#34d399' : '#ffffff',
                }}
              >
                <Mail size={16} />
                <span>{isConnected ? 'Reconnect Gmail Account' : 'Connect Gmail Account'}</span>
              </button>
            </div>
          </form>
        </div>

        {/* Status & Test Email Box */}
        <div style={{ display: 'flex', flexDirection: 'column', gap: '20px' }}>
          {/* Connection Status Card */}
          <div className="sa-card">
            <h4 style={{ fontSize: '14px', fontWeight: 800, color: '#94a3b8', textTransform: 'uppercase', letterSpacing: '0.6px', margin: '0 0 16px 0' }}>
              Connection Health
            </h4>

            <div style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              padding: '14px 16px',
              background: '#070a12',
              border: '1px solid #1e293b',
              borderRadius: '12px',
              marginBottom: '16px',
            }}>
              <div>
                <div style={{ fontSize: '14px', fontWeight: 700, color: '#ffffff' }}>
                  {isConnected ? 'Gmail API Authorized' : 'Pending Authorization'}
                </div>
                <div style={{ fontSize: '12px', color: '#94a3b8', marginTop: '2px' }}>
                  Tenant: {selectedBusinessId}
                </div>
              </div>

              <span className={`sa-badge ${isConnected ? 'sa-badge-active' : 'sa-badge-inactive'}`}>
                {status}
              </span>
            </div>

            <div style={{ fontSize: '12px', color: '#64748b', display: 'flex', flexDirection: 'column', gap: '6px' }}>
              <div>Last Tested: <span style={{ color: '#cbd5e1' }}>{lastTestedAt ? new Date(lastTestedAt).toLocaleString() : 'Never'}</span></div>
              <div>OAuth Scopes: <code style={{ color: '#ef4444' }}>gmail.send</code></div>
            </div>
          </div>

          {/* Test Email Card */}
          <div className="sa-card">
            <h4 style={{ fontSize: '14px', fontWeight: 800, color: '#ffffff', margin: '0 0 8px 0', display: 'flex', alignItems: 'center', gap: '8px' }}>
              <Send size={15} style={{ color: '#ef4444' }} />
              <span>Verify Delivery (Send Test Email)</span>
            </h4>
            <p style={{ fontSize: '12px', color: '#94a3b8', margin: '0 0 16px 0' }}>
              Dispatches a test report email via official Gmail REST API to confirm end-to-end delivery.
            </p>

            <div className="sa-form-group" style={{ margin: 0, marginBottom: '12px' }}>
              <input
                type="email"
                placeholder="recipient@example.com"
                className="sa-input"
                value={testEmail}
                onChange={(e) => setTestEmail(e.target.value)}
              />
            </div>

            <button
              type="button"
              onClick={handleSendTestEmail}
              disabled={testing || !isConnected}
              className="sa-btn sa-btn-primary"
              style={{ width: '100%', padding: '10px' }}
            >
              <Send size={15} />
              <span>{testing ? 'Sending Verification Email...' : 'Send Test Email'}</span>
            </button>
            {!isConnected && (
              <p style={{ fontSize: '11px', color: '#f87171', margin: '8px 0 0 0', textAlign: 'center' }}>
                Please connect Gmail account before sending test email.
              </p>
            )}
          </div>
        </div>
      </div>

      {/* Multi-Tenant Email Status Table */}
      <div className="sa-card" style={{ padding: 0, overflow: 'hidden' }}>
        <div style={{ padding: '20px 24px', borderBottom: '1px solid #1e293b' }}>
          <h3 style={{ fontSize: '16px', fontWeight: 800, color: '#ffffff', margin: 0 }}>
            All Tenant Email Delivery Configurations
          </h3>
          <p style={{ fontSize: '12px', color: '#94a3b8', margin: '4px 0 0 0' }}>
            System-wide overview of email configurations across all registered restaurants
          </p>
        </div>

        <div style={{ overflowX: 'auto' }}>
          <table className="sa-table">
            <thead>
              <tr>
                <th>Business ID</th>
                <th>Restaurant Name</th>
                <th>Sender Gmail</th>
                <th>Client ID</th>
                <th>Status</th>
                <th>Last Tested</th>
                <th style={{ textAlign: 'right' }}>Action</th>
              </tr>
            </thead>
            <tbody>
              {allConfigs.map((c) => {
                const isConn = c.is_connected;
                const isSelected = String(c.business_id) === String(selectedBusinessId);
                return (
                  <tr
                    key={c.business_id}
                    style={{ background: isSelected ? 'rgba(239, 68, 68, 0.05)' : undefined }}
                  >
                    <td>
                      <span style={{
                        fontFamily: 'monospace',
                        fontWeight: 700,
                        color: isSelected ? '#ef4444' : '#f8fafc',
                      }}>
                        {c.business_id}
                      </span>
                    </td>
                    <td>
                      <div style={{ fontWeight: 700, color: '#ffffff' }}>
                        {c.business_name || `Business ${c.business_id}`}
                      </div>
                    </td>
                    <td>{c.sender_email || <span style={{ color: '#64748b' }}>Not set</span>}</td>
                    <td>
                      {c.client_id ? (
                        <span style={{ color: '#38bdf8', fontSize: '12px' }}>
                          {c.client_id.substring(0, 16)}...
                        </span>
                      ) : (
                        <span style={{ color: '#64748b' }}>Not set</span>
                      )}
                    </td>
                    <td>
                      <span className={`sa-badge ${isConn ? 'sa-badge-active' : (c.client_id ? 'sa-badge-pending' : 'sa-badge-inactive')}`}>
                        {c.status}
                      </span>
                    </td>
                    <td>{c.last_tested_at ? new Date(c.last_tested_at).toLocaleDateString() : '—'}</td>
                    <td style={{ textAlign: 'right' }}>
                      <button
                        onClick={() => setSelectedBusinessId(c.business_id)}
                        className={`sa-btn ${isSelected ? 'sa-btn-primary' : 'sa-btn-secondary'}`}
                        style={{ padding: '6px 12px', fontSize: '12px' }}
                      >
                        {isSelected ? 'Editing' : 'Configure'}
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};

export default SuperAdminEmailSettings;
