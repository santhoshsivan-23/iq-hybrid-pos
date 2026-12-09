import React, { useState, useEffect, useCallback } from 'react';
import { FiList, FiMapPin } from 'react-icons/fi';
import './AdminPortal.css';
import './AdminShared.css';
import AdminSidebar from './AdminSidebar';
import AdminLogin from './AdminLogin';
import { AdminFeedbackProvider } from './adminUi';
import {
  AdminApi,
  AdminLocation,
  AdminSession,
  readUrlBusinessId,
  setAdminUnauthorizedHandler,
  useAdminLocation,
} from './adminApi';
import {
  ADMIN_ROUTE_META,
  SINGLE_ONLY_ADMIN_KEYS,
  buildAdminUrl,
  resolveAdminRouteKey,
} from './adminRoutes';

import DashboardPage from './pages/DashboardPage';
import SalesPage from './pages/SalesPage';
import ReportsPage from './pages/ReportsPage';
import ViewReportsPage from './pages/ViewReportsPage';
import AnalyticsPage from './pages/AnalyticsPage';
import BusinessDetailsPage from './pages/BusinessDetailsPage';
import LocationsPage from './pages/LocationsPage';
import BusinessSettingsPage from './pages/BusinessSettingsPage';
import CustomerSettingsPage from './pages/CustomerSettingsPage';
import TablesPage from './pages/TablesPage';
import SmartOrderingQrPage from './pages/SmartOrderingQrPage';
import SmartOrderingBannersPage from './pages/SmartOrderingBannersPage';
import SmartOrderingConfigPage from './pages/SmartOrderingConfigPage';
import CustomersPage from './pages/CustomersPage';
import CustomerCreditsPage from './pages/CustomerCreditsPage';
import CouponsPage from './pages/CouponsPage';
import CategoriesPage from './pages/CategoriesPage';
import ProductsPage from './pages/ProductsPage';
import ModifiersPage from './pages/ModifiersPage';
import ModifierSetsPage from './pages/ModifierSetsPage';
import PrintersPage from './pages/PrintersPage';
import PrinterGroupsPage from './pages/PrinterGroupsPage';
import TerminalsPage from './pages/TerminalsPage';
import SalesCommissionPage from './pages/SalesCommissionPage';
import CommissionGroupsPage from './pages/CommissionGroupsPage';
import UsersPage from './pages/UsersPage';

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

  // Load business company name and branch locations when signed in
  useEffect(() => {
    const biz = businessId || user?.business_id;
    if (!biz || !user) return;
    let cancelled = false;
    AdminLocation.load(true);
    AdminApi.get(`/api/account/modules?business_id=${encodeURIComponent(biz)}`, {
      skipLocationHeader: true,
    })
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

  // Keep AdminLocation single-location restriction synced to active page
  const isSingleOnlyRoute = SINGLE_ONLY_ADMIN_KEYS.has(activeKey);
  useEffect(() => {
    AdminLocation.setSingleOnly(isSingleOnlyRoute);
  }, [isSingleOnlyRoute]);

  const { locations: adminLocations, selected: selectedLocationVal } = useAdminLocation();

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
      (routeKey, extraParams = null) => {
        const targetBiz = businessId || user?.business_id || '';
        const targetUrl = buildAdminUrl(routeKey, targetBiz, extraParams);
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
    AdminLocation.reset();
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

  const renderPage = () => {
    switch (activeKey) {
      case 'dashboard':
        return (
          <DashboardPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'sales':
        return <SalesPage user={user} businessId={effectiveBizId} />;
      case 'reports':
        return (
          <ReportsPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'view-reports':
        return (
          <ViewReportsPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'analytics':
        return <AnalyticsPage user={user} businessId={effectiveBizId} />;
      case 'business-details':
        return <BusinessDetailsPage user={user} businessId={effectiveBizId} />;
      case 'locations':
        return <LocationsPage user={user} businessId={effectiveBizId} />;
      case 'business-settings':
      case 'payments':
        return <BusinessSettingsPage user={user} businessId={effectiveBizId} onNavigate={navigateAdmin} />;
      case 'customer-settings':
        return (
          <CustomerSettingsPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'tables':
        return <TablesPage user={user} businessId={effectiveBizId} />;
      case 'smart-ordering-qr':
        return <SmartOrderingQrPage user={user} businessId={effectiveBizId} />;
      case 'smart-ordering-banners':
        return <SmartOrderingBannersPage user={user} businessId={effectiveBizId} />;
      case 'smart-ordering-config':
        return <SmartOrderingConfigPage user={user} businessId={effectiveBizId} />;
      case 'customers':
        return (
          <CustomersPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'customer-credits':
        return (
          <CustomerCreditsPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'coupons':
        return <CouponsPage user={user} businessId={effectiveBizId} />;
      case 'categories':
        return <CategoriesPage user={user} businessId={effectiveBizId} />;
      case 'products':
        return <ProductsPage user={user} businessId={effectiveBizId} />;
      case 'modifiers':
        return <ModifiersPage user={user} businessId={effectiveBizId} />;
      case 'modifier-sets':
        return <ModifierSetsPage user={user} businessId={effectiveBizId} />;
      case 'printers':
        return <PrintersPage user={user} businessId={effectiveBizId} />;
      case 'printer-groups':
        return <PrinterGroupsPage user={user} businessId={effectiveBizId} />;
      case 'terminals':
        return <TerminalsPage user={user} businessId={effectiveBizId} />;
      case 'sales-commission':
        return (
          <SalesCommissionPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
      case 'commission-groups':
        return <CommissionGroupsPage user={user} businessId={effectiveBizId} />;
      case 'users':
        return <UsersPage user={user} businessId={effectiveBizId} />;
      default:
        return (
          <DashboardPage
            user={user}
            businessId={effectiveBizId}
            onNavigate={navigateAdmin}
          />
        );
    }
  };

  return (
        <AdminFeedbackProvider>
          <div className="admin-portal-root">
            <div className="admin-shell">
              <AdminSidebar
                activeKey={activeKey === 'view-reports' ? 'reports' : activeKey}
                businessId={effectiveBizId}
                businessName={businessName}
                user={user}
                collapsed={sidebarCollapsed}
                mobileOpen={mobileSidebarOpen}
                onToggleCollapse={handleToggleSidebar}
                onCloseMobile={() => setMobileSidebarOpen(false)}
                onNavigate={navigateAdmin}
                onLogout={handleLogout}
              />

                  <main
                    className={`admin-main ${sidebarCollapsed ? 'sidebar-collapsed' : ''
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
                          <FiList />
                        </button>
                        <span className="admin-topbar-title">{routeMeta.title}</span>
                      </div>

                            <div className="admin-topbar-right">
                              {activeKey !== 'locations' ? (
                                <div className="admin-loc-switcher" id="portal-location-wrap">
                                  <span className="admin-loc-switcher-icon" aria-hidden="true">
                                    <FiMapPin />
                                  </span>
                                  <span className="admin-loc-switcher-lbl">
                                    {isSingleOnlyRoute ? 'Location' : 'Branch View'}
                                  </span>
                                  <select
                                    id="portal-location-select"
                                    className="admin-loc-switcher-select"
                                    aria-label="Select Business Location"
                                    value={selectedLocationVal || ''}
                                    onChange={(e) => AdminLocation.setSelected(e.target.value)}
                                  >
                                    {!isSingleOnlyRoute && adminLocations.length > 1 ? (
                                      <option value="all">
                                        All Locations ({adminLocations.length})
                                      </option>
                                    ) : null}
                                    {adminLocations.length === 0 ? (
                                      <option value="">Main Location</option>
                                    ) : (
                                      adminLocations.map((l) => {
                                        let label = `${l.name}${l.location_code ? ` (${l.location_code})` : ''}`;
                                        if (l.is_default) label += ' ★';
                                        if (l.status !== 'Active') label += ' [Inactive]';
                                        return (
                                          <option key={l.id} value={String(l.id)}>
                                            {label}
                                          </option>
                                        );
                                      })
                                    )}
                                  </select>
                                </div>
                              ) : null}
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

                  <section className="admin-content">{renderPage()}</section>
              </main>
            </div>
          </div>
    </AdminFeedbackProvider>
  );
}
