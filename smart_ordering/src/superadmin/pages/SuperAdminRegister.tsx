import React, { useState } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { ShieldCheck, KeyRound, Lock, User, Mail, ArrowRight, CheckCircle2, AlertCircle } from 'lucide-react';
import { useSuperAdminAuth } from '../context/SuperAdminAuthContext';
import { SECRET_REGISTRATION_KEY } from '@/services/superAdminService';

export const SuperAdminRegister: React.FC = () => {
  const { register } = useSuperAdminAuth();
  const navigate = useNavigate();

  const [secretKey, setSecretKey] = useState('');
  const [username, setUsername] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [error, setError] = useState('');
  const [success, setSuccess] = useState(false);
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');

    // 1. Validation
    if (!secretKey.trim()) {
      setError('Secret Registration Key is required.');
      return;
    }
    if (secretKey.trim() !== SECRET_REGISTRATION_KEY) {
      setError('Invalid Registration Key. Only authorized personnel may register.');
      return;
    }
    if (!username.trim() || username.trim().length < 3) {
      setError('Username must be at least 3 characters long.');
      return;
    }
    if (password.length < 6) {
      setError('Password must be at least 6 characters long.');
      return;
    }
    if (password !== confirmPassword) {
      setError('Passwords do not match. Please verify your password.');
      return;
    }

    setLoading(true);

    try {
      await register({
        secret_key: secretKey.trim(),
        username: username.trim(),
        email: email.trim() || undefined,
        password,
      });

      setSuccess(true);
      setTimeout(() => {
        navigate('/superadmin/login');
      }, 2000);
    } catch (err: any) {
      setError(err.message || 'Super Admin registration failed.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div style={{
      minHeight: '100vh',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      background: 'radial-gradient(ellipse at top, #170d18 0%, #070a12 100%)',
      padding: '24px',
      fontFamily: 'Inter, system-ui, sans-serif',
    }}>
      <div style={{
        width: '100%',
        maxWidth: '480px',
        background: '#0d1322',
        border: '1px solid #1e293b',
        borderRadius: '24px',
        padding: '40px 32px',
        boxShadow: '0 25px 60px rgba(0, 0, 0, 0.65), 0 0 40px rgba(239, 68, 68, 0.1)',
      }}>
        <div style={{ textAlign: 'center', marginBottom: '28px' }}>
          <div style={{
            width: '58px',
            height: '58px',
            borderRadius: '16px',
            background: 'linear-gradient(135deg, rgba(239, 68, 68, 0.2) 0%, rgba(153, 27, 27, 0.2) 100%)',
            border: '1px solid rgba(239, 68, 68, 0.3)',
            color: '#ef4444',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            margin: '0 auto 16px',
            boxShadow: '0 8px 20px rgba(239, 68, 68, 0.2)',
          }}>
            <ShieldCheck size={30} />
          </div>
          <h2 style={{ fontSize: '24px', fontWeight: 800, color: '#ffffff', letterSpacing: '-0.3px' }}>
            Register Super Admin
          </h2>
          <p style={{ fontSize: '13px', color: '#94a3b8', marginTop: '6px' }}>
            Create a top-level administrator account using your secret key
          </p>
        </div>

        {error && (
          <div style={{
            background: 'rgba(239, 68, 68, 0.1)',
            border: '1px solid rgba(239, 68, 68, 0.3)',
            color: '#fca5a5',
            padding: '12px 14px',
            borderRadius: '10px',
            fontSize: '13px',
            fontWeight: 600,
            marginBottom: '20px',
            display: 'flex',
            alignItems: 'center',
            gap: '8px',
          }}>
            <AlertCircle size={16} style={{ flexShrink: 0 }} />
            <span>{error}</span>
          </div>
        )}

        {success && (
          <div style={{
            background: 'rgba(16, 185, 129, 0.1)',
            border: '1px solid rgba(16, 185, 129, 0.3)',
            color: '#34d399',
            padding: '14px',
            borderRadius: '10px',
            fontSize: '13.5px',
            fontWeight: 700,
            marginBottom: '20px',
            display: 'flex',
            alignItems: 'center',
            gap: '10px',
          }}>
            <CheckCircle2 size={18} />
            <span>Registration successful! Redirecting to Super Admin Login...</span>
          </div>
        )}

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
          <div className="sa-form-group" style={{ margin: 0 }}>
            <label className="sa-label">
              Secret Registration Key *
            </label>
            <div style={{ position: 'relative' }}>
              <KeyRound size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#ef4444' }} />
              <input
                type="password"
                required
                placeholder="Enter 10-digit secret registration key"
                className="sa-input"
                style={{ paddingLeft: '40px', letterSpacing: '2px' }}
                value={secretKey}
                onChange={(e) => setSecretKey(e.target.value)}
              />
            </div>
            <p style={{ fontSize: '11px', color: '#64748b', marginTop: '4px' }}>
              Secret Registration Key: <code style={{ color: '#ef4444' }}>{SECRET_REGISTRATION_KEY}</code>
            </p>
          </div>

          <div className="sa-form-group" style={{ margin: 0 }}>
            <label className="sa-label">Super Admin Username *</label>
            <div style={{ position: 'relative' }}>
              <User size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
              <input
                type="text"
                required
                placeholder="e.g. sivan, superadmin_hq"
                className="sa-input"
                style={{ paddingLeft: '40px' }}
                value={username}
                onChange={(e) => setUsername(e.target.value)}
              />
            </div>
          </div>

          <div className="sa-form-group" style={{ margin: 0 }}>
            <label className="sa-label">Email Address (Optional)</label>
            <div style={{ position: 'relative' }}>
              <Mail size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
              <input
                type="email"
                placeholder="superadmin@iqpos.com"
                className="sa-input"
                style={{ paddingLeft: '40px' }}
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </div>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '12px' }}>
            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Password *</label>
              <div style={{ position: 'relative' }}>
                <Lock size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
                <input
                  type="password"
                  required
                  placeholder="Min 6 characters"
                  className="sa-input"
                  style={{ paddingLeft: '40px' }}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
              </div>
            </div>

            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Confirm Password *</label>
              <div style={{ position: 'relative' }}>
                <Lock size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
                <input
                  type="password"
                  required
                  placeholder="Repeat password"
                  className="sa-input"
                  style={{ paddingLeft: '40px' }}
                  value={confirmPassword}
                  onChange={(e) => setConfirmPassword(e.target.value)}
                />
              </div>
            </div>
          </div>

          <button
            type="submit"
            disabled={loading || success}
            className="sa-btn sa-btn-primary"
            style={{ width: '100%', padding: '12px', fontSize: '14px', marginTop: '10px' }}
          >
            {loading ? 'Registering Account...' : 'Register Super Admin Account'}
            <ArrowRight size={16} />
          </button>
        </form>

        <div style={{
          marginTop: '28px',
          paddingTop: '20px',
          borderTop: '1px solid #1e293b',
          textAlign: 'center',
          fontSize: '13px',
        }}>
          <span style={{ color: '#94a3b8' }}>Already registered? </span>
          <Link
            to="/superadmin/login"
            style={{ color: '#ef4444', fontWeight: 700, textDecoration: 'none' }}
          >
            Sign In Here
          </Link>
        </div>
      </div>
    </div>
  );
};

export default SuperAdminRegister;
