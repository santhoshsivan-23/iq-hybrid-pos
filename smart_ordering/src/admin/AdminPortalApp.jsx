import React, { useState, useEffect, useCallback } from 'react';
import './AdminPortal.css';
import AdminSidebar from './AdminSidebar';
import AdminLogin from './AdminLogin';
import {
  AdminApi,
  AdminSession,
  readUrlBusinessId,
  setAdminUnauthorizedHandler,
} from './adminApi';
import {
  ADMIN_ROUTE_META,
  buildAdminUrl,
  resolveAdminRouteKey,
} from './adminRoutes';

export default function AdminPortalApp() {
  const [businessId, setBusinessId] = useState(() => {
    const urlBiz = readUrlBusinessId();
    if (urlBiz) return urlBiz;
    const u = AdminSession.user();
    return u?.business_id ? String(u.business_id).trim() : '';
  });

  const [user, setUser] = useState(() => {
    const session = AdminSession.read();
    if (session?.token && session?.user?.role === 'Admin') {
      return session.user;
    }
    return null;
  });

  const [businessName, setBusinessName] = useState(() => user?.company_name || '');
  const [activeKey, setActiveKey] = useState(() =>
    resolveAdminRouteKey(
      typeof window !== 'undefined' ? window.location.pathname : ''
    )
  );

  const [sidebarCollapsed, setSidebarCollapsed] = useState(() => {
    try {
      return (
        typeof window !== 'undefined' &&
        window.innerWidth > 860 &&
        localStorage.getItem('pos_sidebar_collapsed') === '1'
      );
    } catch {
      return false;
    }
  });
  const [mobileSidebarOpen, setMobileSidebarOpen] = useState(false);

  // Handle 401 session expiry globally
  useEffect(() => {
    setAdminUnauthorizedHandler(() => {
      setUser(null);
    });
    return () => setAdminUnauthorizedHandler(null);
  }, []);

  // Load business company name if business_id is present
  useEffect(() => {
    const biz = businessId || user?.business_id;
    if (!biz) return;
    let cancelled = false;
    AdminApi.get(`/api/account/modules?business_id=${encodeURIComponent(biz)}`)
      .then((res) => {
        if (!cancelled && res?.business?.company_name) {
          setBusinessName(res.business.company_name);
        }
      })
      .catch(() => {
        // fallback silently to user.company_name
      });
    return () => {
      cancelled = true;
    };
  }, [businessId, user]);

  // Browser back/forward navigation sync
  useEffect(() => {
    const onPopState = () => {
      setActiveKey(resolveAdminRouteKey(window.location.pathname));
      const urlBiz = readUrlBusinessId();
      if (urlBiz) setBusinessId(urlBiz);
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  const navigateAdmin = useCallback(
    (routeKey) => {
      const targetBiz = businessId || user?.business_id || '';
      const targetUrl = buildAdminUrl(routeKey, targetBiz);
      setActiveKey(routeKey);
      try {
        window.history.pushState(null, '', targetUrl);
      } catch {
        // ignore
      }
    },
    [businessId, user]
  );

  const handleToggleSidebar = () => {
    if (typeof window !== 'undefined' && window.innerWidth <= 860) {
      setMobileSidebarOpen((prev) => !prev);
    } else {
      setSidebarCollapsed((prev) => {
        const next = !prev;
        try {
          localStorage.setItem('pos_sidebar_collapsed', next ? '1' : '0');
        } catch {
          // ignore
        }
        return next;
      });
    }
  };

  const handleLogout = () => {
    AdminSession.clear();
    setUser(null);
    setMobileSidebarOpen(false);
  };

  if (!user) {
    return (
      <div className="admin-portal-root">
        <AdminLogin
          businessId={businessId}
          businessName={businessName}
          onSuccess={(loggedInUser) => {
            setUser(loggedInUser);
            if (!businessId && loggedInUser.business_id) {
              setBusinessId(String(loggedInUser.business_id).trim());
            }
            if (loggedInUser.company_name) {
              setBusinessName(loggedInUser.company_name);
            }
          }}
        />
      </div>
    );
  }

  const routeMeta = ADMIN_ROUTE_META[activeKey] || ADMIN_ROUTE_META.dashboard;
  const effectiveBizId = businessId || user.business_id || '';

  return (
    <div className="admin-portal-root">
      <div className="admin-shell">
        <AdminSidebar
          activeKey={activeKey}
          businessId={effectiveBizId}
          businessName={businessName}
          user={user}
          collapsed={sidebarCollapsed}
          mobileOpen={mobileSidebarOpen}
          onCloseMobile={() => setMobileSidebarOpen(false)}
          onNavigate={navigateAdmin}
          onLogout={handleLogout}
        />

        <main
          className={`admin-main ${
            sidebarCollapsed ? 'sidebar-collapsed' : ''
          }`}
        >
          <header className="admin-topbar">
            <div className="admin-topbar-left">
              <button
                type="button"
                className="admin-sidebar-toggle"
                aria-label="Toggle Sidebar"
                title="Toggle Sidebar"
                onClick={handleToggleSidebar}
              >
                ☰
              </button>
              <span className="admin-topbar-title">{routeMeta.title}</span>
            </div>

            <div className="admin-topbar-right">
              {effectiveBizId && (
                <span className="admin-biz-pill">
                  Business {effectiveBizId}
                </span>
              )}
              <div className="admin-user-pill">
                <div className="admin-user-avatar" title="User Profile">
                  <svg
                    width="15"
                    height="15"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="2"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  >
                    <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2" />
                    <circle cx="12" cy="7" r="4" />
                  </svg>
                </div>
                <span className="admin-user-name">
                  {user.username || 'Admin'}
                </span>
              </div>
            </div>
          </header>

          <section className="admin-content">
            <div className="admin-page-head">
              <h1>{routeMeta.title}</h1>
              <p>
                Signed in as {user.username}
                {effectiveBizId ? ` · Business ${effectiveBizId}` : ''}
              </p>
            </div>

            <div className="admin-placeholder-card">
              <h3>{routeMeta.title}</h3>
              <p>
                Sidebar navigation and route shell are active for this section.
                Ready to connect the full page layout and functionality.
              </p>
              <span className="admin-route-badge">
                {routeMeta.backendRoute}
              </span>
            </div>
          </section>
        </main>
      </div>
    </div>
  );
}
