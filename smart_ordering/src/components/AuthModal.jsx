import React, { useState } from 'react';

export default function AuthModal({
  tableNameDisplay,
  registerWithPassword = false,
  onAuthSubmit,
  authLoading = false,
  authError = '',
  authSuccess = '',
  initialTab = 'login',
  onClose,
}) {
  const [authTab, setAuthTab] = useState(initialTab); // 'login' | 'register'
  const [formData, setFormData] = useState({ name: '', phone: '', password: '' });
  const [showPassword, setShowPassword] = useState(false);

  const handleSubmit = (e) => {
    e.preventDefault();
    onAuthSubmit({
      isRegister: authTab === 'register',
      name: formData.name,
      phone: formData.phone,
      password: formData.password,
    });
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-sheet animate-fade-in" onClick={(e) => e.stopPropagation()}>
        <div className="auth-header">
          <h2>Smart Ordering Sign In</h2>
          <p>{tableNameDisplay} · Identify customer to continue</p>
        </div>

        <div className="auth-tabs">
          <button
            className={`auth-tab ${authTab === 'login' ? 'active' : ''}`}
            onClick={() => setAuthTab('login')}
          >
            Existing Customer (Login)
          </button>
          <button
            className={`auth-tab ${authTab === 'register' ? 'active' : ''}`}
            onClick={() => setAuthTab('register')}
          >
            New Customer (Register)
          </button>
        </div>

        <div className="auth-body">
          <div className="security-mode-badge">
            <span>🛡️</span>
            <span>
              {registerWithPassword ? (
                <><strong>Password Required:</strong> Name, Phone & Password required.</>
              ) : (
                <><strong>Fast Check-In:</strong> Phone number only.</>
              )}
            </span>
          </div>

          {authError && <div className="auth-alert error">⚠️ {authError}</div>}
          {authSuccess && <div className="auth-alert success">✅ {authSuccess}</div>}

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
                  >
                    {showPassword ? 'Hide' : 'Show'}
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
}
