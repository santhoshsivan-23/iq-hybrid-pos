import React, { useState, useEffect } from 'react';
import {
  UserCheck,
  Plus,
  Search,
  Edit2,
  Trash2,
  Shield,
  KeyRound,
} from 'lucide-react';
import { collection, getDocs, doc, setDoc, deleteDoc, query, where, serverTimestamp } from 'firebase/firestore';
import { db } from '@/config/firebase';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { useBusiness } from '@/shared/context/BusinessContext';
import { authService } from '@/services/authService';
import { User, UserRole, UserStatus } from '@/types';
import UserModal from './UserModal';

export const UserManagement: React.FC = () => {
  const { user: currentUser } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = currentUser?.business_id || contextBusinessId;

  const [users, setUsers] = useState<User[]>([]);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);

  const [editingUser, setEditingUser] = useState<User | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);

  const loadData = async () => {
    try {
      const colRef = collection(db, 'users');
      // Strictly filter users belonging to this business ID
      const q = query(colRef, where('business_id', '==', String(businessId)));
      const snap = await getDocs(q);
      const list = snap.docs.map((d) => ({ id: d.id, ...d.data() } as User));
      setUsers(list);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load users for business:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [businessId]);

  const handleSave = async (data: {
    username: string;
    email: string;
    password?: string;
    role: UserRole;
    pin_code?: string;
    status: UserStatus;
  }) => {
    if (editingUser) {
      const docRef = doc(db, 'users', editingUser.id);
      await setDoc(docRef, {
        username: data.username,
        email: data.email,
        role: data.role,
        pin_code: data.pin_code,
        status: data.status,
        updated_at: serverTimestamp(),
      }, { merge: true });
    } else {
      await authService.registerUser(data.email, data.password || 'pos123456', data.username, data.role, businessId);
    }
    await loadData();
  };

  const handleDelete = async (userItem: User) => {
    if (userItem.id === currentUser?.id) {
      alert('You cannot delete your own currently logged-in account.');
      return;
    }

    if (window.confirm(`Are you sure you want to remove account "${userItem.username}"?`)) {
      await deleteDoc(doc(db, 'users', userItem.id));
      await loadData();
    }
  };

  const filtered = users.filter((u) => {
    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return u.username.toLowerCase().includes(s) || u.email.toLowerCase().includes(s);
  });

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Staff & Users Management</h1>
          <p className="admin-page-subtitle">
            Configure staff credentials, roles, terminal PIN unlock codes, and authorization levels.
          </p>
        </div>

        <button
          onClick={() => {
            setEditingUser(null);
            setIsModalOpen(true);
          }}
          className="admin-btn admin-btn-primary"
        >
          <Plus size={16} />
          <span>Add Staff Account</span>
        </button>
      </div>

      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <UserCheck size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">User Accounts ({users.length})</h2>
          </div>

          <div style={{ position: 'relative', width: '220px' }}>
            <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
            <input
              type="text"
              placeholder="Search user…"
              className="admin-input"
              style={{ paddingLeft: '32px', fontSize: '12.5px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th>Username</th>
                <th>Email Address</th>
                <th>Role</th>
                <th>PIN Code</th>
                <th>Status</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px' }}>
                    <div className="spinner-primary"></div>
                  </td>
                </tr>
              ) : filtered.length === 0 ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-muted)' }}>
                    No user accounts found. Click 'Add Staff Account' to create one.
                  </td>
                </tr>
              ) : (
                filtered.map((u) => {
                  const isSelf = u.id === currentUser?.id;
                  return (
                    <tr key={u.id}>
                      <td>
                        <div style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                          {u.username}
                        </div>
                        {isSelf && (
                          <span style={{ fontSize: '11px', color: 'var(--primary-dark)', fontWeight: 700 }}>
                            (You)
                          </span>
                        )}
                      </td>
                      <td>{u.email}</td>
                      <td>
                        <span className={`badge-pill badge-${u.role === 'Admin' || u.role === 'Owner' ? 'primary' : 'neutral'}`}>
                          {u.role}
                        </span>
                      </td>
                      <td>
                        {u.pin_code ? (
                          <div style={{ display: 'inline-flex', alignItems: 'center', gap: '4px' }}>
                            <KeyRound size={12} style={{ color: 'var(--text-muted)' }} />
                            <span className="code-chip">{u.pin_code}</span>
                          </div>
                        ) : (
                          <span style={{ color: 'var(--text-muted)' }}>—</span>
                        )}
                      </td>
                      <td>
                        <span className={`badge-pill badge-${u.status === 'Active' ? 'success' : 'neutral'}`}>
                          {u.status}
                        </span>
                      </td>
                      <td style={{ textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: '6px' }}>
                          <button
                            onClick={() => {
                              setEditingUser(u);
                              setIsModalOpen(true);
                            }}
                            className="admin-btn admin-btn-secondary admin-btn-sm"
                            title="Edit user"
                          >
                            <Edit2 size={13} />
                          </button>
                          <button
                            onClick={() => handleDelete(u)}
                            disabled={isSelf}
                            className="admin-btn admin-btn-secondary admin-btn-sm"
                            style={{ color: isSelf ? '#cbd5e1' : '#ef4444', cursor: isSelf ? 'not-allowed' : 'pointer' }}
                            title={isSelf ? 'Cannot delete yourself' : 'Delete user'}
                          >
                            <Trash2 size={13} />
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>
      </div>

      <UserModal
        userItem={editingUser}
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        onSave={handleSave}
      />
    </div>
  );
};

export default UserManagement;
