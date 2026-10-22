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
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { reportEmailService } from '@/services/reportEmailService';
import { EmailConfig } from '@/types';

import { useBusiness } from '@/shared/context/BusinessContext';

export const EmailSettings: React.FC = () => {
  const { user, isSuperAdmin } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const [searchParams] = useSearchParams();
  
  // SuperAdmins can inspect query param, normal admins are strictly locked to user.business_id
  const effectiveBusinessId = (isSuperAdmin ? searchParams.get('businessId') : null) || user?.business_id || contextBusinessId;

  const [businessId, setBusinessId] = useState(effectiveBusinessId);
  const [config, setConfig] = useState<EmailConfig>({
    business_id: effectiveBusinessId,
    sender_email: '',
    client_id: '',
    client_secret: '',
    sendgrid_api_key: '',
    is_connected: false,
    status: 'Unconfigured',
  });

  const [copiedRedirect, setCopiedRedirect] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [testing, setTesting] = useState(false);
  const [testEmail, setTestEmail] = useState('');
  const [feedback, setFeedback] = useState<{ message: string; type: 'success' | 'error' } | null>(null);

  const redirectUri = `${window.location.origin}/superadmin/oauth-callback`;

  const loadConfig = async (bId: string) => {
    setLoading(true);
    try {
      const data = await reportEmailService.getEmailConfig(bId);
      setConfig(data);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load email config:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadConfig(businessId);

    // Listen for OAuth success message from popup window
    const handleMessage = (event: MessageEvent) => {
      if (event.data?.type === 'GMAIL_OAUTH_SUCCESS') {
        loadConfig(businessId);
        setFeedback({ message: 'Gmail OAuth successfully authorized!', type: 'success' });
      }
    };

    window.addEventListener('message', handleMessage);
    return () => window.removeEventListener('message', handleMessage);
  }, [businessId]);

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    setSaving(true);
    setFeedback(null);
    try {
      await reportEmailService.saveEmailConfig(config, businessId);
      setFeedback({ message: 'Email configuration saved successfully!', type: 'success' });
      setTimeout(() => setFeedback(null), 4000);
    } catch (err: any) {
      setFeedback({ message: err.message || 'Failed to save configuration.', type: 'error' });
    } finally {
      setSaving(false);
    }
  };

  const handleConnectGmail = () => {
    if (!config.client_id) {
      setFeedback({ message: 'Please enter and save your Google Client ID first.', type: 'error' });
      return;
    }
    reportEmailService.initiateGmailOAuth(config.client_id, businessId);
  };

  const handleSendTestEmail = async () => {
    if (!testEmail || !testEmail.includes('@')) {
      setFeedback({ message: 'Please enter a valid recipient email address for testing.', type: 'error' });
      return;
    }

    setTesting(true);
    setFeedback(null);

    // Simple test base64 PDF header
    const samplePdfBase64 = 'JVBERi0xLjQKJeLjz9MKMSAwIG9iago8PAovVHlwZSAvQ2F0YWxvZwovUGFnZXMgMiAwIFIKPj4KZW5kb2JqCjIgMCBvYmoKPDwKL1R5cGUgL1BhZ2VzCi9LaWRzIFszIDAgUl0KL0NvdW50IDEKPj4KZW5kb2JqCjMgMCBvYmoKPDwKL1R5cGUgL1BhZ2UKL1BhcmVudCAyIDAgUgovTWVkaWFCb3ggWzAgMCA2MTIgNzkyXQo+PgplbmRvYmoKeHJlZgowIDQKMDAwMDAwMDAwMCA2NTUzNSBmIAowMDAwMDAwMDE4IDAwMDAwIG4gCjAwMDAwMDAwNjggMDAwMDAgbiAKMDAwMDAwMDEyNSAwMDAwMCBuIAp0cmFpbGVyCjw8Ci9TaXplIDQKL1Jvb3QgMSAwIFIKPj4Kc3RhcnR4cmVmCjE5MAolJUVPRg==';

    try {
      const res = await reportEmailService.sendReportEmail({
        recipient_email: testEmail.trim(),
        subject: `IQ POS Test Email Delivery · Business #${businessId}`,
        message: 'Congratulations! Your email reporting pipeline is operational and verified.',
        filename: 'IQ_POS_Test_Report.pdf',
        pdf_base64: samplePdfBase64,
        business_id: businessId,
      });

      setFeedback({ message: res.message || 'Test email dispatched successfully!', type: 'success' });
    } catch (err: any) {
      setFeedback({ message: err.message || 'Failed to dispatch test email.', type: 'error' });
    } finally {
      setTesting(false);
    }
  };

  const handleCopyRedirect = () => {
    navigator.clipboard.writeText(redirectUri);
    setCopiedRedirect(true);
    setTimeout(() => setCopiedRedirect(false), 2000);
  };

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Business Email & Report Delivery</h1>
          <p className="admin-page-subtitle">
            Configure Gmail OAuth 2.0 authorization, SendGrid credentials, and automated PDF email delivery.
          </p>
        </div>
      </div>

      {feedback && (
        <div
          style={{
            padding: '14px 18px',
            borderRadius: '10px',
            marginBottom: '20px',
            fontSize: '13.5px',
            fontWeight: 600,
            background: feedback.type === 'success' ? '#ecfdf5' : '#fef2f2',
            color: feedback.type === 'success' ? '#047857' : '#b91c1c',
            border: `1px solid ${feedback.type === 'success' ? '#a7f3d0' : '#fecaca'}`,
          }}
        >
          {feedback.message}
        </div>
      )}

      {/* Main Settings Form */}
      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Mail size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Gmail OAuth 2.0 & SendGrid Settings</h2>
          </div>

          <span className={`badge-pill badge-${config.is_connected ? 'success' : 'warning'}`}>
            {config.is_connected ? 'Gmail Connected' : 'Authorization Required'}
          </span>
        </div>

        <form onSubmit={handleSave} style={{ padding: '24px' }}>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(320px, 1fr))', gap: '24px' }}>
            {/* Google Console Instructions & Redirect URI */}
            <div style={{ background: '#f8fafc', padding: '20px', borderRadius: '12px', border: '1px solid var(--border)' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '10px' }}>
                <ShieldCheck size={18} style={{ color: 'var(--primary)' }} />
                <h3 style={{ fontSize: '15px', fontWeight: 700, color: 'var(--text-main)' }}>
                  Google Cloud Console OAuth Setup
                </h3>
              </div>
              <p style={{ fontSize: '12.5px', color: 'var(--text-muted)', lineHeight: 1.5, marginBottom: '16px' }}>
                1. In Google Cloud Console, add your Gmail under <strong>Google Auth Platform &rarr; Audience &rarr; Test Users</strong>.<br />
                2. Set the Authorized Redirect URI below in your OAuth Client ID configuration.<br />
                3. Click <strong>"Connect Gmail"</strong> to authorize email sending on your behalf.
              </p>

              <div className="admin-form-group">
                <label className="admin-label">Authorized Redirect URI</label>
                <div style={{ position: 'relative' }}>
                  <input
                    type="text"
                    readOnly
                    value={redirectUri}
                    className="admin-input"
                    style={{ fontSize: '12px', paddingRight: '80px', background: '#ffffff' }}
                  />
                  <button
                    type="button"
                    onClick={handleCopyRedirect}
                    className="admin-btn admin-btn-secondary admin-btn-sm"
                    style={{ position: 'absolute', right: '4px', top: '50%', transform: 'translateY(-50%)' }}
                  >
                    {copiedRedirect ? <Check size={13} style={{ color: 'var(--primary)' }} /> : <Copy size={13} />}
                    <span>{copiedRedirect ? 'Copied' : 'Copy'}</span>
                  </button>
                </div>
              </div>
            </div>

            {/* Credentials Fields */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
              <div className="admin-form-group">
                <label className="admin-label">Sender Email Address</label>
                <input
                  type="email"
                  placeholder="reports@restaurant.com"
                  className="admin-input"
                  value={config.sender_email || ''}
                  onChange={(e) => setConfig({ ...config, sender_email: e.target.value })}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">Google Client ID</label>
                <input
                  type="text"
                  placeholder="e.g. 123456789-xyz.apps.googleusercontent.com"
                  className="admin-input"
                  value={config.client_id || ''}
                  onChange={(e) => setConfig({ ...config, client_id: e.target.value })}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">Google Client Secret</label>
                <input
                  type="password"
                  placeholder="GOCSPX-••••••••••••"
                  className="admin-input"
                  value={config.client_secret || ''}
                  onChange={(e) => setConfig({ ...config, client_secret: e.target.value })}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">SendGrid API Key (Optional Fallback)</label>
                <input
                  type="password"
                  placeholder="SG.••••••••••••"
                  className="admin-input"
                  value={config.sendgrid_api_key || ''}
                  onChange={(e) => setConfig({ ...config, sendgrid_api_key: e.target.value })}
                />
              </div>
            </div>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginTop: '24px', flexWrap: 'wrap', gap: '12px' }}>
            <button
              type="button"
              onClick={handleConnectGmail}
              className="admin-btn admin-btn-secondary"
            >
              <ExternalLink size={15} />
              <span>Connect Gmail (OAuth Consent)</span>
            </button>

            <button
              type="submit"
              disabled={saving}
              className="admin-btn admin-btn-primary"
            >
              <Save size={15} />
              <span>{saving ? 'Saving…' : 'Save Email Configuration'}</span>
            </button>
          </div>
        </form>
      </div>

      {/* Test Email Dispatch Card */}
      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Send size={18} style={{ color: 'var(--secondary)' }} />
            <h2 className="admin-card-title">Send Test Report Email</h2>
          </div>
        </div>

        <div style={{ padding: '24px', display: 'flex', alignItems: 'center', gap: '14px', flexWrap: 'wrap' }}>
          <div style={{ flex: 1, minWidth: '260px' }}>
            <input
              type="email"
              placeholder="recipient@example.com"
              className="admin-input"
              value={testEmail}
              onChange={(e) => setTestEmail(e.target.value)}
            />
          </div>

          <button
            onClick={handleSendTestEmail}
            disabled={testing}
            className="admin-btn admin-btn-primary"
          >
            <Send size={15} />
            <span>{testing ? 'Sending Test PDF…' : 'Send Test Email'}</span>
          </button>
        </div>
      </div>
    </div>
  );
};

export default EmailSettings;
