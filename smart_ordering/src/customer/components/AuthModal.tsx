import React, { useState } from 'react';
import { X, ShieldCheck, Eye, EyeOff, AlertCircle, CheckCircle2 } from 'lucide-react';

interface AuthModalProps {
  tableNameDisplay: string;
  registerWithPassword?: boolean;
  onAuthSubmit: (payload: {
    isRegister: boolean;
    name?: string;
    phone: string;
    password?: string;
  }) => Promise<void> | void;
  authLoading?: boolean;
  authError?: string;
  authSuccess?: string;
  initialTab?: 'login' | 'register';
  onClose: () => void;
}

export const AuthModal: React.FC<AuthModalProps> = ({
  tableNameDisplay,
  registerWithPassword = false,
  onAuthSubmit,
  authLoading = false,
  authError = '',
  authSuccess = '',
  initialTab = 'login',
  onClose,
}) => {
  const [authTab, setAuthTab] = useState<'login' | 'register'>(initialTab);
  const [formData, setFormData] = useState({ name: '', phone: '', password: '' });
  const [showPassword, setShowPassword] = useState(false);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    onAuthSubmit({
      isRegister: authTab === 'register',
      name: formData.name.trim(),
      phone: formData.phone.trim(),
      password: formData.password.trim(),
    });
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        {/* Header with Close */}
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', padding: '16px 20px 0' }}>
          <div>
            <h2 style={{ fontSize: '18px', fontWeight: 800, color: 'var(--text-main)' }}>Smart Ordering Sign In</h2>
            <p style={{ fontSize: '13px', color: 'var(--text-muted)', marginTop: '2px' }}>
              {tableNameDisplay} · Identify customer to continue
            </p>
          </div>
          <button
            style={{
              background: 'none',
              border: 'none',
              padding: '4px',
              cursor: 'pointer',
              color: 'var(--text-muted)',
              borderRadius: '50%',
            }}
            onClick={onClose}
            aria-label="Close"
          >
            <X size={20} />
          </button>
        </div>

        {/* Tabs */}
        <div className="auth-tabs" style={{ marginTop: '14px' }}>
          <button
            type="button"
            className={`auth-tab ${authTab === 'login' ? 'active' : ''}`}
            onClick={() => setAuthTab('login')}
          >
            Existing Customer (Login)
          </button>
          <button
            type="button"
            className={`auth-tab ${authTab === 'register' ? 'active' : ''}`}
            onClick={() => setAuthTab('register')}
          >
            New Customer (Register)
          </button>
        </div>

        {/* Body */}
        <div className="auth-body">
          <div className="security-mode-badge" style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <ShieldCheck size={18} style={{ color: registerWithPassword ? '#2563eb' : '#059669' }} />
            <span>
              {registerWithPassword ? (
                <><strong>Password Required:</strong> Name, Phone & Password required.</>
              ) : (
                <><strong>Fast Check-In:</strong> Phone number only.</>
              )}
            </span>
          </div>

          {authError && (
            <div className="auth-alert error" style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
              <AlertCircle size={16} />
              <span>{authError}</span>
            </div>
          )}
          {authSuccess && (
            <div className="auth-alert success" style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
              <CheckCircle2 size={16} />
              <span>{authSuccess}</span>
            </div>
          )}

          <form onSubmit={handleSubmit}>
            {authTab === 'register' && (
              <div className="form-group animate-fade-in">
                <label htmlFor="modal-auth-name">Full Name</label>
                <input
                  id="modal-auth-name"
                  name="name"
                  type="text"
                  placeholder="e.g. John Doe"
                  className="form-input"
                  value={formData.name}
                  onChange={(e) => setFormData({ ...formData, name: e.target.value })}
                  required
                />
              </div>
            )}

            <div className="form-group">
              <label htmlFor="modal-auth-phone">Phone Number</label>
              <input
                id="modal-auth-phone"
                name="phone"
                type="tel"
                placeholder="e.g. 9876543210"
                className="form-input"
                value={formData.phone}
                onChange={(e) => setFormData({ ...formData, phone: e.target.value })}
                required
              />
            </div>

            {registerWithPassword && (
              <div className="form-group animate-fade-in">
                <label htmlFor="modal-auth-password">Password</label>
                <div className="password-input-wrapper">
                  <input
                    id="modal-auth-password"
                    name="password"
                    type={showPassword ? 'text' : 'password'}
                    placeholder="Enter your password"
                    className="form-input"
                    value={formData.password}
                    onChange={(e) => setFormData({ ...formData, password: e.target.value })}
                    required
                  />
                  <button
                    type="button"
                    className="password-toggle-btn"
                    onClick={() => setShowPassword(!showPassword)}
                    aria-label={showPassword ? 'Hide password' : 'Show password'}
                  >
                    {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                  </button>
                </div>
              </div>
            )}

            <button type="submit" className="submit-btn" disabled={authLoading}>
              {authLoading ? (
                <>
                  <span className="spinner"></span>
                  <span>Processing…</span>
                </>
              ) : authTab === 'register' ? (
                'Complete Registration'
              ) : (
                'Log In'
              )}
            </button>
          </form>
        </div>
      </div>
    </div>
  );
};

export default AuthModal;
