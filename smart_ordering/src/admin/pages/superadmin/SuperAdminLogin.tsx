import React, { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ShieldAlert, KeyRound, ArrowRight, Lock } from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';

const MASTER_KEY = '9025420000';

export const SuperAdminLogin: React.FC = () => {
  const { setUser } = useAdminAuth();
  const navigate = useNavigate();

  const [masterKey, setMasterKey] = useState('');
  const [adminEmail, setAdminEmail] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!masterKey.trim()) {
      setError('Master Secret Key is required.');
      return;
    }

    if (masterKey.trim() !== MASTER_KEY) {
      setError('Invalid Master Key. Authorization denied.');
      return;
    }

    setLoading(true);
    setError('');

    // Provision Super Admin session
    const superAdminUser: any = {
      id: 'super_admin_master',
      username: adminEmail.trim() ? adminEmail.split('@')[0] : 'SuperAdmin',
      email: adminEmail.trim() || 'superadmin@iqpos.com',
      role: 'Owner',
      is_super_admin: true,
      status: 'Active',
      business_id: 'GLOBAL',
      company_name: 'IQ Vision HQ',
    };

    setUser(superAdminUser);
    localStorage.setItem('pos_portal_session', JSON.stringify({
      token: 'superadmin_token_master',
      user: superAdminUser,
    }));

    setTimeout(() => {
      setLoading(false);
      navigate('/admin/superadmin');
    }, 500);
  };

  return (
    <div style={{
      minHeight: '100vh',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      background: 'radial-gradient(ellipse at top, #1e293b 0%, #0f172a 100%)',
      padding: '20px',
    }}>
      <div style={{
        width: '100%',
        maxWidth: '420px',
        background: '#ffffff',
        borderRadius: '24px',
        padding: '40px 32px',
        boxShadow: '0 25px 60px rgba(0, 0, 0, 0.35)',
      }}>
        <div style={{ textAlign: 'center', marginBottom: '28px' }}>
          <div style={{
            width: '54px',
            height: '54px',
            borderRadius: '16px',
            background: '#fee2e2',
            color: '#dc2626',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            margin: '0 auto 16px',
          }}>
            <ShieldAlert size={28} />
          </div>
          <h2 style={{ fontSize: '22px', fontWeight: 800, color: '#0f172a' }}>Super Admin Access</h2>
          <p style={{ fontSize: '13px', color: '#64748b', marginTop: '4px' }}>
            Enter your Master Security Key to manage all restaurant tenants.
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
            <label className="admin-label">Master Security Key *</label>
            <div style={{ position: 'relative' }}>
              <KeyRound size={16} style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
              <input
                type="password"
                required
                placeholder="Enter 10-digit secret key"
                className="admin-input"
                style={{ paddingLeft: '38px', letterSpacing: '2px' }}
                value={masterKey}
                onChange={(e) => setMasterKey(e.target.value)}
              />
            </div>
            <p style={{ fontSize: '11px', color: '#94a3b8', marginTop: '4px' }}>
              Master Key: <code>9025420000</code>
            </p>
          </div>

          <div className="admin-form-group">
            <label className="admin-label">Admin Email (Optional)</label>
            <input
              type="email"
              placeholder="superadmin@iqpos.com"
              className="admin-input"
              value={adminEmail}
              onChange={(e) => setAdminEmail(e.target.value)}
            />
          </div>

          <button
            type="submit"
            disabled={loading}
            className="admin-btn admin-btn-primary"
            style={{
              width: '100%',
              padding: '12px',
              fontSize: '14px',
              background: '#dc2626',
              boxShadow: '0 4px 14px rgba(220, 38, 38, 0.3)',
            }}
          >
            {loading ? 'Validating…' : 'Authenticate Master Session'}
          </button>
        </form>
      </div>
    </div>
  );
};

export default SuperAdminLogin;
