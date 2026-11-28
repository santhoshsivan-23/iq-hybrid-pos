import React, { useState, useEffect } from 'react';
import { resetPageScroll } from '../utils/scroll';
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
  HiOutlineArrowLeft,
} from 'react-icons/hi2';
import { customerLogin } from '../api/api';

export default function LoginView({
  landingImageUrl = '',
  logoUrl = '',
  isTakeaway = false,
  tableNameDisplay = '',
  registerWithPassword = false,
  initialPhone = '',
  initialPassword = '',
  registrationNotice = '',
  businessId = null,
  onLoginSuccess,
  onGoToSignUp,
  onBackToLanding,
}) {
  const [phone, setPhone] = useState(initialPhone);
  const [password, setPassword] = useState(initialPassword);
  const [showPassword, setShowPassword] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [successNotice, setSuccessNotice] = useState(registrationNotice);

  useEffect(() => {
    resetPageScroll();
  }, []);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setErrorMessage('');

    if (!phone.trim()) {
      setErrorMessage('Please enter your phone number.');
      return;
    }
    if (registerWithPassword && !password.trim()) {
      setErrorMessage('Please enter your password.');
      return;
    }

    setIsLoading(true);

    try {
      const storedBiz = businessId
        || (typeof sessionStorage !== 'undefined' ? sessionStorage.getItem('smart_ordering_business_id') : null)
        || (typeof localStorage !== 'undefined' ? localStorage.getItem('smart_ordering_business_id') : null);

      const payload = {
        phone: phone.trim(),
        ...(registerWithPassword && password ? { password: password.trim() } : {}),
        ...(storedBiz ? { business_id: storedBiz } : {}),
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
    <div
      className="login-view-screen"
      style={{
        position: 'relative',
        minHeight: '100vh',
        minHeight: '100dvh',
        width: '100%',
        margin: 0,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '24px 16px',
        boxSizing: 'border-box',
        backgroundImage: landingImageUrl
          ? `url("${landingImageUrl}")`
          : 'linear-gradient(135deg, #064e3b 0%, #0f172a 100%)',
        backgroundSize: 'cover',
        backgroundPosition: 'center center',
        backgroundRepeat: 'no-repeat',
      }}
    >
      {/* Explicit full-bleed background image element ensuring 100% viewport coverage */}
      {landingImageUrl && (
        <img
          src={landingImageUrl}
          alt="Login Background"
          style={{
            position: 'absolute',
            inset: 0,
            width: '100%',
            height: '100%',
            objectFit: 'cover',
            objectPosition: 'center',
            zIndex: 0,
            pointerEvents: 'none',
          }}
        />
      )}
      {/* Dark blur backdrop overlay */}
      <div
        style={{
          position: 'absolute',
          inset: 0,
          background: 'rgba(15, 23, 42, 0.65)',
          backdropFilter: 'blur(5px)',
          zIndex: 1,
        }}
      />

      {/* Centered White Card */}
      <div
        className="animate-fade-in"
        style={{
          position: 'relative',
          zIndex: 2,
          maxWidth: '440px',
          width: '100%',
          margin: 'auto',
          background: '#ffffff',
          borderRadius: '24px',
          padding: '32px 28px',
          boxShadow: '0 20px 45px rgba(0, 0, 0, 0.35)',
          border: '1.5px solid rgba(255, 255, 255, 0.8)',
        }}
      >
        {/* Back to landing button if available */}
        {onBackToLanding && (
          <button
            type="button"
            onClick={onBackToLanding}
            style={{
              position: 'absolute',
              top: '18px',
              left: '18px',
              background: '#f1f5f9',
              border: 'none',
              borderRadius: '50%',
              width: '32px',
              height: '32px',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              cursor: 'pointer',
              color: '#475569',
              transition: 'background 0.15s ease',
            }}
            title="Back to Landing"
          >
            <HiOutlineArrowLeft size={16} />
          </button>
        )}

        {/* Top Header & Logo */}
        <div style={{ textAlign: 'center', marginBottom: '20px' }}>
          {logoUrl ? (
            <div style={{ marginBottom: '14px' }}>
              <img
                src={logoUrl}
                alt="Logo"
                style={{
                  maxHeight: '55px',
                  maxWidth: '170px',
                  objectFit: 'contain',
                  borderRadius: '16px',
                  padding: '4px 10px',
                  background: '#f8fafc',
                  border: '1px solid #e2e8f0',
                  boxShadow: '0 4px 12px rgba(0, 0, 0, 0.06)',
                  display: 'inline-block',
                }}
              />
            </div>
          ) : (
            <div
              style={{
                width: '54px',
                height: '54px',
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
              <HiOutlineArrowRightOnRectangle size={26} />
            </div>
          )}

          {/* Mode Pill Badge */}
          <div
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: '6px',
              padding: '4px 14px',
              background: isTakeaway ? '#ecfdf5' : '#fef3c7',
              color: isTakeaway ? '#065f46' : '#92400e',
              borderRadius: '999px',
              fontSize: '11.5px',
              fontWeight: 800,
              textTransform: 'uppercase',
              letterSpacing: '0.5px',
              border: `1px solid ${isTakeaway ? '#a7f3d0' : '#fde68a'}`,
              marginBottom: '10px',
            }}
          >
            <HiOutlineShoppingBag size={13} />
            <span>{isTakeaway ? 'Takeaway Smart Ordering' : (tableNameDisplay ? `Dine-In • ${tableNameDisplay}` : 'Dine-In Ordering')}</span>
          </div>

          <h1
            style={{
              fontFamily: 'var(--font-display)',
              fontSize: '23px',
              fontWeight: 800,
              color: '#0f172a',
              marginBottom: '4px',
            }}
          >
            Customer Login
          </h1>
          <p style={{ fontSize: '13px', color: '#64748b', lineHeight: 1.45 }}>
            Log in to your account to browse the menu and start ordering.
          </p>
        </div>

        {/* Success Notice */}
        {successNotice && (
          <div
            className="auth-alert success"
            style={{
              display: 'flex',
              alignItems: 'flex-start',
              gap: '8px',
              marginBottom: '16px',
              background: '#ecfdf5',
              border: '1.5px solid #a7f3d0',
              color: '#065f46',
              padding: '10px 14px',
              borderRadius: '12px',
            }}
          >
            <HiCheckCircle size={20} style={{ color: '#059669', flexShrink: 0, marginTop: '2px' }} />
            <div style={{ flex: 1 }}>
              <div style={{ fontWeight: 800, fontSize: '13px' }}>Registration Complete!</div>
              <div style={{ fontSize: '12px', marginTop: '2px', opacity: 0.95 }}>{successNotice}</div>
            </div>
          </div>
        )}

        {/* Error Alert */}
        {errorMessage && (
          <div
            className="auth-alert error"
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '8px',
              marginBottom: '16px',
              background: '#fef2f2',
              border: '1.5px solid #fecaca',
              color: '#991b1b',
              padding: '10px 14px',
              borderRadius: '12px',
              fontSize: '13px',
            }}
          >
            <HiExclamationTriangle size={18} style={{ color: '#dc2626', flexShrink: 0 }} />
            <span>{errorMessage}</span>
          </div>
        )}

        {/* Login Form */}
        <form onSubmit={handleSubmit}>
          {/* Phone Number */}
          <div className="form-group" style={{ marginBottom: '14px' }}>
            <label htmlFor="login-phone" style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '13px', fontWeight: 700, color: '#334155', marginBottom: '6px' }}>
              <HiOutlinePhone size={15} style={{ color: '#64748b' }} />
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
              style={{
                width: '100%',
                padding: '11px 14px',
                borderRadius: '10px',
                border: '1.5px solid #cbd5e1',
                fontSize: '14px',
                outline: 'none',
              }}
            />
          </div>

          {/* Password (only when Register with Password is enabled) */}
          {registerWithPassword && (
          <div className="form-group" style={{ marginBottom: '18px' }}>
            <label htmlFor="login-password" style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '13px', fontWeight: 700, color: '#334155', marginBottom: '6px' }}>
              <HiOutlineLockClosed size={15} style={{ color: '#64748b' }} />
              <span>Password</span>
            </label>
            <div className="password-input-wrapper" style={{ position: 'relative' }}>
              <input
                id="login-password"
                type={showPassword ? 'text' : 'password'}
                placeholder="Enter your password"
                className="form-input"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
                autoFocus={!!phone}
                style={{
                  width: '100%',
                  padding: '11px 40px 11px 14px',
                  borderRadius: '10px',
                  border: '1.5px solid #cbd5e1',
                  fontSize: '14px',
                  outline: 'none',
                  boxSizing: 'border-box',
                }}
              />
              <button
                type="button"
                className="password-toggle-btn"
                onClick={() => setShowPassword(!showPassword)}
                title={showPassword ? 'Hide password' : 'Show password'}
                style={{
                  position: 'absolute',
                  right: '10px',
                  top: '50%',
                  transform: 'translateY(-50%)',
                  background: 'none',
                  border: 'none',
                  color: '#64748b',
                  cursor: 'pointer',
                  padding: '4px',
                  display: 'flex',
                  alignItems: 'center',
                }}
              >
                {showPassword ? <HiOutlineEyeSlash size={18} /> : <HiOutlineEye size={18} />}
              </button>
            </div>
          </div>
          )}

          {/* Submit Button */}
          <button
            type="submit"
            className="submit-btn"
            disabled={isLoading}
            style={{
              width: '100%',
              padding: '14px',
              fontSize: '15.5px',
              fontWeight: 800,
              borderRadius: '12px',
              background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
              color: '#ffffff',
              border: 'none',
              boxShadow: '0 6px 18px rgba(16, 185, 129, 0.35)',
              cursor: 'pointer',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '8px',
            }}
          >
            {isLoading ? (
              <span>Logging In…</span>
            ) : (
              <>
                <HiOutlineArrowRightOnRectangle size={18} />
                <span>Log In & Start Ordering</span>
              </>
            )}
          </button>
        </form>

        {/* Divider / Link to Sign-Up */}
        <div style={{ marginTop: '20px', textAlign: 'center', borderTop: '1px solid #f1f5f9', paddingTop: '16px' }}>
          <p style={{ fontSize: '13px', color: '#64748b' }}>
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
              <HiOutlineUserPlus size={14} />
              <span>Sign Up Here</span>
            </button>
          </p>
        </div>
      </div>
    </div>
  );
}
