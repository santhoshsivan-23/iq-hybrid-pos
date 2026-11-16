import React, { useState } from 'react';
import {
  HiOutlineArrowRightOnRectangle,
  HiOutlinePhone,
  HiOutlineLockClosed,
  HiOutlineEye,
  HiOutlineEyeSlash,
  HiOutlineShoppingBag,
  HiOutlineUserPlus,
  HiExclamationTriangle,
  HiCheckCircle,
} from 'react-icons/hi2';
import { customerLogin } from '../api/api';

export default function LoginView({
  initialPhone = '',
  initialPassword = '',
  registrationNotice = '',
  onLoginSuccess,
  onGoToSignUp,
}) {
  const [phone, setPhone] = useState(initialPhone);
  const [password, setPassword] = useState(initialPassword);
  const [showPassword, setShowPassword] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [successNotice, setSuccessNotice] = useState(registrationNotice);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setErrorMessage('');

    if (!phone.trim()) {
      setErrorMessage('Please enter your phone number.');
      return;
    }

    setIsLoading(true);

    try {
      const payload = {
        phone: phone.trim(),
        password: password ? password.trim() : undefined,
      };

      const res = await customerLogin(payload);

      if (res && res.success && res.customer) {
        if (onLoginSuccess) {
          onLoginSuccess(res.customer, res.token);
        }
      } else {
        setErrorMessage(res.message || 'Login failed. Please verify your credentials.');
        setIsLoading(false);
      }
    } catch (err) {
      console.error('Login error:', err);
      setErrorMessage('Network error during login. Please try again.');
      setIsLoading(false);
    }
  };

  return (
    <div className="animate-fade-in" style={{ maxWidth: '480px', margin: '24px auto 40px', padding: '0 16px' }}>
      <div
        className="current-order-card"
        style={{
          padding: '32px 28px',
          background: 'white',
          borderRadius: '24px',
          boxShadow: '0 10px 30px rgba(15, 23, 42, 0.08)',
          border: '1.5px solid var(--border)',
        }}
      >
        {/* Top Header Badge */}
        <div style={{ textAlign: 'center', marginBottom: '22px' }}>
          <div
            style={{
              width: '56px',
              height: '56px',
              borderRadius: '50%',
              background: 'linear-gradient(135deg, #ecfdf5 0%, #d1fae5 100%)',
              color: '#059669',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              margin: '0 auto 14px',
              border: '1.5px solid #a7f3d0',
              boxShadow: '0 4px 14px rgba(16, 185, 129, 0.2)',
            }}
          >
            <HiOutlineArrowRightOnRectangle size={28} />
          </div>

          <div
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: '6px',
              padding: '4px 12px',
              background: '#ecfdf5',
              color: '#065f46',
              borderRadius: '999px',
              fontSize: '12px',
              fontWeight: 800,
              textTransform: 'uppercase',
              letterSpacing: '0.5px',
              border: '1px solid #a7f3d0',
              marginBottom: '10px',
            }}
          >
            <HiOutlineShoppingBag size={14} />
            <span>Takeaway Smart Ordering</span>
          </div>

          <h1
            style={{
              fontFamily: 'var(--font-display)',
              fontSize: '24px',
              fontWeight: 800,
              color: 'var(--text-main)',
              marginBottom: '6px',
            }}
          >
            Customer Login
          </h1>
          <p style={{ fontSize: '13.5px', color: 'var(--text-muted)', lineHeight: 1.45 }}>
            Log in with your credentials to access Takeaway ordering and complete checkout.
          </p>
        </div>

        {/* Success Notice (e.g. from registration redirect) */}
        {successNotice && (
          <div
            className="auth-alert success"
            style={{
              display: 'flex',
              alignItems: 'flex-start',
              gap: '8px',
              marginBottom: '18px',
              background: '#ecfdf5',
              border: '1.5px solid #a7f3d0',
              color: '#065f46',
            }}
          >
            <HiCheckCircle size={20} style={{ color: '#059669', flexShrink: 0, marginTop: '2px' }} />
            <div style={{ flex: 1 }}>
              <div style={{ fontWeight: 800, fontSize: '13px' }}>Registration Complete!</div>
              <div style={{ fontSize: '12.5px', marginTop: '2px', opacity: 0.95 }}>{successNotice}</div>
            </div>
          </div>
        )}

        {/* Error Alert */}
        {errorMessage && (
          <div className="auth-alert error" style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '18px' }}>
            <HiExclamationTriangle size={18} style={{ color: '#dc2626', flexShrink: 0 }} />
            <span>{errorMessage}</span>
          </div>
        )}

        {/* Login Form */}
        <form onSubmit={handleSubmit}>
          {/* Phone Number */}
          <div className="form-group">
            <label htmlFor="login-phone" style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiOutlinePhone size={15} style={{ color: 'var(--text-muted)' }} />
              <span>Phone Number</span>
            </label>
            <input
              id="login-phone"
              type="tel"
              placeholder="e.g. 9876543210"
              className="form-input"
              value={phone}
              onChange={(e) => {
                setPhone(e.target.value);
                setSuccessNotice('');
              }}
              required
              autoFocus={!phone}
            />
          </div>

          {/* Password */}
          <div className="form-group">
            <label htmlFor="login-password" style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiOutlineLockClosed size={15} style={{ color: 'var(--text-muted)' }} />
              <span>Password</span>
            </label>
            <div className="password-input-wrapper">
              <input
                id="login-password"
                type={showPassword ? 'text' : 'password'}
                placeholder="Enter your password"
                className="form-input"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
                autoFocus={!!phone}
              />
              <button
                type="button"
                className="password-toggle-btn"
                onClick={() => setShowPassword(!showPassword)}
                title={showPassword ? 'Hide password' : 'Show password'}
                style={{ display: 'flex', alignItems: 'center', gap: '4px' }}
              >
                {showPassword ? <HiOutlineEyeSlash size={16} /> : <HiOutlineEye size={16} />}
                <span>{showPassword ? 'Hide' : 'Show'}</span>
              </button>
            </div>
          </div>

          {/* Submit Button */}
          <button
            type="submit"
            className="submit-btn"
            disabled={isLoading}
            style={{ marginTop: '8px', padding: '14px', fontSize: '15.5px' }}
          >
            {isLoading ? (
              <>
                <span className="spinner"></span>
                <span>Logging In…</span>
              </>
            ) : (
              <>
                <HiOutlineArrowRightOnRectangle size={18} />
                <span>Log In & Go to Takeaway</span>
              </>
            )}
          </button>
        </form>

        {/* Divider / Link to Sign-Up */}
        <div style={{ marginTop: '24px', textAlign: 'center', borderTop: '1px solid #f1f5f9', paddingTop: '18px' }}>
          <p style={{ fontSize: '13.5px', color: 'var(--text-muted)' }}>
            Don't have an account yet?{' '}
            <button
              type="button"
              onClick={onGoToSignUp}
              style={{
                background: 'none',
                border: 'none',
                color: '#059669',
                fontWeight: 800,
                cursor: 'pointer',
                padding: '2px 4px',
                display: 'inline-flex',
                alignItems: 'center',
                gap: '4px',
                textDecoration: 'underline',
              }}
            >
              <HiOutlineUserPlus size={15} />
              <span>Sign Up Here</span>
            </button>
          </p>
        </div>
      </div>
    </div>
  );
}
