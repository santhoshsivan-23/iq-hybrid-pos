import React, { useState } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { ShieldAlert, KeyRound, Lock, ArrowRight, User, AlertCircle } from 'lucide-react';
import { useSuperAdminAuth } from '../context/SuperAdminAuthContext';
import { SECRET_REGISTRATION_KEY } from '@/services/superAdminService';

export const SuperAdminLogin: React.FC = () => {
  const { login } = useSuperAdminAuth();
  const navigate = useNavigate();

  const [mode, setMode] = useState<'credentials' | 'master_key'>('credentials');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [masterKey, setMasterKey] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setLoading(true);

    try {
      if (mode === 'master_key') {
        if (!masterKey.trim()) {
          throw new Error('Master Secret Key is required.');
        }
        await login({ master_key: masterKey.trim() });
      } else {
        if (!username.trim() || !password) {
          throw new Error('Username and password are required.');
        }
        await login({ username: username.trim(), password });
      }

      navigate('/superadmin/dashboard');
    } catch (err: any) {
      setError(err.message || 'Authorization failed. Please check your credentials.');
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
        maxWidth: '440px',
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
            <ShieldAlert size={30} />
          </div>
          <h2 style={{ fontSize: '24px', fontWeight: 800, color: '#ffffff', letterSpacing: '-0.3px' }}>
            Super Admin Console
          </h2>
          <p style={{ fontSize: '13px', color: '#94a3b8', marginTop: '6px' }}>
            Top-level system administration & platform control
          </p>
        </div>

        {/* Auth Mode Toggle */}
        <div style={{
          display: 'grid',
          gridTemplateColumns: '1fr 1fr',
          gap: '6px',
          background: '#090e1a',
          padding: '4px',
          borderRadius: '12px',
          marginBottom: '24px',
          border: '1px solid #1e293b',
        }}>
          <button
            type="button"
            onClick={() => { setMode('credentials'); setError(''); }}
            style={{
              padding: '8px',
              border: 'none',
              borderRadius: '8px',
              fontSize: '12.5px',
              fontWeight: 700,
              cursor: 'pointer',
              background: mode === 'credentials' ? '#ef4444' : 'transparent',
              color: mode === 'credentials' ? '#ffffff' : '#94a3b8',
              transition: 'all 0.2s',
            }}
          >
            Credentials Login
          </button>
          <button
            type="button"
            onClick={() => { setMode('master_key'); setError(''); }}
            style={{
              padding: '8px',
              border: 'none',
              borderRadius: '8px',
              fontSize: '12.5px',
              fontWeight: 700,
              cursor: 'pointer',
              background: mode === 'master_key' ? '#ef4444' : 'transparent',
              color: mode === 'master_key' ? '#ffffff' : '#94a3b8',
              transition: 'all 0.2s',
            }}
          >
            Master Key
          </button>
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

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '18px' }}>
          {mode === 'credentials' ? (
            <>
              <div className="sa-form-group" style={{ margin: 0 }}>
                <label className="sa-label">Super Admin Username or Email</label>
                <div style={{ position: 'relative' }}>
                  <User size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
                  <input
                    type="text"
                    required
                    placeholder="Enter superadmin username or email"
                    className="sa-input"
                    style={{ paddingLeft: '40px' }}
                    value={username}
                    onChange={(e) => setUsername(e.target.value)}
                  />
                </div>
              </div>

              <div className="sa-form-group" style={{ margin: 0 }}>
                <label className="sa-label">Password</label>
                <div style={{ position: 'relative' }}>
                  <Lock size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#64748b' }} />
                  <input
                    type="password"
                    required
                    placeholder="Enter password"
                    className="sa-input"
                    style={{ paddingLeft: '40px' }}
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                  />
                </div>
              </div>
            </>
          ) : (
            <div className="sa-form-group" style={{ margin: 0 }}>
              <label className="sa-label">Master Security Key *</label>
              <div style={{ position: 'relative' }}>
                <KeyRound size={16} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: '#ef4444' }} />
                <input
                  type="password"
                  required
                  placeholder="Enter 10-digit secret master key"
                  className="sa-input"
                  style={{ paddingLeft: '40px', letterSpacing: '2px' }}
                  value={masterKey}
                  onChange={(e) => setMasterKey(e.target.value)}
                />
              </div>
              <p style={{ fontSize: '11px', color: '#64748b', marginTop: '6px' }}>
                Master Access Key: <code style={{ color: '#ef4444' }}>{SECRET_REGISTRATION_KEY}</code>
              </p>
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="sa-btn sa-btn-primary"
            style={{ width: '100%', padding: '12px', fontSize: '14px', marginTop: '6px' }}
          >
            {loading ? 'Authenticating...' : 'Sign In to Super Admin'}
            <ArrowRight size={16} />
          </button>
        </form>

        <div style={{
          marginTop: '28px',
          paddingTop: '20px',
          borderTop: '1px solid #1e293b',
          display: 'flex',
          flexDirection: 'column',
          gap: '12px',
          textAlign: 'center',
          fontSize: '13px',
        }}>
          <div>
            <span style={{ color: '#94a3b8' }}>Need a new Super Admin account? </span>
            <Link
              to="/superadmin/register"
              style={{ color: '#ef4444', fontWeight: 700, textDecoration: 'none' }}
            >
              Register Here
            </Link>
          </div>

          <div>
            <Link
              to="/admin/login"
              style={{ color: '#64748b', fontSize: '12px', textDecoration: 'none' }}
            >
              ← Go to Customer Admin Panel
            </Link>
          </div>
        </div>
      </div>
    </div>
  );
};

export default SuperAdminLogin;
