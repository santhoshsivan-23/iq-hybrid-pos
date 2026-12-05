import React, { useEffect, useState } from 'react';
import {
  FiAward,
  FiCalendar,
  FiCheckCircle,
  FiEdit2,
  FiList,
  FiLock,
  FiMail,
  FiPauseCircle,
  FiPercent,
  FiPlayCircle,
  FiPlus,
  FiSave,
  FiSearch,
  FiTrash2,
  FiUser,
  FiUsers,
  FiX,
  FiXCircle,
} from 'react-icons/fi';
import { AdminApi } from '../adminApi';
import { AdminModal, AdminPagination, AdminSelect, formatDate, useAdminFeedback } from '../adminUi';
import './UsersPage.css';

export default function UsersPage({ user: currentUser }) {
  const { toast, confirm } = useAdminFeedback();

  const [users, setUsers] = useState([]);
  const [stats, setStats] = useState({ total: 0, active: 0, inactive: 0 });
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const limit = 20;

  // Modal state
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [form, setForm] = useState({
    username: '',
    email: '',
    password: '',
    status: 'Active',
    sales_commission_percentage: '',
  });
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const load = async (targetPage = page, targetSearch = search) => {
    setLoading(true);
    try {
      let url = `/api/users?page=${targetPage}&limit=${limit}`;
      if (targetSearch.trim()) url += `&search=${encodeURIComponent(targetSearch.trim())}`;
      const payload = await AdminApi.get(url);
      setUsers(payload.users || []);
      const pg = payload.pagination || {};
      setTotal(pg.total || 0);
      setTotalPages(pg.totalPages || 1);
      setStats(payload.stats || { total: pg.total || 0, active: 0, inactive: 0 });
    } catch (err) {
      toast(err.message || 'Could not load users.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const t = setTimeout(() => {
      load(page, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, search]);

  const openCreate = () => {
    setEditingId(null);
    setFormErr('');
    setForm({
      username: '',
      email: '',
      password: '',
      status: 'Active',
      sales_commission_percentage: '',
    });
    setModalOpen(true);
  };

  const openEdit = (u) => {
    setEditingId(u.id);
    setFormErr('');
    setForm({
      username: u.username || '',
      email: u.email || '',
      password: '',
      status: u.status || 'Active',
      sales_commission_percentage:
        u.sales_commission_percentage !== null && u.sales_commission_percentage !== undefined
          ? String(u.sales_commission_percentage)
          : '',
    });
    setModalOpen(true);
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const rawPct = String(form.sales_commission_percentage ?? '').trim();
    let parsedPct = null;
    if (rawPct !== '') {
      const n = Number(rawPct);
      if (!Number.isFinite(n) || n < 0 || n > 100) {
        return setFormErr('Sales Commission Percentage must be between 0 and 100.');
      }
      parsedPct = Math.round(n * 100) / 100;
    }

    const body = {
      username: form.username.trim(),
      email: form.email.trim(),
      status: form.status,
      sales_commission_percentage: parsedPct,
    };
    if (!body.username) return setFormErr('Username is required.');
    if (!body.email) return setFormErr('Email address is required.');
    if (editingId) {
      if (form.password) body.password = form.password;
    } else {
      if (!form.password) return setFormErr('Password is required for a new user.');
      body.password = form.password;
    }

    setSaving(true);
    try {
      const res = editingId
        ? await AdminApi.put(`/api/users/${editingId}`, body)
        : await AdminApi.post('/api/users', body);
      setModalOpen(false);
      toast(res.message || 'User saved.', 'success');
      await load(page, search);
    } catch (err) {
      setFormErr(err.message || 'Failed to save user.');
    } finally {
      setSaving(false);
    }
  };

  const handleToggle = async (u) => {
    const next = u.status === 'Active' ? 'Inactive' : 'Active';
    const ok = await confirm({
      title: next === 'Active' ? 'Activate user' : 'Deactivate user',
      message:
        next === 'Active'
          ? `"${u.username}" will be able to sign in to the POS applications again.`
          : `"${u.username}" will be blocked from signing in to Desktop & Mobile POS until reactivated.`,
      confirmLabel: next === 'Active' ? 'Activate' : 'Deactivate',
      danger: next === 'Inactive',
    });
    if (!ok) return;
    try {
      const res = await AdminApi.patch(`/api/users/${u.id}/status`, { status: next });
      toast(res.message || 'User status updated.', 'success');
      await load(page, search);
    } catch (err) {
      toast(err.message || 'Failed to update status.', 'error');
    }
  };

  const handleDelete = async (u) => {
    const ok = await confirm({
      title: 'Delete User?',
      itemName: `${u.username} (${u.email})`,
      message: 'This cannot be undone. Deactivate the account instead if this staff member may return.',
      confirmLabel: 'Delete User',
      danger: true,
    });
    if (!ok) return;
    try {
      const res = await AdminApi.del(`/api/users/${u.id}`);
      toast(res.message || 'User deleted.', 'success');
      await load(page, search);
    } catch (err) {
      toast(err.message || 'Failed to delete user.', 'error');
    }
  };

  return (
    <div className="usr-page">
      <header className="usr-header">
        <div className="usr-header-left">
          <div className="usr-header-icon">
            <FiUsers />
          </div>
          <div>
            <h1>Users</h1>
            <p>Accounts that can sign in to the Desktop POS and the Mobile POS.</p>
          </div>
        </div>
        <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
          <FiPlus />
          <span>Add User</span>
        </button>
      </header>

      <section className="usr-stats-grid">
        <div className="usr-stat-card green">
          <div className="usr-stat-icon">
            <FiUsers />
          </div>
          <div>
            <p>Total Users</p>
            <h2 style={{ color: '#159b37' }}>{stats.total || 0}</h2>
          </div>
        </div>

        <div className="usr-stat-card blue">
          <div className="usr-stat-icon">
            <FiCheckCircle />
          </div>
          <div>
            <p>Active Users</p>
            <h2 style={{ color: '#1674d4' }}>{stats.active || 0}</h2>
          </div>
        </div>

        <div className="usr-stat-card orange">
          <div className="usr-stat-icon">
            <FiXCircle />
          </div>
          <div>
            <p>Inactive Users</p>
            <h2 style={{ color: '#e8790a' }}>{stats.inactive || 0}</h2>
          </div>
        </div>
      </section>

      <section className="usr-main-card">
        <div className="usr-card-header">
          <div className="usr-card-title">
            <div className="usr-card-title-icon">
              <FiList />
            </div>
            <h2>All Users</h2>
          </div>

          <div className="usr-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="usr-search-input"
              placeholder="Search username or email..."
              value={search}
              onChange={(e) => {
                setSearch(e.target.value);
                setPage(1);
              }}
            />
          </div>
        </div>

        <div className="usr-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading users…</div>
          ) : total === 0 && !search ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <h4>No users yet</h4>
              <p>Add accounts for waiters and cashiers who will sign in to the POS apps.</p>
              <button type="button" className="adm-btn adm-btn-primary" onClick={openCreate}>
                <FiPlus /> Add User
              </button>
            </div>
          ) : !users.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No username or email matches &ldquo;{search}&rdquo;.
            </div>
          ) : (
            <table className="usr-table">
              <thead>
                <tr>
                  <th>Username</th>
                  <th>Email</th>
                  <th>Role</th>
                  <th>Commission %</th>
                  <th>Status</th>
                  <th>Created</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {users.map((u, idx) => {
                  const isAdmin = u.role === 'Admin';
                  const isSelf = currentUser && u.id === currentUser.id;
                  const locked = isAdmin || isSelf;
                  const lockReason = isAdmin
                    ? 'The administrator account is managed from the Account screen'
                    : 'You cannot change your own account here';

                  return (
                    <tr key={u.id}>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                          <div className={`usr-avatar usr-av-${idx % 3}`}>
                            {(u.username || 'U').charAt(0)}
                          </div>
                          <div>
                            <div style={{ fontWeight: 700, fontSize: 14.5, color: '#17213b' }}>{u.username}</div>
                            {isSelf ? (
                              <div style={{ fontSize: 12, color: '#8794aa' }}>That&apos;s you</div>
                            ) : null}
                          </div>
                        </div>
                      </td>

                      <td>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8, color: '#334155' }}>
                          <FiMail color="#8292a9" /> {u.email}
                        </span>
                      </td>

                      <td>
                        <span className={`adm-badge ${isAdmin ? 'adm-badge-amber' : 'adm-badge-gray'}`}>
                          {isAdmin ? <FiAward size={12} /> : <FiUsers size={12} />}
                          {u.role}
                        </span>
                      </td>

                      <td>
                        {u.sales_commission_percentage != null ? (
                          <span className="adm-badge adm-badge-green">
                            {Number(u.sales_commission_percentage).toFixed(2)}%
                          </span>
                        ) : (
                          <span style={{ color: '#94a3b8' }}>—</span>
                        )}
                      </td>

                      <td>
                        <span className={`adm-badge ${u.status === 'Active' ? 'adm-badge-green' : 'adm-badge-red'}`}>
                          <span className="adm-status-dot" />
                          {u.status}
                        </span>
                      </td>

                      <td>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8, color: '#475569' }}>
                          <FiCalendar color="#8795aa" /> {formatDate(u.created_at)}
                        </span>
                      </td>

                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            disabled={isAdmin}
                            title={isAdmin ? lockReason : undefined}
                            onClick={() => openEdit(u)}
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className={`adm-act-btn ${u.status === 'Active' ? 'deactivate' : 'activate'}`}
                            disabled={locked}
                            title={locked ? lockReason : undefined}
                            onClick={() => handleToggle(u)}
                          >
                            {u.status === 'Active' ? <FiPauseCircle /> : <FiPlayCircle />}
                            {u.status === 'Active' ? 'Deactivate' : 'Activate'}
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            disabled={locked}
                            title={locked ? lockReason : undefined}
                            onClick={() => handleDelete(u)}
                          >
                            <FiTrash2 /> Delete
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={total}
          limit={limit}
          label="users"
          onPageChange={setPage}
        />
      </section>

      {/* ADD / EDIT USER MODAL */}
      <AdminModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title={editingId ? 'Edit User' : 'Add User'}
        subtitle="Manage POS staff login credentials and active status."
        icon={<FiUser />}
        iconColor="green"
        size="sm"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setModalOpen(false)}>
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSave}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Save Changes' : 'Save User'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSave}>
          {formErr ? <div className="adm-alert-error">{formErr}</div> : null}

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiUser /> Account Details
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="usr-username"><FiUser /> Username *</label>
              <input
                id="usr-username"
                className="adm-input"
                placeholder="waiter01"
                autoComplete="off"
                value={form.username}
                onChange={(e) => setForm((p) => ({ ...p, username: e.target.value }))}
                required
              />
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label" htmlFor="usr-email"><FiMail /> Email Address *</label>
              <input
                id="usr-email"
                className="adm-input"
                type="email"
                placeholder="waiter01@business.com"
                autoComplete="off"
                value={form.email}
                onChange={(e) => setForm((p) => ({ ...p, email: e.target.value }))}
                required
              />
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: 0 }}>
            <div className="adm-modal-section-title">
              <FiLock /> Credentials &amp; Access
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="usr-pass">
                <FiLock /> Password {editingId ? '' : '*'}
              </label>
              <input
                id="usr-pass"
                className="adm-input"
                type="password"
                placeholder={editingId ? 'Leave blank to keep current password' : 'At least 8 characters'}
                autoComplete="new-password"
                value={form.password}
                onChange={(e) => setForm((p) => ({ ...p, password: e.target.value }))}
              />
              <span className="adm-hint">
                {editingId
                  ? 'Leave blank to keep the current password, or type a new one to reset it.'
                  : 'Minimum 8 characters, with at least one letter and one number.'}
              </span>
            </div>

            <div className="adm-field">
              <label className="adm-label" htmlFor="usr-status"><FiCheckCircle /> Status</label>
              <AdminSelect
                id="usr-status"
                value={form.status}
                onChange={(val) => setForm((p) => ({ ...p, status: val }))}
                options={[
                  { value: 'Active', label: 'Active — can sign in' },
                  { value: 'Inactive', label: 'Inactive — sign-in blocked' },
                ]}
              />
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <label className="adm-label" htmlFor="usr-commission">
                <FiPercent /> Sales Commission Percentage (Optional)
              </label>
              <input
                id="usr-commission"
                className="adm-input"
                type="number"
                min="0"
                max="100"
                step="0.01"
                placeholder="Leave blank for no staff commission"
                value={form.sales_commission_percentage}
                onChange={(e) =>
                  setForm((p) => ({ ...p, sales_commission_percentage: e.target.value }))
                }
              />
              <span className="adm-hint">
                Optional (0–100%). Leave blank to store NULL in the database.
              </span>
            </div>
          </div>
        </form>
      </AdminModal>
    </div>
  );
}
