import React, { useState } from 'react';
import {
  FaCircleCheck,
  FaCircleExclamation,
  FaLock,
  FaRegUser,
  FaShieldHalved,
} from 'react-icons/fa6';
import { SuperAdminApi, SuperAdminSession } from './superAdminApi';
import { buildSuperAdminUrl } from './superAdminRoutes';

export default function SuperAdminLogin({ onSuccess, onNavigate }) {
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [alert, setAlert] = useState(null);
  const [submitting, setSubmitting] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setAlert(null);

    const cleanUser = username.trim();
    if (!cleanUser || !password) {
      setAlert({ type: 'danger', message: 'Please enter both username and password.' });
      return;
    }

    setSubmitting(true);
    try {
      const data = await SuperAdminApi.login(cleanUser, password);
      if (data?.token) {
        SuperAdminSession.setSession(data.token, data.admin);
        setAlert({ type: 'success', message: 'Authentication successful! Redirecting...' });
        setTimeout(() => {
          onSuccess(data.admin);
        }, 400);
      } else {
        setAlert({ type: 'danger', message: data?.message || 'Invalid username or password.' });
        setSubmitting(false);
      }
    } catch (err) {
      setAlert({
        type: 'danger',
        message: err.message || 'Connection error. Please ensure the backend server is running.',
      });
      setSubmitting(false);
    }
  };

  return (
    <div className="sa-auth-wrapper">
      <div className="sa-auth-card">
        <div className="sa-auth-header">
          <div className="sa-auth-badge">
            <FaShieldHalved /> Platform Control
          </div>
          <h1>Super Admin Login</h1>
          <p>Enter your credentials to access the master administrative dashboard.</p>
        </div>

        {alert ? (
          <div className={`sa-alert ${alert.type === 'success' ? 'sa-alert-success' : 'sa-alert-danger'}`}>
            {alert.type === 'success' ? <FaCircleCheck /> : <FaCircleExclamation />}
            <span>{alert.message}</span>
          </div>
        ) : null}

        <form onSubmit={handleSubmit} autoComplete="off" noValidate>
          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-login-username">
              Super Admin Username
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaRegUser />
              </span>
              <input
                type="text"
                id="sa-login-username"
                className="sa-form-control"
                placeholder="Enter your username"
                value={username}
                onChange={(e) => setUsername(e.target.value)}
                required
                autoFocus
              />
            </div>
          </div>

          <div className="sa-form-group">
            <label className="sa-form-label" htmlFor="sa-login-password">
              Password
            </label>
            <div className="sa-input-container">
              <span className="sa-input-icon">
                <FaLock />
              </span>
              <input
                type="password"
                id="sa-login-password"
                className="sa-form-control"
                placeholder="••••••••••••"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
              />
            </div>
          </div>

          <button type="submit" className="sa-btn-primary" disabled={submitting}>
            <span>{submitting ? 'Authenticating...' : 'Sign In to Dashboard'}</span>
            {submitting ? <span className="sa-spinner" /> : null}
          </button>
        </form>

        <div className="sa-auth-footer">
          Need a new Super Admin account?{' '}
          <a
            href={buildSuperAdminUrl('register')}
            onClick={(e) => {
              e.preventDefault();
              onNavigate('register');
            }}
          >
            Register with Master Key
          </a>
        </div>
      </div>
    </div>
  );
}
