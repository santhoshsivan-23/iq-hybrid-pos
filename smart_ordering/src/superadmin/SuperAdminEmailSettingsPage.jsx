import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  FaArrowLeft,
  FaArrowsRotate,
  FaBuilding,
  FaChevronRight,
  FaCircleCheck,
  FaCircleXmark,
  FaEnvelopeCircleCheck,
  FaEnvelopeOpen,
  FaFloppyDisk,
  FaGoogle,
  FaHouse,
  FaIdCard,
  FaKey,
  FaLock,
  FaMagnifyingGlass,
  FaPaperPlane,
  FaPenToSquare,
  FaRegCopy,
  FaRegEnvelope,
  FaRegFolderOpen,
  FaStore,
  FaTriangleExclamation,
} from 'react-icons/fa6';
import { SuperAdminApi } from './superAdminApi';
import { buildSuperAdminUrl } from './superAdminRoutes';

function readHashEditParams() {
  if (typeof window === 'undefined') return { id: null, connected: false };
  const hash = window.location.hash || '';
  if (!hash.startsWith('#edit')) return { id: null, connected: false };
  const qs = hash.includes('?') ? hash.split('?')[1] : '';
  const params = new URLSearchParams(qs);
  return {
    id: params.get('id'),
    connected: params.get('connected') === '1',
  };
}

export default function SuperAdminEmailSettingsPage({ onNavigate }) {
  const [allSettings, setAllSettings] = useState([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);

  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('all');

  const [pageAlert, setPageAlert] = useState(null);
  const [viewMode, setViewMode] = useState('list'); // 'list' | 'edit'
  const [currentBusinessId, setCurrentBusinessId] = useState('');

  // Edit form fields
  const [senderEmail, setSenderEmail] = useState('');
  const [clientId, setClientId] = useState('');
  const [clientSecret, setClientSecret] = useState('');
  const [singleConfig, setSingleConfig] = useState(null);
  const [saving, setSaving] = useState(false);
  const [copiedUri, setCopiedUri] = useState(false);

  // Test email modal prompt
  const [testModalOpen, setTestModalOpen] = useState(false);
  const [testRecipientInput, setTestRecipientInput] = useState('');
  const [sendingTest, setSendingTest] = useState(false);

  const redirectUri = useMemo(() => SuperAdminApi.getOAuthCallbackUrl(), []);

  const showAlert = useCallback((message, isError = false) => {
    setPageAlert({ message, isError });
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }, []);

  const loadAllSettings = useCallback(
    async ({ silent = false } = {}) => {
      if (!silent) setRefreshing(true);
      try {
        const data = await SuperAdminApi.get('/api/superadmin/email-settings');
        setAllSettings(Array.isArray(data?.settings) ? data.settings : []);
      } catch (err) {
        if (!silent) {
          showAlert(err.message || 'Network error while loading business email settings.', true);
        }
      } finally {
        setLoading(false);
        setRefreshing(false);
      }
    },
    [showAlert]
  );

  const loadSingleBusinessConfig = useCallback(
    async (bizId) => {
      if (!bizId) return;
      try {
        const data = await SuperAdminApi.get(
          `/api/superadmin/email-settings/${encodeURIComponent(bizId)}`
        );
        if (data?.settings) {
          const s = data.settings;
          setSingleConfig(s);
          setSenderEmail(s.sender_email || '');
          setClientId(s.client_id || '');
          setClientSecret('');
        }
      } catch {
        showAlert('Failed to load configuration details for selected business.', true);
      }
    },
    [showAlert]
  );

  const openListView = useCallback(() => {
    setPageAlert(null);
    setViewMode('list');
    setCurrentBusinessId('');
    try {
      window.location.hash = 'list';
    } catch {
      // ignore
    }
  }, []);

  const openEditView = useCallback(
    async (bizId, { preserveAlert = false } = {}) => {
      if (!bizId) return;
      if (!preserveAlert) setPageAlert(null);
      setCurrentBusinessId(bizId);
      setViewMode('edit');
      try {
        window.location.hash = `edit?id=${encodeURIComponent(bizId)}`;
      } catch {
        // ignore
      }
      window.scrollTo({ top: 0, behavior: 'smooth' });
      await loadSingleBusinessConfig(bizId);
    },
    [loadSingleBusinessConfig]
  );

  // Initial load + hash sync
  useEffect(() => {
    let cancelled = false;
    SuperAdminApi.get('/api/superadmin/email-settings')
      .then(async (data) => {
        if (cancelled) return;
        setAllSettings(Array.isArray(data?.settings) ? data.settings : []);
        const { id, connected } = readHashEditParams();
        if (id) {
          await openEditView(id, { preserveAlert: connected });
          if (!cancelled && connected) {
            showAlert(`Gmail OAuth 2.0 authorized successfully for Business ${id}!`, false);
          }
        }
      })
      .catch((err) => {
        if (!cancelled) {
          showAlert(err.message || 'Network error while loading business email settings.', true);
        }
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [openEditView, showAlert]);

  useEffect(() => {
    const onHashChange = () => {
      const { id, connected } = readHashEditParams();
      if (id) {
        openEditView(id, { preserveAlert: connected });
        if (connected) {
          showAlert(`Gmail OAuth 2.0 authorized successfully for Business ${id}!`, false);
        }
      } else {
        setViewMode('list');
        setCurrentBusinessId('');
      }
    };
    window.addEventListener('hashchange', onHashChange);
    return () => window.removeEventListener('hashchange', onHashChange);
  }, [openEditView, showAlert]);

  // Listen for OAuth popup callback postMessage
  useEffect(() => {
    const onMessage = async (e) => {
      if (e.data && e.data.type === 'GMAIL_CONNECTED') {
        const bizId = e.data.business_id;
        showAlert(`Gmail OAuth 2.0 authorized successfully for Business ${bizId}!`, false);
        await loadAllSettings({ silent: true });
        if (currentBusinessId === bizId) {
          await loadSingleBusinessConfig(bizId);
        }
      }
    };
    window.addEventListener('message', onMessage);
    return () => window.removeEventListener('message', onMessage);
  }, [currentBusinessId, loadAllSettings, loadSingleBusinessConfig, showAlert]);

  const metrics = useMemo(() => {
    const total = allSettings.length;
    const connected = allSettings.filter((s) => s.is_connected).length;
    const pending = allSettings.filter((s) => !s.is_connected && s.client_id_configured).length;
    const unconfigured = allSettings.filter((s) => !s.client_id_configured).length;
    return { total, connected, pending, unconfigured };
  }, [allSettings]);

  const filteredSettings = useMemo(() => {
    const query = search.trim().toLowerCase();
    return allSettings.filter((item) => {
      if (statusFilter !== 'all' && item.status !== statusFilter) return false;
      if (!query) return true;
      return (
        (item.business_name || '').toLowerCase().includes(query) ||
        (item.business_id || '').toLowerCase().includes(query) ||
        (item.sender_email || '').toLowerCase().includes(query) ||
        (item.owner_name || '').toLowerCase().includes(query)
      );
    });
  }, [allSettings, search, statusFilter]);

  const selectedBusinessMeta = useMemo(
    () => allSettings.find((b) => b.business_id === currentBusinessId) || null,
    [allSettings, currentBusinessId]
  );

  const selectedBizName = selectedBusinessMeta
    ? selectedBusinessMeta.business_name
    : currentBusinessId
      ? `Business ${currentBusinessId}`
      : 'Business';

  const handleCopyUri = async () => {
    try {
      await navigator.clipboard.writeText(redirectUri);
      setCopiedUri(true);
      setTimeout(() => setCopiedUri(false), 2000);
    } catch {
      // Fallback via temporary selection isn't needed in modern browsers, show alert if blocked
      showAlert('Could not copy URI automatically. Please copy it from the field.', true);
    }
  };

  const handleSaveCredentials = async (e) => {
    e.preventDefault();
    setPageAlert(null);

    const bizId = currentBusinessId;
    if (!bizId) {
      showAlert('Please select a target business.', true);
      return;
    }

    const payload = {
      business_id: bizId,
      sender_email: senderEmail.trim(),
      client_id: clientId.trim(),
    };
    if (clientSecret.trim()) {
      payload.client_secret = clientSecret.trim();
    }

    setSaving(true);
    try {
      const data = await SuperAdminApi.post('/api/superadmin/email-settings', payload);
      showAlert(data.message || 'Credentials saved successfully!', false);
      await loadAllSettings({ silent: true });
      await loadSingleBusinessConfig(bizId);
    } catch (err) {
      showAlert(err.message || 'Failed to save configuration.', true);
    } finally {
      setSaving(false);
    }
  };

  const handleConnectGmail = () => {
    if (!currentBusinessId) {
      showAlert('Please select a business first.', true);
      return;
    }
    if (!clientId.trim()) {
      showAlert('Please enter and save a valid Google Client ID before connecting.', true);
      return;
    }

    const url = SuperAdminApi.getOAuthConnectUrl(currentBusinessId);
    const w = 600;
    const h = 700;
    const left = window.screen.width / 2 - w / 2;
    const top = window.screen.height / 2 - h / 2;

    window.open(
      url,
      'google_oauth_popup',
      `width=${w},height=${h},top=${top},left=${left},scrollbars=yes,status=yes`
    );
  };

  const handleSendTestEmail = async (e) => {
    e.preventDefault();
    const recipient = testRecipientInput.trim();
    if (!currentBusinessId || !recipient) return;

    setPageAlert(null);
    setSendingTest(true);
    try {
      const data = await SuperAdminApi.post('/api/superadmin/email-settings/test', {
        business_id: currentBusinessId,
        test_recipient: recipient,
      });
      setTestModalOpen(false);
      showAlert(data.message || `Test email dispatched successfully to ${recipient}!`, false);
      await loadAllSettings({ silent: true });
      await loadSingleBusinessConfig(currentBusinessId);
    } catch (err) {
      setTestModalOpen(false);
      showAlert(
        err.message || 'Test email failed. Please re-check OAuth authorization.',
        true
      );
    } finally {
      setSendingTest(false);
    }
  };

  return (
    <>
      {/* Breadcrumb Navigation */}
      <nav className="sa-breadcrumb-nav">
        <a
          href={buildSuperAdminUrl('dashboard')}
          className="sa-breadcrumb-item"
          onClick={(e) => {
            e.preventDefault();
            onNavigate('dashboard');
          }}
        >
          <FaHouse />
          <span>Dashboard</span>
        </a>
        <span className="sa-breadcrumb-separator">
          <FaChevronRight />
        </span>
        <span className="sa-breadcrumb-item" style={{ cursor: 'default' }}>
          Business Settings
        </span>
        <span className="sa-breadcrumb-separator">
          <FaChevronRight />
        </span>
        <button
          type="button"
          className="sa-breadcrumb-item"
          onClick={openListView}
        >
          Business Email Settings
        </button>
        {viewMode === 'edit' ? (
          <>
            <span className="sa-breadcrumb-separator">
              <FaChevronRight />
            </span>
            <span className="sa-breadcrumb-current">Edit: {selectedBizName}</span>
          </>
        ) : null}
      </nav>

      {/* Global Alert Box */}
      {pageAlert ? (
        <div
          className={`sa-alert ${pageAlert.isError ? 'sa-alert-danger' : 'sa-alert-success'}`}
          style={{ marginBottom: 24 }}
        >
          {pageAlert.isError ? <FaTriangleExclamation /> : <FaCircleCheck />}
          <span>{pageAlert.message}</span>
        </div>
      ) : null}

      {/* VIEW 1: LIST / OVERVIEW VIEW */}
      {viewMode === 'list' ? (
        <div>
          <div className="sa-page-title-row">
            <h1 className="sa-page-title">Business Email Settings</h1>
            <p className="sa-page-subtitle">
              View and configure Google OAuth 2.0 sender accounts and automated report dispatch
              credentials across businesses
            </p>
          </div>

          {/* Metrics Cards */}
          <div className="sa-metrics-grid">
            <div className="sa-metric-card">
              <div className="sa-metric-icon-box sa-icon-emerald">
                <FaBuilding />
              </div>
              <div className="sa-metric-info">
                <span className="sa-metric-label">Total Businesses</span>
                <span className="sa-metric-value">{loading ? '--' : metrics.total}</span>
              </div>
            </div>

            <div className="sa-metric-card">
              <div className="sa-metric-icon-box sa-icon-blue">
                <FaCircleCheck />
              </div>
              <div className="sa-metric-info">
                <span className="sa-metric-label">Connected &amp; Active</span>
                <span className="sa-metric-value" style={{ color: '#34d399' }}>
                  {loading ? '--' : metrics.connected}
                </span>
              </div>
            </div>

            <div className="sa-metric-card">
              <div className="sa-metric-icon-box sa-icon-amber">
                <FaTriangleExclamation />
              </div>
              <div className="sa-metric-info">
                <span className="sa-metric-label">Pending Connection</span>
                <span className="sa-metric-value" style={{ color: '#fbbf24' }}>
                  {loading ? '--' : metrics.pending}
                </span>
              </div>
            </div>

            <div className="sa-metric-card">
              <div className="sa-metric-icon-box sa-icon-purple">
                <FaEnvelopeOpen />
              </div>
              <div className="sa-metric-info">
                <span className="sa-metric-label">Unconfigured</span>
                <span className="sa-metric-value" style={{ color: '#94a3b8' }}>
                  {loading ? '--' : metrics.unconfigured}
                </span>
              </div>
            </div>
          </div>

          {/* Settings Data Table Card */}
          <div className="sa-table-card">
            <div className="sa-table-toolbar">
              <div className="sa-table-heading">
                <span>Configured Businesses</span>
                <span className="sa-stat-pill">
                  {loading ? 'Loading...' : `${metrics.total} Businesses`}
                </span>
              </div>
              <div className="sa-table-actions">
                <div className="sa-search-input-box">
                  <span className="sa-search-icon">
                    <FaMagnifyingGlass />
                  </span>
                  <input
                    type="text"
                    className="sa-search-input"
                    placeholder="Search by business name, ID, email..."
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                  />
                </div>

                <select
                  className="sa-filter-select"
                  value={statusFilter}
                  onChange={(e) => setStatusFilter(e.target.value)}
                >
                  <option value="all">All Statuses</option>
                  <option value="Connected">Connected Only</option>
                  <option value="Pending OAuth">Pending OAuth</option>
                  <option value="Unconfigured">Unconfigured</option>
                </select>

                <button
                  type="button"
                  className="sa-btn-logout sa-btn-refresh"
                  onClick={() => loadAllSettings()}
                  disabled={refreshing}
                >
                  <FaArrowsRotate className={refreshing ? 'sa-spin' : ''} />
                  <span>Refresh</span>
                </button>
              </div>
            </div>

            <div className="sa-table-responsive">
              <table className="sa-table">
                <thead>
                  <tr>
                    <th>Business ID</th>
                    <th>Company / Business Name</th>
                    <th>Sender Gmail Address</th>
                    <th>Google Client ID</th>
                    <th>Secret Status</th>
                    <th style={{ textAlign: 'center' }}>OAuth Status</th>
                    <th>Last Verified</th>
                    <th style={{ textAlign: 'center' }}>Action</th>
                  </tr>
                </thead>
                <tbody>
                  {loading ? (
                    <tr>
                      <td colSpan={8} className="sa-empty-state">
                        <span className="sa-spinner" />
                        <p style={{ marginTop: 12 }}>Loading business email configurations...</p>
                      </td>
                    </tr>
                  ) : filteredSettings.length === 0 ? (
                    <tr>
                      <td colSpan={8} className="sa-empty-state">
                        <FaRegFolderOpen style={{ fontSize: 26, color: '#64748b', marginBottom: 8 }} />
                        <p style={{ color: '#94a3b8' }}>
                          No matching business email configurations found.
                        </p>
                      </td>
                    </tr>
                  ) : (
                    filteredSettings.map((item) => {
                      const lastVerified = item.last_tested_at
                        ? new Date(item.last_tested_at).toLocaleDateString(undefined, {
                            month: 'short',
                            day: 'numeric',
                            hour: '2-digit',
                            minute: '2-digit',
                          })
                        : 'Never';

                      const shortClientId =
                        item.client_id && item.client_id.length > 22
                          ? `${item.client_id.substring(0, 18)}...`
                          : item.client_id;

                      return (
                        <tr key={item.business_id}>
                          <td>
                            <span
                              className="sa-stat-pill"
                              style={{ fontWeight: 700, color: '#f8fafc' }}
                            >
                              {item.business_id}
                            </span>
                          </td>
                          <td>
                            <div style={{ display: 'flex', flexDirection: 'column' }}>
                              <span
                                style={{
                                  fontWeight: 600,
                                  color: 'var(--sa-text-main)',
                                  fontSize: 13.5,
                                }}
                              >
                                {item.business_name}
                              </span>
                              <span style={{ fontSize: 11.5, color: 'var(--sa-text-muted)' }}>
                                Owner: {item.owner_name || 'Admin'}
                              </span>
                            </div>
                          </td>
                          <td>
                            {item.sender_email ? (
                              <span style={{ color: '#f8fafc', fontWeight: 500 }}>
                                <FaRegEnvelope style={{ marginRight: 6, color: '#818cf8' }} />
                                {item.sender_email}
                              </span>
                            ) : (
                              <span style={{ color: '#64748b', fontStyle: 'italic' }}>
                                Not configured
                              </span>
                            )}
                          </td>
                          <td>
                            {shortClientId ? (
                              <span
                                style={{
                                  fontFamily: 'var(--sa-font-mono)',
                                  fontSize: 11,
                                  color: '#cbd5e1',
                                }}
                                title={item.client_id}
                              >
                                {shortClientId}
                              </span>
                            ) : (
                              <span style={{ color: '#64748b' }}>--</span>
                            )}
                          </td>
                          <td>
                            {item.client_secret_configured ? (
                              <span style={{ color: '#34d399', fontSize: 11.5, fontWeight: 600 }}>
                                <FaLock style={{ marginRight: 4 }} /> Encrypted
                              </span>
                            ) : (
                              <span style={{ color: '#94a3b8', fontSize: 11.5 }}>Not set</span>
                            )}
                          </td>
                          <td style={{ textAlign: 'center' }}>
                            {item.is_connected ? (
                              <span
                                className="sa-badge-pill sa-badge-active"
                                title="Connected and authorized via Google OAuth"
                              >
                                <FaCircleCheck /> Connected
                              </span>
                            ) : item.client_id_configured ? (
                              <span
                                className="sa-badge-pill sa-badge-pending"
                                title="Client ID saved; OAuth authorization pending"
                              >
                                <FaTriangleExclamation /> Pending OAuth
                              </span>
                            ) : (
                              <span
                                className="sa-badge-pill sa-badge-inactive"
                                title="No Gmail or OAuth credentials configured yet"
                              >
                                <FaCircleXmark /> Unconfigured
                              </span>
                            )}
                          </td>
                          <td>
                            <span style={{ fontSize: 12, color: 'var(--sa-text-muted)' }}>
                              {lastVerified}
                            </span>
                          </td>
                          <td style={{ textAlign: 'center' }}>
                            <button
                              type="button"
                              className="sa-btn-edit-action"
                              onClick={() => openEditView(item.business_id)}
                            >
                              <FaPenToSquare />
                              <span>Edit</span>
                            </button>
                          </td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      ) : (
        /* VIEW 2: EDIT FORM VIEW */
        <div className="sa-form-card">
          <div className="sa-form-header-box">
            <div className="sa-form-header-title">
              <div className="sa-modal-icon">
                <FaEnvelopeCircleCheck />
              </div>
              <div>
                <h2>Edit Email Settings — {selectedBizName}</h2>
                <p>
                  Configure Google OAuth 2.0 to deliver PDF reports for Business ID{' '}
                  {currentBusinessId}
                </p>
              </div>
            </div>
            <button type="button" className="sa-btn-back" onClick={openListView}>
              <FaArrowLeft />
              <span>Back to Settings</span>
            </button>
          </div>

          {/* Connection Status Banner */}
          <div className="sa-oauth-status-banner">
            <div className="sa-oauth-status-left">
              <span className="sa-status-indicator-label">Gmail OAuth Status:</span>
              {singleConfig?.is_connected ? (
                <span className="sa-badge-pill sa-badge-active">
                  <FaCircleCheck /> Connected — Ready to Send
                </span>
              ) : (
                <span className="sa-badge-pill sa-badge-inactive">
                  <FaCircleXmark /> Not Connected
                </span>
              )}
            </div>
            <div style={{ fontSize: 11.5, color: '#94a3b8' }}>
              {singleConfig?.last_tested_at
                ? `Last verified: ${new Date(singleConfig.last_tested_at).toLocaleString()}`
                : 'Last verified: Never'}
            </div>
          </div>

          <form onSubmit={handleSaveCredentials}>
            <div className="sa-form-group">
              <label className="sa-form-label" htmlFor="sa-edit-biz-select">
                Target Business / Company
              </label>
              <div className="sa-input-container">
                <span className="sa-input-icon">
                  <FaStore />
                </span>
                <select
                  id="sa-edit-biz-select"
                  className="sa-form-control"
                  value={currentBusinessId}
                  onChange={(e) => {
                    if (e.target.value) openEditView(e.target.value);
                  }}
                  required
                >
                  <option value="">-- Select a business --</option>
                  {allSettings.map((b) => (
                    <option key={b.business_id} value={b.business_id}>
                      {b.business_name} (ID: {b.business_id})
                    </option>
                  ))}
                </select>
              </div>
              {selectedBusinessMeta ? (
                <span className="sa-form-hint">
                  Owner: {selectedBusinessMeta.owner_name || 'Admin'} &bull; Contact:{' '}
                  {selectedBusinessMeta.business_contact_email || 'N/A'}
                </span>
              ) : null}
            </div>

            <div className="sa-form-group">
              <label className="sa-form-label" htmlFor="sa-sender-email">
                Sender Gmail Address
              </label>
              <div className="sa-input-container">
                <span className="sa-input-icon">
                  <FaRegEnvelope />
                </span>
                <input
                  type="email"
                  id="sa-sender-email"
                  className="sa-form-control"
                  placeholder="e.g. restaurant.reports@gmail.com"
                  value={senderEmail}
                  onChange={(e) => setSenderEmail(e.target.value)}
                  required
                />
              </div>
              <span className="sa-form-hint">
                The authenticated Google account used to dispatch outgoing PDF reports.
              </span>
            </div>

            <div className="sa-form-group">
              <label className="sa-form-label" htmlFor="sa-client-id">
                Google Client ID
              </label>
              <div className="sa-input-container">
                <span className="sa-input-icon">
                  <FaIdCard />
                </span>
                <input
                  type="text"
                  id="sa-client-id"
                  className="sa-form-control"
                  placeholder="e.g. 1234567890-xxx.apps.googleusercontent.com"
                  value={clientId}
                  onChange={(e) => setClientId(e.target.value)}
                  required
                />
              </div>
            </div>

            <div className="sa-form-group">
              <label className="sa-form-label" htmlFor="sa-client-secret">
                Google Client Secret
              </label>
              <div className="sa-input-container">
                <span className="sa-input-icon">
                  <FaKey />
                </span>
                <input
                  type="password"
                  id="sa-client-secret"
                  className="sa-form-control"
                  placeholder={
                    singleConfig?.client_secret_configured
                      ? '•••••••••••••••• (Encrypted on server)'
                      : 'Enter Google Client Secret'
                  }
                  value={clientSecret}
                  onChange={(e) => setClientSecret(e.target.value)}
                />
              </div>
              <span className="sa-form-hint" style={{ color: '#94a3b8' }}>
                {singleConfig?.client_secret_configured ? (
                  <>
                    <span style={{ color: '#34d399' }}>
                      <FaLock style={{ marginRight: 4 }} />
                      Client Secret is configured and encrypted.
                    </span>{' '}
                    Leave blank to keep existing.
                  </>
                ) : (
                  'Encrypted with AES-256-GCM on server. Never exposed in API responses.'
                )}
              </span>
            </div>

            <div className="sa-form-group">
              <label className="sa-form-label">
                Authorized Redirect URI (Add this to Google Cloud Console)
              </label>
              <div className="sa-copy-input-box">
                <input
                  type="text"
                  className="sa-form-control sa-copy-input"
                  readOnly
                  value={redirectUri}
                />
                <button
                  type="button"
                  className="sa-btn-copy"
                  title="Copy to clipboard"
                  onClick={handleCopyUri}
                >
                  <FaRegCopy />
                  <span>{copiedUri ? 'Copied!' : 'Copy'}</span>
                </button>
              </div>
              <span className="sa-form-hint">
                In Google Cloud Console -&gt; Credentials -&gt; OAuth 2.0 Client IDs, add this exact
                URI to <strong>Authorized redirect URIs</strong>.
              </span>
            </div>

            <div className="sa-form-actions-row">
              <div className="sa-footer-left">
                <button
                  type="button"
                  className="sa-btn-google-oauth"
                  title="Authorize Gmail sending via Google OAuth 2.0"
                  onClick={handleConnectGmail}
                >
                  <FaGoogle />
                  <span>Connect Gmail</span>
                </button>

                <button
                  type="button"
                  className="sa-btn-test-action"
                  disabled={!singleConfig?.is_connected}
                  title="Send a verification email"
                  onClick={() => {
                    setTestRecipientInput(senderEmail || '');
                    setTestModalOpen(true);
                  }}
                >
                  <FaPaperPlane />
                  <span>Test Email</span>
                </button>
              </div>

              <div className="sa-footer-right">
                <button
                  type="button"
                  className="sa-btn-logout"
                  style={{ color: '#cbd5e1', borderColor: '#334155', background: '#1e293b' }}
                  onClick={openListView}
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="sa-btn-primary"
                  style={{ width: 'auto', marginTop: 0, padding: '9px 22px' }}
                  disabled={saving}
                >
                  {saving ? (
                    <>
                      <span
                        className="sa-spinner"
                        style={{ width: 13, height: 13, borderWidth: 1.5 }}
                      />{' '}
                      <span>Saving...</span>
                    </>
                  ) : (
                    <>
                      <FaFloppyDisk />
                      <span>Save Credentials</span>
                    </>
                  )}
                </button>
              </div>
            </div>
          </form>
        </div>
      )}

      {/* Test Email Recipient Modal */}
      {testModalOpen ? (
        <div
          className="sa-modal-overlay"
          onClick={(e) => {
            if (e.target === e.currentTarget && !sendingTest) setTestModalOpen(false);
          }}
        >
          <div className="sa-modal-card" style={{ maxWidth: 440 }}>
            <div className="sa-modal-header">
              <div className="sa-modal-title-box">
                <div className="sa-modal-icon">
                  <FaPaperPlane />
                </div>
                <div>
                  <div className="sa-modal-title">Send Verification Email</div>
                  <div className="sa-modal-subtitle">
                    Verify Gmail OAuth connectivity for Business {currentBusinessId}
                  </div>
                </div>
              </div>
              <button
                type="button"
                className="sa-modal-close-btn"
                onClick={() => !sendingTest && setTestModalOpen(false)}
              >
                &times;
              </button>
            </div>
            <form onSubmit={handleSendTestEmail}>
              <div className="sa-modal-body">
                <div className="sa-form-group" style={{ marginBottom: 0 }}>
                  <label className="sa-form-label" htmlFor="sa-test-recipient">
                    Recipient Email Address
                  </label>
                  <div className="sa-input-container">
                    <span className="sa-input-icon">
                      <FaRegEnvelope />
                    </span>
                    <input
                      id="sa-test-recipient"
                      type="email"
                      className="sa-form-control"
                      placeholder="recipient@example.com"
                      value={testRecipientInput}
                      onChange={(e) => setTestRecipientInput(e.target.value)}
                      required
                      autoFocus
                    />
                  </div>
                </div>
              </div>
              <div className="sa-modal-footer">
                <div className="sa-footer-right" style={{ marginLeft: 'auto' }}>
                  <button
                    type="button"
                    className="sa-btn-cancel-modal"
                    disabled={sendingTest}
                    onClick={() => setTestModalOpen(false)}
                  >
                    Cancel
                  </button>
                  <button
                    type="submit"
                    className="sa-btn-save-modules"
                    disabled={sendingTest || !testRecipientInput.trim()}
                  >
                    {sendingTest ? (
                      <>
                        <span
                          className="sa-spinner"
                          style={{ width: 12, height: 12, borderWidth: 1.5 }}
                        />{' '}
                        Sending...
                      </>
                    ) : (
                      <>
                        <FaPaperPlane /> Send Test Email
                      </>
                    )}
                  </button>
                </div>
              </div>
            </form>
          </div>
        </div>
      ) : null}
    </>
  );
}
