import React, { useState, useEffect } from 'react';
import { resetPageScroll } from '../utils/scroll';
import {
  HiOutlineUserPlus,
  HiOutlineUser,
  HiOutlinePhone,
  HiOutlineLockClosed,
  HiOutlineEye,
  HiOutlineEyeSlash,
  HiOutlineShoppingBag,
  HiOutlineArrowRightOnRectangle,
  HiExclamationTriangle,
  HiCheckCircle,
} from 'react-icons/hi2';
import { customerRegister } from '../api/api';

export default function SignUpView({
  onRegisterSuccess,
  onGoToLogin,
  businessId = null,
  registerWithPassword = false,
}) {
  const [formData, setFormData] = useState({ name: '', phone: '', password: '' });
  const [showPassword, setShowPassword] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [successMessage, setSuccessMessage] = useState('');

  useEffect(() => {
    resetPageScroll();
  }, []);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setErrorMessage('');
    setSuccessMessage('');

    if (!formData.name.trim()) {
      setErrorMessage('Please enter your full name.');
      return;
    }
    if (!formData.phone.trim()) {
      setErrorMessage('Please enter your phone number.');
      return;
    }
    if (registerWithPassword && (!formData.password.trim() || formData.password.trim().length < 4)) {
      setErrorMessage('Please choose a password with at least 4 characters.');
      return;
    }

    setIsLoading(true);

    try {
      const storedBiz = businessId
        || (typeof sessionStorage !== 'undefined' ? sessionStorage.getItem('smart_ordering_business_id') : null)
        || (typeof localStorage !== 'undefined' ? localStorage.getItem('smart_ordering_business_id') : null);

      const payload = {
        name: formData.name.trim(),
        phone: formData.phone.trim(),
        ...(registerWithPassword && formData.password ? { password: formData.password.trim() } : {}),
        ...(storedBiz ? { business_id: storedBiz } : {}),
      };

      const res = await customerRegister(payload);

      if (res && res.success) {
        setSuccessMessage('Registration successful! Redirecting to login…');
        setTimeout(() => {
          if (onRegisterSuccess) {
            onRegisterSuccess({
              phone: formData.phone.trim(),
              password: formData.password.trim(),
              name: formData.name.trim(),
            });
          }
        }, 700);
      } else {
        setErrorMessage(res.message || 'Registration failed. Please check your details.');
        setIsLoading(false);
      }
    } catch (err) {
      console.error('Sign-up error:', err);
      setErrorMessage('Network error during registration. Please try again.');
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
            <HiOutlineUserPlus size={28} />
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
            Create Your Account
          </h1>
          <p style={{ fontSize: '13.5px', color: 'var(--text-muted)', lineHeight: 1.45 }}>
            Sign up to order fast takeaway meals and proceed to card checkout.
          </p>
        </div>

        {/* Alerts */}
        {errorMessage && (
          <div className="auth-alert error" style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '18px' }}>
            <HiExclamationTriangle size={18} style={{ color: '#dc2626', flexShrink: 0 }} />
            <span>{errorMessage}</span>
          </div>
        )}

        {successMessage && (
          <div className="auth-alert success" style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '18px' }}>
            <HiCheckCircle size={18} style={{ color: '#059669', flexShrink: 0 }} />
            <span>{successMessage}</span>
          </div>
        )}

        {/* Sign-Up Form */}
        <form onSubmit={handleSubmit}>
          {/* Full Name */}
          <div className="form-group">
            <label htmlFor="signup-name" style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiOutlineUser size={15} style={{ color: 'var(--text-muted)' }} />
              <span>Full Name</span>
            </label>
            <input
              id="signup-name"
              type="text"
              placeholder="e.g. Alex Morgan"
              className="form-input"
              value={formData.name}
              onChange={(e) => setFormData({ ...formData, name: e.target.value })}
              required
              autoFocus
            />
          </div>

          {/* Phone Number */}
          <div className="form-group">
            <label htmlFor="signup-phone" style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiOutlinePhone size={15} style={{ color: 'var(--text-muted)' }} />
              <span>Phone Number</span>
            </label>
            <input
              id="signup-phone"
              type="tel"
              placeholder="e.g. 9876543210"
              className="form-input"
              value={formData.phone}
              onChange={(e) => setFormData({ ...formData, phone: e.target.value })}
              required
            />
          </div>

          {/* Password (only when Register with Password is enabled) */}
          {registerWithPassword && (
          <div className="form-group">
            <label htmlFor="signup-password" style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiOutlineLockClosed size={15} style={{ color: 'var(--text-muted)' }} />
              <span>Choose Password</span>
            </label>
            <div className="password-input-wrapper">
              <input
                id="signup-password"
                type={showPassword ? 'text' : 'password'}
                placeholder="At least 4 characters"
                className="form-input"
                value={formData.password}
                onChange={(e) => setFormData({ ...formData, password: e.target.value })}
                required
                minLength={4}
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
          )}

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
                <span>Creating Account…</span>
              </>
            ) : (
              <>
                <HiOutlineUserPlus size={18} />
                <span>Create Account & Continue</span>
              </>
            )}
          </button>
        </form>

        {/* Divider / Link to Login */}
        <div style={{ marginTop: '24px', textAlign: 'center', borderTop: '1px solid #f1f5f9', paddingTop: '18px' }}>
          <p style={{ fontSize: '13.5px', color: 'var(--text-muted)' }}>
            Already have an account?{' '}
            <button
              type="button"
              onClick={onGoToLogin}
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
              <HiOutlineArrowRightOnRectangle size={15} />
              <span>Log In</span>
            </button>
          </p>
        </div>
      </div>
    </div>
  );
}
