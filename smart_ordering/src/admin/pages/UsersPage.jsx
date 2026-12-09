import React, { useEffect, useState } from 'react';
import {
  FiAward,
  FiCalendar,
  FiCheckCircle,
  FiEdit2,
  FiLayers,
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
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  AdminPagination,
  AdminSelect,
  EditingLocationBanner,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  formatDate,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './UsersPage.css';

export default function UsersPage({ user: currentUser, businessId }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [users, setUsers] = useState([]);
  const [commissionGroups, setCommissionGroups] = useState([]);
  const [groupSearch, setGroupSearch] = useState('');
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
  const [editingLoc, setEditingLoc] = useState(null);
  const [updateMaster, setUpdateMaster] = useState(false);
  const [locEditTarget, setLocEditTarget] = useState(null);
  const [form, setForm] = useState({
    location_ids: [],
    username: '',
    email: '',
    password: '',
    status: 'Active',
    commission_mode: 'business',
    sales_commission_percentage: '',
    commission_group_ids: [],
  });
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const groupMatchesUserLocations = (group, selectedLocIds) => {
    if (!Array.isArray(selectedLocIds) || selectedLocIds.length === 0) return true;
    const locSet = new Set(selectedLocIds.map(Number));
    if (Array.isArray(group.location_ids) && group.location_ids.length > 0) {
      return group.location_ids.some((id) => locSet.has(Number(id)));
    }
    if (group.location_id != null) {
      return locSet.has(Number(group.location_id));
    }
    return true;
  };

  const loadGroups = async () => {
    try {
      const res = await AdminApi.get(`/api/sales-commission/groups${bizQuery}`);
      setCommissionGroups(Array.isArray(res?.groups) ? res.groups : []);
    } catch {
      // Non-fatal if commission groups endpoint is empty/unavailable
    }
  };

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
    loadGroups();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  useEffect(() => {
    const t = setTimeout(() => {
      load(page, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, search, locVersion]);

  const openCreate = () => {
    setEditingId(null);
    setEditingLoc(null);
    setUpdateMaster(false);
    setFormErr('');
    setGroupSearch('');
    setForm({
      location_ids: writeLocationId ? [writeLocationId] : [],
      username: '',
      email: '',
      password: '',
      status: 'Active',
      commission_mode: 'business',
      sales_commission_percentage: '',
      commission_group_ids: [],
    });
    setModalOpen(true);
  };

  const openUserFormForLocation = (u, loc = null) => {
    const eff = loc ? getEffectiveValuesForLocation(u, loc.id) : u;
    setEditingId(u.id);
    setEditingLoc(loc || null);
    setUpdateMaster(false);
    setFormErr('');
    setGroupSearch('');
    const mode = eff.commission_mode || (eff.sales_commission_percentage != null ? 'user' : 'business');
    setForm({
      location_ids: Array.isArray(u.location_ids)
        ? u.location_ids
        : u.location_id
          ? [u.location_id]
          : writeLocationId
            ? [writeLocationId]
            : [],
      username: u.username || '',
      email: u.email || '',
      password: '',
      status: eff.status || 'Active',
      commission_mode: mode,
      sales_commission_percentage:
        eff.sales_commission_percentage !== null && eff.sales_commission_percentage !== undefined
          ? String(eff.sales_commission_percentage)
          : '',
      commission_group_ids: Array.isArray(eff.commission_group_ids) ? eff.commission_group_ids : [],
    });
    setModalOpen(true);
  };

  const openEdit = (u) => {
    setLocEditTarget(u);
  };

  const handleModalLocationsChange = (nextLocIds) => {
    const validIds = new Set(
      commissionGroups
        .filter((g) => groupMatchesUserLocations(g, nextLocIds))
        .map((g) => Number(g.id))
    );
    setForm((prev) => ({
      ...prev,
      location_ids: nextLocIds,
      commission_group_ids: prev.commission_group_ids.filter((id) => validIds.has(Number(id))),
    }));
  };

  const toggleGroupSelection = (gid) => {
    setForm((prev) => {
      const exists = prev.commission_group_ids.includes(gid);
      return {
        ...prev,
        commission_group_ids: exists
          ? prev.commission_group_ids.filter((id) => id !== gid)
          : [...prev.commission_group_ids, gid],
      };
    });
  };

  const handleSave = async (e) => {
    e?.preventDefault();
    setFormErr('');
    const isMasterAllowed = !editingLoc || updateMaster;
    const allowsUserRules = form.commission_mode === 'user' || form.commission_mode === 'both';
    const rawPct = String(form.sales_commission_percentage ?? '').trim();
    let parsedPct = null;
    if (allowsUserRules && rawPct !== '') {
      const n = Number(rawPct);
      if (!Number.isFinite(n) || n < 0 || n > 100) {
        return setFormErr('Sales Commission Percentage must be between 0 and 100.');
      }
      parsedPct = Math.round(n * 100) / 100;
    }

    let selectedLocIds = Array.isArray(form.location_ids) ? form.location_ids : [];
    if (!editingLoc && selectedLocIds.length === 0) {
      if (writeLocationId) selectedLocIds = [writeLocationId];
      else return setFormErr('Please select at least one business location.');
    }

    let body;
    let reqOpts;
    if (editingId && editingLoc) {
      body = {
        edit_scope: 'location',
        location_id: editingLoc.id,
        status: form.status,
        commission_mode: form.commission_mode,
        sales_commission_percentage: allowsUserRules ? parsedPct : null,
        commission_group_ids: allowsUserRules ? form.commission_group_ids : [],
      };
      if (isMasterAllowed) {
        body.update_master = true;
        body.username = form.username.trim();
        body.email = form.email.trim();
        if (!body.username) return setFormErr('Username is required.');
        if (!body.email) return setFormErr('Email address is required.');
        if (form.password) body.password = form.password;
      }
      reqOpts = { locationId: editingLoc.id };
    } else {
      body = {
        username: form.username.trim(),
        email: form.email.trim(),
        status: form.status,
        location_ids: selectedLocIds,
        location_id: selectedLocIds[0],
        commission_mode: form.commission_mode,
        sales_commission_percentage: allowsUserRules ? parsedPct : null,
        commission_group_ids: allowsUserRules ? form.commission_group_ids : [],
      };
      if (!body.username) return setFormErr('Username is required.');
      if (!body.email) return setFormErr('Email address is required.');
      if (editingId) {
        if (form.password) body.password = form.password;
      } else {
        if (!form.password) return setFormErr('Password is required for a new user.');
        body.password = form.password;
      }
      reqOpts =
        selectedLocIds.length > 1
          ? { locationId: 'all' }
          : selectedLocIds[0]
            ? { locationId: selectedLocIds[0] }
            : undefined;
    }

    setSaving(true);
    try {
      const res = editingId
        ? await AdminApi.put(`/api/users/${editingId}`, body, reqOpts)
        : await AdminApi.post('/api/users', body, reqOpts);
      setModalOpen(false);
      setEditingLoc(null);
      toast(res.message || 'User saved.', 'success');
      await load(page, search);
    } catch (err) {
      setFormErr(err.message || 'Failed to save user.');
    } finally {
      setSaving(false);
    }
  };

  const getUserLocOpts = (u) => {
    const uLocId = u.location_id || (Array.isArray(u.location_ids) && u.location_ids[0]);
    return uLocId ? { locationId: uLocId } : undefined;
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
      const res = await AdminApi.patch(`/api/users/${u.id}/status`, { status: next }, getUserLocOpts(u));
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
      const res = await AdminApi.del(`/api/users/${u.id}`, getUserLocOpts(u));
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
                  <th>Commission</th>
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
                            {(u.locations || u.location_ids) ? (
                              <div style={{ marginTop: 4 }}>
                                <LocationBadges item={u} maxVisible={2} />
                              </div>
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
                        {(() => {
                          const mode = u.commission_mode || (u.sales_commission_percentage != null ? 'user' : 'none');
                          const groups = Array.isArray(u.commission_groups) ? u.commission_groups : [];
                          const modeLabel =
                            mode === 'both'
                              ? 'Both'
                              : mode === 'user'
                                ? 'User'
                                : mode === 'business'
                                  ? 'Business'
                                  : 'None';
                          return (
                            <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                              <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                                <span
                                  className={`adm-badge ${
                                    mode === 'both' || mode === 'user'
                                      ? 'adm-badge-green'
                                      : mode === 'business'
                                        ? 'adm-badge-amber'
                                        : 'adm-badge-gray'
                                  }`}
                                >
                                  {modeLabel}
                                </span>
                                {(mode === 'user' || mode === 'both') && u.sales_commission_percentage != null ? (
                                  <span style={{ fontSize: 12.5, fontWeight: 700, color: '#0f172a' }}>
                                    {Number(u.sales_commission_percentage).toFixed(2)}%
                                  </span>
                                ) : null}
                              </div>
                              {groups.length > 0 ? (
                                <span style={{ fontSize: 11.5, color: '#475569' }}>
                                  Groups: {groups.slice(0, 2).map((g) => g.name).join(', ')}
                                  {groups.length > 2 ? ` +${groups.length - 2}` : ''}
                                </span>
                              ) : null}
                            </div>
                          );
                        })()}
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
        onClose={() => {
          setModalOpen(false);
          setEditingLoc(null);
        }}
        title={
          editingId
            ? `Edit User${editingLoc ? ` — ${editingLoc.name}` : ''}`
            : 'Add User'
        }
        subtitle="Manage POS staff login credentials and active status."
        icon={<FiUser />}
        iconColor="green"
        size="sm"
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => {
                setModalOpen(false);
                setEditingLoc(null);
              }}
            >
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

          <EditingLocationBanner location={editingLoc} />

          {editingLoc ? (
            <div style={{ marginBottom: 14 }}>
              <AdminCheckbox
                checked={updateMaster}
                onChange={setUpdateMaster}
                label="Update master username, email & password across all locations"
              />
            </div>
          ) : (
            <div className="adm-modal-section">
              <LocationPicker
                mode="multi"
                selectedIds={form.location_ids}
                onChange={handleModalLocationsChange}
                label="Assigned Locations *"
                hint="Select every location where this staff user can sign in and access orders."
              />
            </div>
          )}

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
                disabled={Boolean(editingLoc) && !updateMaster}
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
                disabled={Boolean(editingLoc) && !updateMaster}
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
                disabled={Boolean(editingLoc) && !updateMaster}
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

            <div className="adm-field">
              <label className="adm-label" htmlFor="usr-commission-mode">
                <FiPercent /> Commission Type
              </label>
              <AdminSelect
                id="usr-commission-mode"
                value={form.commission_mode}
                onChange={(val) => setForm((p) => ({ ...p, commission_mode: val }))}
                options={[
                  { value: 'business', label: 'Business Commission — Business Sales Commission only' },
                  { value: 'user', label: 'User Commission — User % & Commission Groups only' },
                  { value: 'both', label: 'Both — User Commission + Business Sales Commission' },
                  { value: 'none', label: 'None — No sales commission' },
                ]}
              />
            </div>

            {form.commission_mode === 'user' || form.commission_mode === 'both' ? (
              <>
                <div className="adm-field">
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
                    placeholder="Leave blank for NULL"
                    value={form.sales_commission_percentage}
                    onChange={(e) =>
                      setForm((p) => ({ ...p, sales_commission_percentage: e.target.value }))
                    }
                  />
                  <span className="adm-hint">
                    Applied to remaining items not claimed by Product or Category Commission Groups.
                  </span>
                </div>

                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label">
                    <FiLayers /> Commission Group ({form.commission_group_ids.length} selected)
                  </label>
                  <div
                    style={{
                      border: '1px solid #e2e8f0',
                      borderRadius: 10,
                      background: '#ffffff',
                      overflow: 'hidden',
                    }}
                  >
                    <div style={{ padding: 8, background: '#f8fafc', borderBottom: '1px solid #e2e8f0' }}>
                      <input
                        type="text"
                        className="adm-input"
                        style={{ height: 34, fontSize: 12.5 }}
                        placeholder="Filter Commission Groups…"
                        value={groupSearch}
                        onChange={(e) => setGroupSearch(e.target.value)}
                      />
                    </div>
                    <div style={{ maxHeight: 180, overflowY: 'auto', padding: 6 }}>
                      {commissionGroups
                        .filter((g) => {
                          const targetLocs = editingLoc ? [editingLoc.id] : form.location_ids;
                          if (!groupMatchesUserLocations(g, targetLocs)) return false;
                          return (
                            !groupSearch.trim() ||
                            (g.name || '').toLowerCase().includes(groupSearch.trim().toLowerCase())
                          );
                        })
                        .map((g) => {
                          const checked = form.commission_group_ids.includes(g.id);
                          const rateText =
                            g.commission_type === 'Percentage'
                              ? `${Number(g.commission_value || 0).toFixed(2)}%`
                              : `${Number(g.commission_value || 0).toFixed(2)}/unit`;
                          return (
                            <label
                              key={g.id}
                              style={{
                                display: 'flex',
                                alignItems: 'center',
                                justifyContent: 'space-between',
                                gap: 8,
                                padding: '7px 8px',
                                borderRadius: 6,
                                cursor: 'pointer',
                                background: checked ? '#eff6ff' : 'transparent',
                                fontSize: 13,
                              }}
                            >
                              <span style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                                <input
                                  type="checkbox"
                                  checked={checked}
                                  onChange={() => toggleGroupSelection(g.id)}
                                />
                                <span style={{ fontWeight: checked ? 600 : 500, color: '#0f172a' }}>
                                  {g.name}
                                </span>
                              </span>
                              <span style={{ fontSize: 11.5, color: '#64748b' }}>
                                {g.target_type} · {rateText}
                              </span>
                            </label>
                          );
                        })}
                      {commissionGroups.length === 0 ? (
                        <div style={{ padding: 12, textAlign: 'center', fontSize: 12.5, color: '#64748b' }}>
                          No Commission Groups created yet.
                        </div>
                      ) : null}
                    </div>
                  </div>
                  <span className="adm-hint">
                    Only the selected Commission Groups will earn Product or Category commission for this user.
                  </span>
                </div>
              </>
            ) : (
              <div
                style={{
                  padding: '10px 12px',
                  borderRadius: 8,
                  background: '#f8fafc',
                  border: '1px solid #e2e8f0',
                  fontSize: 12.5,
                  color: '#475569',
                }}
              >
                {form.commission_mode === 'business'
                  ? 'This user receives Business Sales Commission Configuration only.'
                  : 'Sales commission is disabled for this user.'}
              </div>
            )}
          </div>
        </form>
      </AdminModal>

      <LocationEditSelectorModal
        open={Boolean(locEditTarget)}
        entityTitle={locEditTarget ? `Edit User — ${locEditTarget.username || ''}` : ''}
        record={locEditTarget}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return {
            status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
            commission_mode:
              eff.commission_mode || (eff.sales_commission_percentage != null ? 'user' : 'business'),
            sales_commission_percentage:
              eff.sales_commission_percentage != null ? String(eff.sales_commission_percentage) : '',
            commission_group_ids: Array.isArray(eff.commission_group_ids) ? eff.commission_group_ids : [],
          };
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || locEditTarget || {};
          const st = eff.status || 'Active';
          const mode = eff.commission_mode || 'business';
          const pct =
            eff.sales_commission_percentage != null ? ` · ${eff.sales_commission_percentage}%` : '';
          return `${st} · Mode: ${mode}${pct}`;
        }}
        renderLocationFields={({ location, values, onChange }) => {
          const mode = values.commission_mode || 'business';
          const allows = mode === 'user' || mode === 'both';
          const selGroupSet = new Set((values.commission_group_ids || []).map(Number));
          const matchingGroups = commissionGroups.filter((g) =>
            groupMatchesUserLocations(g, [location.id])
          );
          return (
            <>
              <div className="loc-sel-field">
                <label>Status at {location.name}</label>
                <select
                  value={values.status === 'Inactive' ? 'Inactive' : 'Active'}
                  onChange={(e) => onChange({ ...values, status: e.target.value })}
                >
                  <option value="Active">Active</option>
                  <option value="Inactive">Inactive</option>
                </select>
              </div>
              <div className="loc-sel-field">
                <label>Commission Type</label>
                <select
                  value={mode}
                  onChange={(e) => onChange({ ...values, commission_mode: e.target.value })}
                >
                  <option value="business">Business Commission</option>
                  <option value="user">User Commission</option>
                  <option value="both">Both</option>
                  <option value="none">None</option>
                </select>
              </div>
              {allows ? (
                <>
                  <div className="loc-sel-field">
                    <label>Sales Commission (%)</label>
                    <input
                      type="number"
                      min="0"
                      max="100"
                      step="0.01"
                      placeholder="Optional"
                      value={values.sales_commission_percentage ?? ''}
                      onChange={(e) =>
                        onChange({ ...values, sales_commission_percentage: e.target.value })
                      }
                    />
                  </div>
                  <div className="loc-sel-field full-span">
                    <label>Commission Groups</label>
                    <div className="loc-sel-checkgrid">
                      {!matchingGroups.length ? (
                        <span className="loc-sel-hint">No commission groups assigned to this location</span>
                      ) : (
                        matchingGroups.map((g) => {
                          const checked = selGroupSet.has(Number(g.id));
                          return (
                            <label key={g.id}>
                              <input
                                type="checkbox"
                                checked={checked}
                                onChange={() => {
                                  const curr = Array.isArray(values.commission_group_ids)
                                    ? values.commission_group_ids.map(Number)
                                    : [];
                                  const next = checked
                                    ? curr.filter((x) => x !== Number(g.id))
                                    : [...curr, Number(g.id)];
                                  onChange({ ...values, commission_group_ids: next });
                                }}
                              />
                              <span>{g.name}</span>
                            </label>
                          );
                        })
                      )}
                    </div>
                  </div>
                </>
              ) : null}
            </>
          );
        }}
        validateCustomValues={(vals, loc) => {
          if (
            vals.sales_commission_percentage !== null &&
            vals.sales_commission_percentage !== undefined &&
            String(vals.sales_commission_percentage).trim() !== ''
          ) {
            const p = Number(vals.sales_commission_percentage);
            if (!Number.isFinite(p) || p < 0 || p > 100) {
              return `${loc.name}: Sales commission percentage must be between 0 and 100.`;
            }
          }
          return null;
        }}
        onSelectLocation={(loc) => {
          const u = locEditTarget;
          setLocEditTarget(null);
          openUserFormForLocation(u, loc);
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const u = locEditTarget;
          const norm = assignments.map((a) => {
            if (a.mode === 'custom' && a.values) {
              const v = { ...a.values };
              const allows = v.commission_mode === 'user' || v.commission_mode === 'both';
              const rawPct =
                v.sales_commission_percentage != null
                  ? String(v.sales_commission_percentage).trim()
                  : '';
              v.sales_commission_percentage =
                allows && rawPct !== '' ? Math.round(Number(rawPct) * 100) / 100 : null;
              if (Array.isArray(v.commission_group_ids)) {
                v.commission_group_ids_json = JSON.stringify(v.commission_group_ids);
              }
              return { location_id: a.location_id, mode: 'custom', values: v };
            }
            return a;
          });
          await AdminApi.put(`/api/users/${u.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: norm,
          });
          toast('User assigned to selected location(s).', 'success');
          setLocEditTarget(null);
          await load(page, search);
        }}
        onClose={() => setLocEditTarget(null)}
      />
    </div>
  );
}
