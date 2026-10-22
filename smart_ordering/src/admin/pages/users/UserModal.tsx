import React, { useState, useEffect } from 'react';
import { X } from 'lucide-react';
import { User, UserRole, UserStatus } from '@/types';

interface UserModalProps {
  userItem: User | null;
  isOpen: boolean;
  onClose: () => void;
  onSave: (data: {
    username: string;
    email: string;
    password?: string;
    role: UserRole;
    pin_code?: string;
    status: UserStatus;
  }) => Promise<void>;
}

export const UserModal: React.FC<UserModalProps> = ({
  userItem,
  isOpen,
  onClose,
  onSave,
}) => {
  const [username, setUsername] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [role, setRole] = useState<UserRole>('Staff');
  const [pinCode, setPinCode] = useState('');
  const [status, setStatus] = useState<UserStatus>('Active');

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (userItem) {
      setUsername(userItem.username || '');
      setEmail(userItem.email || '');
      setPassword('');
      setRole(userItem.role || 'Staff');
      setPinCode(userItem.pin_code || '');
      setStatus(userItem.status || 'Active');
    } else {
      setUsername('');
      setEmail('');
      setPassword('');
      setRole('Staff');
      setPinCode('');
      setStatus('Active');
    }
    setError('');
  }, [userItem, isOpen]);

  if (!isOpen) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!username.trim() || !email.trim()) {
      setError('Username and email are required.');
      return;
    }
    if (!userItem && !password.trim()) {
      setError('Password is required for new accounts.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      await onSave({
        username: username.trim(),
        email: email.trim(),
        password: password.trim() ? password.trim() : undefined,
        role,
        pin_code: pinCode.trim(),
        status,
      });
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to save staff account.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">
            {userItem ? `Edit Account · ${userItem.username}` : 'Create Staff Account'}
          </h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit}>
          <div className="admin-modal-body">
            {error && (
              <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                {error}
              </div>
            )}

            <div className="admin-form-group">
              <label className="admin-label">Username *</label>
              <input
                type="text"
                required
                placeholder="e.g. john_waiter"
                className="admin-input"
                value={username}
                onChange={(e) => setUsername(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Email Address *</label>
              <input
                type="email"
                required
                placeholder="john@iqpos.com"
                className="admin-input"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">
                {userItem ? 'New Password (leave blank to keep current)' : 'Account Password *'}
              </label>
              <input
                type="password"
                placeholder="••••••••"
                className="admin-input"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
              />
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '14px' }}>
              <div className="admin-form-group">
                <label className="admin-label">Assigned Role</label>
                <select
                  className="admin-select"
                  value={role}
                  onChange={(e) => setRole(e.target.value as UserRole)}
                >
                  <option value="Admin">Administrator</option>
                  <option value="Staff">Staff (Order Entry)</option>
                  <option value="Cashier">Cashier</option>
                  <option value="Kitchen">Kitchen Staff</option>
                </select>
              </div>

              <div className="admin-form-group">
                <label className="admin-label">POS Terminal 4-Digit PIN</label>
                <input
                  type="text"
                  maxLength={4}
                  placeholder="1234"
                  className="admin-input"
                  value={pinCode}
                  onChange={(e) => setPinCode(e.target.value)}
                />
              </div>
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Account Status</label>
              <select
                className="admin-select"
                value={status}
                onChange={(e) => setStatus(e.target.value as UserStatus)}
              >
                <option value="Active">Active</option>
                <option value="Inactive">Inactive</option>
              </select>
            </div>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Saving…' : 'Save User'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default UserModal;
