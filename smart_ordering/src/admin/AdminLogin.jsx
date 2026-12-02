import React, { useState } from 'react';
import { AdminApi, AdminSession } from './adminApi';

export default function AdminLogin({ businessId, businessName, onSuccess }) {
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError('');

    const cleanId = identifier.trim();
    if (!cleanId || !password) {
      setError('Enter both your email or username and your password.');
      return;
    }

    setLoading(true);
    try {
      const payload = await AdminApi.post('/api/auth/login', {
        email_or_username: cleanId,
        password,
      });

      if (!payload.user || payload.user.role !== 'Admin') {
        setError('The Admin Panel is for administrators only.');
        return;
      }

      if (
        businessId &&
        payload.user.business_id &&
        String(payload.user.business_id).trim() !== String(businessId).trim()
      ) {
        setError(
          `This account belongs to Business ${payload.user.business_id}, not Business ${businessId}.`
        );
        return;
      }

      AdminSession.save(payload.token, payload.user);
      onSuccess(payload.user);
    } catch (err) {
      setError(err.message || 'Sign in failed.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-login-page">
      <main className="admin-login-card">
        <div className="admin-login-brand">
          <div className="admin-login-mark">IQ</div>
          <h1>Admin Panel</h1>
          <p>
            {businessName
              ? `Sign in to ${businessName}`
              : 'Sign in with your POS administrator account'}
            {businessId ? ` (Business ${businessId})` : ''}
          </p>
        </div>

        {error && <div className="admin-login-alert">{error}</div>}

        <form onSubmit={handleSubmit} noValidate>
          <div className="admin-field">
            <label htmlFor="admin-identifier">Email or username</label>
            <input
              id="admin-identifier"
              type="text"
              placeholder="admin@business.com"
              autoComplete="username"
              value={identifier}
              onChange={(e) => setIdentifier(e.target.value)}
              autoFocus
              required
            />
          </div>

          <div className="admin-field">
            <label htmlFor="admin-password">Password</label>
            <input
              id="admin-password"
              type="password"
              placeholder="Enter your password"
              autoComplete="current-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              required
            />
          </div>

          <button type="submit" className="admin-btn-primary" disabled={loading}>
            {loading ? 'Signing in…' : 'Sign in'}
          </button>
        </form>
      </main>
    </div>
  );
}
