import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  FaArrowRightFromBracket,
  FaBars,
  FaChevronDown,
  FaCircleCheck,
  FaEnvelopeCircleCheck,
  FaShieldHalved,
  FaSliders,
  FaStore,
  FaTriangleExclamation,
} from 'react-icons/fa6';
import './SuperAdmin.css';
import {
  SuperAdminSession,
  setSuperAdminUnauthorizedHandler,
} from './superAdminApi';
import {
  SUPER_ADMIN_PAGE_TITLES,
  buildSuperAdminUrl,
  resolveSuperAdminRouteKey,
} from './superAdminRoutes';
import SuperAdminLogin from './SuperAdminLogin';
import SuperAdminRegister from './SuperAdminRegister';
import SuperAdminDashboardPage from './SuperAdminDashboardPage';
import SuperAdminEmailSettingsPage from './SuperAdminEmailSettingsPage';

export default function SuperAdminApp() {
  const [admin, setAdmin] = useState(() => {
    if (!SuperAdminSession.isAuthenticated()) return null;
    return SuperAdminSession.getAdmin() || { username: 'Super Admin' };
  });

  const [routeKey, setRouteKey] = useState(() =>
    resolveSuperAdminRouteKey(
      typeof window !== 'undefined' ? window.location.pathname : '',
      SuperAdminSession.isAuthenticated()
    )
  );

  const [settingsGroupOpen, setSettingsGroupOpen] = useState(true);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  // Toast stack
  const [toasts, setToasts] = useState([]);
  const toastIdRef = useRef(1);

  const showToast = useCallback((message, type = 'success') => {
    const id = toastIdRef.current++;
    setToasts((prev) => [...prev, { id, message, type }]);
    setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 4000);
  }, []);

  // Promise-based confirmation dialog
  const [confirmState, setConfirmState] = useState(null);
  const confirmAction = useCallback((options) => {
    return new Promise((resolve) => {
      setConfirmState({
        title: options.title || 'Confirm Action',
        message: options.message || 'Are you sure?',
        confirmLabel: options.confirmLabel || 'Confirm',
        danger: Boolean(options.danger),
        resolve,
      });
    });
  }, []);

  const settleConfirm = (result) => {
    if (confirmState?.resolve) {
      confirmState.resolve(result);
    }
    setConfirmState(null);
  };

  const navigateSuperAdmin = useCallback((nextKey, { replace = false, hash = '' } = {}) => {
    setRouteKey(nextKey);
    setMobileMenuOpen(false);
    try {
      const targetUrl = buildSuperAdminUrl(nextKey, hash);
      if (replace) {
        window.history.replaceState(null, '', targetUrl);
      } else {
        window.history.pushState(null, '', targetUrl);
      }
    } catch {
      // ignore
    }
  }, []);

  // Global 401/403 handler for authenticated API calls
  useEffect(() => {
    setSuperAdminUnauthorizedHandler(() => {
      setAdmin(null);
      navigateSuperAdmin('login', { replace: true });
    });
    return () => setSuperAdminUnauthorizedHandler(null);
  }, [navigateSuperAdmin]);

  // Browser back/forward navigation sync
  useEffect(() => {
    const onPopState = () => {
      const authed = SuperAdminSession.isAuthenticated();
      setRouteKey(resolveSuperAdminRouteKey(window.location.pathname, authed));
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  const isAuthenticated = Boolean(admin && SuperAdminSession.isAuthenticated());
  const effectiveRoute = isAuthenticated
    ? routeKey === 'login' || routeKey === 'register'
      ? 'dashboard'
      : routeKey
    : routeKey === 'register'
      ? 'register'
      : 'login';

  // Keep page title aligned with active view
  useEffect(() => {
    const title = SUPER_ADMIN_PAGE_TITLES[effectiveRoute] || 'IQ POS Super Admin';
    document.title = title;
  }, [effectiveRoute]);

  // Keep URL synced when authenticated user visits /login or /register
  useEffect(() => {
    if (isAuthenticated && (routeKey === 'login' || routeKey === 'register')) {
      try {
        window.history.replaceState(null, '', buildSuperAdminUrl('dashboard'));
      } catch {
        // ignore
      }
    }
  }, [isAuthenticated, routeKey]);

  const handleLogout = async () => {
    const ok = await confirmAction({
      title: 'Log Out?',
      message: 'Are you sure you want to log out of the Super Admin portal?',
      confirmLabel: 'Logout',
      danger: true,
    });
    if (!ok) return;
    SuperAdminSession.clearSession();
    setAdmin(null);
    navigateSuperAdmin('login', { replace: true });
  };

  if (!isAuthenticated) {
    return (
      <div className="sa-portal-root">
        {effectiveRoute === 'register' ? (
          <SuperAdminRegister onNavigate={(next) => navigateSuperAdmin(next)} />
        ) : (
          <SuperAdminLogin
            onNavigate={(next) => navigateSuperAdmin(next)}
            onSuccess={(loggedInAdmin) => {
              setAdmin(loggedInAdmin || { username: 'Super Admin' });
              navigateSuperAdmin('dashboard', { replace: true });
            }}
          />
        )}
      </div>
    );
  }

  const displayUsername = admin?.username || 'Super Admin';
  const avatarText = displayUsername.substring(0, 2).toUpperCase();

  return (
    <div className="sa-portal-root">
      <div className="sa-layout">
        <div
          className={`sa-sidebar-backdrop ${mobileMenuOpen ? 'open' : ''}`}
          onClick={() => setMobileMenuOpen(false)}
        />

        {/* Super Admin Sidebar */}
        <aside className={`sa-sidebar ${mobileMenuOpen ? 'open' : ''}`}>
          <div className="sa-sidebar-brand">
            <div className="sa-brand-icon">
              <FaShieldHalved />
            </div>
            <div>
              <div className="sa-brand-title">IQ POS</div>
              <div className="sa-brand-badge">Super Admin</div>
            </div>
            <button
              type="button"
              className="sa-sidebar-close-btn"
              aria-label="Close navigation menu"
              onClick={() => setMobileMenuOpen(false)}
            >
              &times;
            </button>
          </div>

          <nav className="sa-nav" aria-label="Super Admin Navigation">
            <div className="sa-nav-section-title">Business Management</div>
            <a
              href={buildSuperAdminUrl('dashboard')}
              className={`sa-nav-link ${effectiveRoute === 'dashboard' ? 'active' : ''}`}
              onClick={(e) => {
                e.preventDefault();
                navigateSuperAdmin('dashboard');
              }}
            >
              <FaStore />
              <span>Platform Business Directory</span>
            </a>

            <div className="sa-nav-section-title">Business Configuration</div>
            <div className={`sa-nav-group ${settingsGroupOpen ? 'open' : ''}`}>
              <div
                className="sa-nav-group-header"
                role="button"
                tabIndex={0}
                onClick={() => setSettingsGroupOpen((prev) => !prev)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    setSettingsGroupOpen((prev) => !prev);
                  }
                }}
              >
                <FaSliders />
                <span>Business Settings</span>
                <FaChevronDown className="sa-group-chevron" />
              </div>

              {settingsGroupOpen ? (
                <div className="sa-nav-subitems">
                  <a
                    href={buildSuperAdminUrl('email-settings')}
                    className={`sa-nav-sublink ${effectiveRoute === 'email-settings' ? 'active' : ''}`}
                    onClick={(e) => {
                      e.preventDefault();
                      navigateSuperAdmin('email-settings');
                    }}
                  >
                    <FaEnvelopeCircleCheck />
                    <span>Business Email Settings</span>
                  </a>
                </div>
              ) : null}
            </div>
          </nav>

          <div className="sa-sidebar-footer">
            <div className="sa-user-tag">
              <div className="sa-user-avatar">{avatarText}</div>
              <span>{displayUsername}</span>
            </div>
            <button
              type="button"
              className="sa-btn-logout"
              title="Sign out from Super Admin portal"
              onClick={handleLogout}
            >
              <FaArrowRightFromBracket />
              <span>Logout</span>
            </button>
          </div>
        </aside>

        {/* Main Content Area */}
        <div className="sa-main-area">
          <div className="sa-mobile-topbar">
            <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
              <button
                type="button"
                className="sa-mobile-menu-btn"
                aria-label="Open navigation menu"
                onClick={() => setMobileMenuOpen(true)}
              >
                <FaBars />
              </button>
              <span style={{ fontWeight: 700, fontSize: 15 }}>IQ POS Super Admin</span>
            </div>
            <span className="sa-brand-badge">{displayUsername}</span>
          </div>

          <main className="sa-main-content">
            {effectiveRoute === 'email-settings' ? (
              <SuperAdminEmailSettingsPage onNavigate={navigateSuperAdmin} />
            ) : (
              <SuperAdminDashboardPage
                showToast={showToast}
                confirmAction={confirmAction}
              />
            )}
          </main>
        </div>
      </div>

      {/* Confirmation Modal */}
      {confirmState ? (
        <div
          className="sa-modal-overlay"
          onClick={(e) => {
            if (e.target === e.currentTarget) settleConfirm(false);
          }}
        >
          <div className="sa-modal-card" style={{ maxWidth: 420 }}>
            <div className="sa-modal-header">
              <div className="sa-modal-title-box">
                <div className="sa-modal-icon">
                  <FaTriangleExclamation />
                </div>
                <div>
                  <div className="sa-modal-title">{confirmState.title}</div>
                </div>
              </div>
              <button
                type="button"
                className="sa-modal-close-btn"
                onClick={() => settleConfirm(false)}
              >
                &times;
              </button>
            </div>
            <div className="sa-modal-body">
              <p style={{ margin: 0, color: '#cbd5e1', fontSize: 13.5 }}>
                {confirmState.message}
              </p>
            </div>
            <div className="sa-modal-footer">
              <div className="sa-footer-right" style={{ marginLeft: 'auto' }}>
                <button
                  type="button"
                  className="sa-btn-cancel-modal"
                  onClick={() => settleConfirm(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className={
                    confirmState.danger ? 'sa-btn-logout' : 'sa-btn-save-modules'
                  }
                  onClick={() => settleConfirm(true)}
                >
                  {confirmState.confirmLabel}
                </button>
              </div>
            </div>
          </div>
        </div>
      ) : null}

      {/* Toast Stack */}
      {toasts.length > 0 ? (
        <div className="sa-toast-stack">
          {toasts.map((t) => (
            <div
              key={t.id}
              className={`sa-toast ${t.type === 'error' ? 'sa-toast-error' : 'sa-toast-success'}`}
            >
              {t.type === 'error' ? <FaTriangleExclamation /> : <FaCircleCheck />}
              <span>{t.message}</span>
            </div>
          ))}
        </div>
      ) : null}
    </div>
  );
}
