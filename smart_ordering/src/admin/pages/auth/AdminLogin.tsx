import React, { useState } from 'react';
import { useNavigate, useLocation } from 'react-router-dom';
import { Lock, User, Eye, EyeOff, Utensils, ShieldCheck, ArrowRight } from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';

export const AdminLogin: React.FC = () => {
  const { login } = useAdminAuth();
  const navigate = useNavigate();
  const location = useLocation();

  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  const from = (location.state as any)?.from?.pathname || '/admin/dashboard';

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!username.trim() || !password.trim()) {
      setError('Please provide both username and password.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      await login(username.trim(), password.trim());
      navigate(from, { replace: true });
    } catch (err: any) {
      console.error('Login error:', err);
      setError(err.message || 'Invalid username or password. Please verify and try again.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div style={{
      minHeight: '100vh',
      display: 'flex',
      background: 'linear-gradient(135deg, #f8fafc 0%, #e2e8f0 100%)',
    }}>
      {/* Left Branding Side */}
      <div style={{
        flex: 1,
        background: 'linear-gradient(145deg, #064e3b 0%, #065f46 50%, #047857 100%)',
        color: '#ffffff',
        padding: '60px 50px',
        display: 'flex',
        flexDirection: 'column',
        justifyContent: 'space-between',
        position: 'relative',
        overflow: 'hidden',
      }} className="hidden md:flex">
        {/* Abstract background glows */}
        <div style={{
          position: 'absolute',
          top: '-10%',
          right: '-10%',
          width: '350px',
          height: '350px',
          borderRadius: '50%',
          background: 'rgba(52, 211, 153, 0.15)',
          filter: 'blur(60px)',
        }} />

        <div>
          <div style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: '10px',
            background: 'rgba(255,255,255,0.12)',
            padding: '8px 16px',
            borderRadius: '9999px',
            fontSize: '13px',
            fontWeight: 700,
            backdropFilter: 'blur(8px)',
            marginBottom: '40px',
          }}>
            <Utensils size={16} />
            <span>Smart Ordering Ecosystem</span>
          </div>

          <h1 style={{
            fontSize: '38px',
            fontWeight: 800,
            lineHeight: 1.15,
            letterSpacing: '-0.5px',
            marginBottom: '16px',
          }}>
            Next-Gen Restaurant POS & Administration
          </h1>
          <p style={{
            fontSize: '16px',
            color: 'rgba(255,255,255,0.82)',
            maxWidth: '460px',
            lineHeight: 1.6,
          }}>
            Unified control center for digital menus, table QR ordering, real-time kitchen displays, inventory, and automated analytics reports.
          </p>
        </div>

        <div style={{
          display: 'flex',
          gap: '24px',
          fontSize: '13px',
          color: 'rgba(255,255,255,0.7)',
        }}>
          <div>✓ Multi-Tenant Sync</div>
          <div>✓ Live KDS Tickets</div>
          <div>✓ Serverless Delivery</div>
        </div>
      </div>

      {/* Right Login Form Side */}
      <div style={{
        flex: 1,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '30px 20px',
      }}>
        <div style={{
          width: '100%',
          maxWidth: '420px',
          background: '#ffffff',
          borderRadius: '24px',
          padding: '40px 34px',
          boxShadow: '0 20px 45px rgba(15, 23, 42, 0.08)',
          border: '1px solid rgba(226, 232, 240, 0.8)',
        }}>
          <div style={{ marginBottom: '28px' }}>
            <div style={{
              width: '44px',
              height: '44px',
              borderRadius: '12px',
              background: '#ecfdf5',
              color: '#059669',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              marginBottom: '16px',
            }}>
              <ShieldCheck size={24} />
            </div>
            <h2 style={{ fontSize: '24px', fontWeight: 800, color: '#0f172a' }}>Admin Sign In</h2>
            <p style={{ fontSize: '13.5px', color: '#64748b', marginTop: '4px' }}>
              Access catalogue, terminals and staff for this business.
            </p>
          </div>

          {error && (
            <div style={{
              background: '#fef2f2',
              border: '1px solid #fecaca',
              color: '#b91c1c',
              padding: '12px 14px',
              borderRadius: '10px',
              fontSize: '13px',
              fontWeight: 600,
              marginBottom: '20px',
            }}>
              {error}
            </div>
          )}

          <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '18px' }}>
            <div className="admin-form-group">
              <label className="admin-label">Username</label>
              <div style={{ position: 'relative' }}>
                <User size={16} style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
                <input
                  type="text"
                  required
                  autoFocus
                  autoComplete="username"
                  placeholder="Enter username or email"
                  className="admin-input"
                  style={{ paddingLeft: '38px' }}
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                />
              </div>
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Password</label>
              <div style={{ position: 'relative' }}>
                <Lock size={16} style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  autoComplete="current-password"
                  placeholder="••••••••"
                  className="admin-input"
                  style={{ paddingLeft: '38px', paddingRight: '38px' }}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  style={{
                    position: 'absolute',
                    right: '12px',
                    top: '50%',
                    transform: 'translateY(-50%)',
                    background: 'none',
                    border: 'none',
                    color: '#94a3b8',
                    cursor: 'pointer',
                  }}
                >
                  {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={loading}
              className="admin-btn admin-btn-primary"
              style={{
                width: '100%',
                padding: '12px',
                fontSize: '14.5px',
                marginTop: '6px',
                opacity: loading ? 0.7 : 1,
              }}
            >
              {loading ? (
                <div className="spinner-primary" style={{ width: '18px', height: '18px', borderWidth: '2px', borderColor: 'white', borderTopColor: 'transparent' }} />
              ) : (
                <>
                  <span>Sign In to Admin Panel</span>
                  <ArrowRight size={16} />
                </>
              )}
            </button>
          </form>
        </div>
      </div>
    </div>
  );
};

export default AdminLogin;
