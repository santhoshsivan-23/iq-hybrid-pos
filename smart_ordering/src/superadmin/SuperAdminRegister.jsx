import React, { useState } from 'react';
import {
  FaCircleCheck,
  FaCircleExclamation,
  FaKey,
  FaLock,
  FaRegUser,
  FaShieldHalved,
} from 'react-icons/fa6';
import { SuperAdminApi } from './superAdminApi';
import { buildSuperAdminUrl } from './superAdminRoutes';

export default function SuperAdminRegister({ onNavigate }) {
  const [secretKey, setSecretKey] = useState('');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [alert, setAlert] = useState(null);
  const [submitting, setSubmitting] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setAlert(null);

    const cleanKey = secretKey.trim();
    const cleanUser = username.trim();

    if (!cleanKey) {
      setAlert({ type: 'danger', message: 'Please enter the Secret Registration Key.' });
      return;
    }

    if (!cleanUser || cleanUser.length < 3) {
      setAlert({ type: 'danger', message: 'Username must be at least 3 characters long.' });
      return;
    }

    if (!password || password.length < 6) {
      setAlert({ type: 'danger', message: 'Password must be at least 6 characters long.' });
      return;
    }

    if (password !== confirmPassword) {
      setAlert({ type: 'danger', message: 'Passwords do not match. Please re-check.' });
      return;
    }

    setSubmitting(true);
    try {
      await SuperAdminApi.register({
        secret_key: cleanKey,
        username: cleanUser,
        password,
      });

      setAlert({
        type: 'success',
        message: 'Super Admin account created successfully! Redirecting to login...',
      });
      setSecretKey('');
      setUsername('');
      setPassword('');
      setConfirmPassword('');
      setTimeout(() => {
        onNavigate('login');
      }, 900);
    } catch (err) {
      setAlert({
        type: 'danger',
        message: err.message || 'Registration failed. Please try again.',
      });
      setSubmitting(false);
    }
  };

  return (
    <div className="sa-auth-wrapper">
      <div className="sa-auth-card">
        <div className="sa-auth-header">
          <div className="sa-auth-badge sa-auth-badge-restricted">
            <FaKey /> Restricted Access
          </div>
          <h1>Super Admin Registration</h1>
          <p>Enter the master authorization key to create a new Super Admin account.</p>
        </div>

        {alert ? (
          <div className={`sa-alert ${alert.type === 'success' ? 'sa-alert-success' : 'sa-alert-danger'}`}>
            {alert.type === 'success' ? <FaCircleCheck /> : <FaCircleExclamation />}
            <span>{alert.message}</span>
          </div>
        ) : null}

        <form onSubmit={handleSubmit} autoComplete="off" noValidate>
          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-reg-secret">
              Secret Registration Key
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaKey />
              </span>
              <input
                type="password"
                id="sa-reg-secret"
                className="sa-form-control"
                placeholder="Enter Master Authorization Key"
                value={secretKey}
                onChange={(e) => setSecretKey(e.target.value)}
                required
                autoFocus
              />
            </div>
          </div>

          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-reg-username">
              Username
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaRegUser />
              </span>
              <input
                type="text"
                id="sa-reg-username"
                className="sa-form-control"
                placeholder="Choose a username (min 3 chars)"
                value={username}
                onChange={(e) => setUsername(e.target.value)}
                required
              />
            </div>
          </div>

          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-reg-password">
              Password
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaLock />
              </span>
              <input
                type="password"
                id="sa-reg-password"
                className="sa-form-control"
                placeholder="Min 6 characters"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
              />
            </div>
          </div>

          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-reg-confirm">
              Confirm Password
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaShieldHalved />
              </span>
              <input
                type="password"
                id="sa-reg-confirm"
                className="sa-form-control"
                placeholder="Re-enter your password"
                value={confirmPassword}
                onChange={(e) => setConfirmPassword(e.target.value)}
                required
              />
            </div>
          </div>

          <button type="submit" className="sa-btn-primary" disabled={submitting}>
            <span>{submitting ? 'Verifying & Registering...' : 'Verify Key & Register'}</span>
            {submitting ? <span className="sa-spinner" /> : null}
          </button>
        </form>

        <div className="sa-auth-footer">
          Already registered?{' '}
          <a
            href={buildSuperAdminUrl('login')}
            onClick={(e) => {
              e.preventDefault();
              onNavigate('login');
            }}
          >
            Back to Login
          </a>
        </div>
      </div>
    </div>
  );
}
