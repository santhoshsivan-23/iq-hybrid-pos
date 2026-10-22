import React, { useEffect, useState } from 'react';
import { useSearchParams, useNavigate } from 'react-router-dom';
import { CheckCircle2, AlertTriangle, Loader2 } from 'lucide-react';
import { API_BASE } from '@/services/superAdminService';

export const SuperAdminOAuthCallback: React.FC = () => {
  const [searchParams] = useSearchParams();
  const navigate = useNavigate();
  const [status, setStatus] = useState<'processing' | 'success' | 'error'>('processing');
  const [message, setMessage] = useState<string>('Finalizing Google OAuth authorization...');

  useEffect(() => {
    const code = searchParams.get('code');
    const state = searchParams.get('state');
    const error = searchParams.get('error');

    if (error) {
      setStatus('error');
      setMessage(`Google authorization was cancelled or failed: ${error}`);
      return;
    }

    if (!code) {
      setStatus('error');
      setMessage('No authorization code was received from Google.');
      return;
    }

    // Forward the code to backend OAuth callback handler to exchange tokens
    const forwardToBackend = async () => {
      try {
        const backendCallbackUrl = `${API_BASE}/api/superadmin/email-settings/oauth/callback?${searchParams.toString()}`;
        
        // Redirect this popup window to backend callback to complete exchange & trigger postMessage
        window.location.href = backendCallbackUrl;
      } catch (err: any) {
        setStatus('error');
        setMessage(err.message || 'Failed to exchange authorization token with server.');
      }
    };

    forwardToBackend();
  }, [searchParams]);

  return (
    <div
      style={{
        minHeight: '100vh',
        background: '#0a0d14',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '24px',
        fontFamily: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif",
      }}
    >
      <div
        style={{
          background: '#111726',
          border: '1px solid #1e293b',
          borderRadius: '16px',
          padding: '36px',
          maxWidth: '440px',
          width: '100%',
          textAlign: 'center',
          boxShadow: '0 25px 50px -12px rgba(0, 0, 0, 0.7)',
        }}
      >
        {status === 'processing' && (
          <>
            <div
              style={{
                width: '64px',
                height: '64px',
                borderRadius: '50%',
                background: 'rgba(239, 68, 68, 0.1)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                marginBottom: '20px',
                color: '#ef4444',
              }}
            >
              <Loader2 size={32} className="spin" style={{ animation: 'spin 1s linear infinite' }} />
            </div>
            <h2 style={{ color: '#f8fafc', fontSize: '20px', fontWeight: 700, margin: '0 0 10px 0' }}>
              Authorizing Gmail
            </h2>
            <p style={{ color: '#94a3b8', fontSize: '14px', lineHeight: 1.6, margin: 0 }}>
              {message}
            </p>
          </>
        )}

        {status === 'success' && (
          <>
            <div
              style={{
                width: '64px',
                height: '64px',
                borderRadius: '50%',
                background: 'rgba(16, 185, 129, 0.15)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                marginBottom: '20px',
                color: '#10b981',
              }}
            >
              <CheckCircle2 size={36} />
            </div>
            <h2 style={{ color: '#f8fafc', fontSize: '20px', fontWeight: 700, margin: '0 0 10px 0' }}>
              Authorization Complete
            </h2>
            <p style={{ color: '#94a3b8', fontSize: '14px', lineHeight: 1.6, margin: '0 0 24px 0' }}>
              {message}
            </p>
            <button
              onClick={() => window.close()}
              style={{
                padding: '10px 20px',
                background: '#ef4444',
                color: '#ffffff',
                border: 'none',
                borderRadius: '8px',
                fontWeight: 600,
                cursor: 'pointer',
              }}
            >
              Close Window
            </button>
          </>
        )}

        {status === 'error' && (
          <>
            <div
              style={{
                width: '64px',
                height: '64px',
                borderRadius: '50%',
                background: 'rgba(239, 68, 68, 0.15)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                marginBottom: '20px',
                color: '#ef4444',
              }}
            >
              <AlertTriangle size={36} />
            </div>
            <h2 style={{ color: '#f8fafc', fontSize: '20px', fontWeight: 700, margin: '0 0 10px 0' }}>
              Authorization Error
            </h2>
            <p style={{ color: '#f87171', fontSize: '14px', lineHeight: 1.6, margin: '0 0 24px 0' }}>
              {message}
            </p>
            <div style={{ display: 'flex', gap: '10px', justifyContent: 'center' }}>
              <button
                onClick={() => window.close()}
                style={{
                  padding: '9px 18px',
                  background: '#1e293b',
                  color: '#f8fafc',
                  border: '1px solid #334155',
                  borderRadius: '8px',
                  fontWeight: 600,
                  cursor: 'pointer',
                }}
              >
                Close Window
              </button>
              <button
                onClick={() => navigate('/superadmin/email-settings')}
                style={{
                  padding: '9px 18px',
                  background: '#ef4444',
                  color: '#ffffff',
                  border: 'none',
                  borderRadius: '8px',
                  fontWeight: 600,
                  cursor: 'pointer',
                }}
              >
                Return to Email Settings
              </button>
            </div>
          </>
        )}
      </div>
    </div>
  );
};

export default SuperAdminOAuthCallback;
