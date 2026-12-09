import React, { useState, useEffect } from 'react';
import { FiList } from 'react-icons/fi';
import './AdminSidebar.css';
import { buildAdminUrl } from './adminRoutes';

function SidebarIcon({ id }) {
  switch (id) {
    case 'dashboard':
      return (
        <svg viewBox="0 0 24 24">
          <rect x="3" y="3" width="7" height="7" rx="1" />
          <rect x="14" y="3" width="7" height="7" rx="1" />
          <rect x="3" y="14" width="7" height="7" rx="1" />
          <rect x="14" y="14" width="7" height="7" rx="1" />
        </svg>
      );
    case 'sales':
      return (
        <svg viewBox="0 0 24 24">
          <rect x="2" y="5" width="20" height="14" rx="2" />
          <path d="M2 10h20M6 15h4" />
        </svg>
      );
    case 'reports':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M6 2h9l5 5v15H6z" />
          <path d="M14 2v6h6M9 13h8M9 17h8M9 9h1" />
        </svg>
      );
    case 'analytics':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M3 3v18h18" />
          <path d="m6 15 5-5 4 3 6-7" />
        </svg>
      );
    case 'building':
      return (
        <svg viewBox="0 0 24 24">
          <rect x="4" y="2" width="16" height="20" rx="1" />
          <path d="M8 6h2m4 0h2M8 10h2m4 0h2M8 14h2m4 0h2M10 22v-4h4v4" />
        </svg>
      );
    case 'location':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M12 21s-7-5.7-7-11a7 7 0 1 1 14 0c0 5.3-7 11-7 11z" />
          <circle cx="12" cy="10" r="2.5" />
        </svg>
      );
    case 'settings':
      return (
        <svg viewBox="0 0 24 24">
          <circle cx="12" cy="12" r="3" />
          <path d="M19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1-1.7 2.9-.2-.1a1.7 1.7 0 0 0-1.8-.2 1.7 1.7 0 0 0-1 1.5v.2h-3.4v-.2a1.7 1.7 0 0 0-1-1.5 1.7 1.7 0 0 0-1.8.2l-.2.1L7 17l.1-.1a1.7 1.7 0 0 0 .3-1.9 1.7 1.7 0 0 0-1.5-1H5.7v-3.4h.2a1.7 1.7 0 0 0 1.5-1 1.7 1.7 0 0 0-.3-1.9L7 7.6l1.7-2.9.2.1a1.7 1.7 0 0 0 1.8.2 1.7 1.7 0 0 0 1-1.5v-.2h3.4v.2a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.2l.2-.1 1.7 2.9-.1.1a1.7 1.7 0 0 0-.3 1.9 1.7 1.7 0 0 0 1.5 1h.2V14h-.2a1.7 1.7 0 0 0-1.5 1z" />
        </svg>
      );
    case 'table':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M3 10h18v4H3zM6 14v7m12-7v7M8 10V4h8v6" />
        </svg>
      );
    case 'qr':
      return (
        <svg viewBox="0 0 24 24">
          <rect x="3" y="3" width="7" height="7" rx="1" />
          <rect x="14" y="3" width="7" height="7" rx="1" />
          <rect x="3" y="14" width="7" height="7" rx="1" />
          <path d="M14 14h3v3h-3zM19 14v2m-2 5h4v-3m-4 0v3" />
        </svg>
      );
    case 'banner-img':
      return (
        <svg viewBox="0 0 24 24" style={{ width: '15px', height: '15px', stroke: 'currentColor', fill: 'none', strokeWidth: 1.9, strokeLinecap: 'round', strokeLinejoin: 'round' }}>
          <rect x="3" y="4" width="18" height="16" rx="2" />
          <circle cx="8.5" cy="9.5" r="1.5" />
          <path d="m21 15-5-5L5 20" />
        </svg>
      );
    case 'sliders':
      return (
        <svg viewBox="0 0 24 24" style={{ width: '15px', height: '15px', stroke: 'currentColor', fill: 'none', strokeWidth: 1.9, strokeLinecap: 'round', strokeLinejoin: 'round' }}>
          <line x1="4" y1="6" x2="20" y2="6" />
          <line x1="4" y1="12" x2="20" y2="12" />
          <line x1="4" y1="18" x2="20" y2="18" />
          <circle cx="9" cy="6" r="2" />
          <circle cx="15" cy="12" r="2" />
          <circle cx="10" cy="18" r="2" />
        </svg>
      );
    case 'layers':
      return (
        <svg viewBox="0 0 24 24" style={{ width: '15px', height: '15px', stroke: 'currentColor', fill: 'none', strokeWidth: 1.9, strokeLinecap: 'round', strokeLinejoin: 'round' }}>
          <polygon points="12 2 2 7 12 12 22 7 12 2" />
          <polyline points="2 12 12 17 22 12" />
          <polyline points="2 17 12 22 22 17" />
        </svg>
      );
    case 'customers':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
          <circle cx="9" cy="7" r="4" />
          <path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75" />
        </svg>
      );
    case 'credits':
      return (
        <svg viewBox="0 0 24 24" style={{ width: '15px', height: '15px', stroke: 'currentColor', fill: 'none', strokeWidth: 1.9, strokeLinecap: 'round', strokeLinejoin: 'round' }}>
          <ellipse cx="12" cy="5" rx="9" ry="3" />
          <path d="M3 5v5c0 1.7 4 3 9 3s9-1.3 9-3V5M3 10v5c0 1.7 4 3 9 3s9-1.3 9-3v-5" />
          <path d="M3 15v4c0 1.7 4 3 9 3s9-1.3 9-3v-4" />
        </svg>
      );
    case 'coupon':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M3 13 13 3h8v8L11 21 3 13z" />
          <circle cx="17" cy="7" r="1" />
        </svg>
      );
    case 'percent':
      return (
        <svg viewBox="0 0 24 24">
          <line x1="19" y1="5" x2="5" y2="19" />
          <circle cx="6.5" cy="6.5" r="2.5" />
          <circle cx="17.5" cy="17.5" r="2.5" />
        </svg>
      );
    case 'folder':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M3 6a2 2 0 0 1 2-2h5l2 3h7a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" />
        </svg>
      );
    case 'box':
      return (
        <svg viewBox="0 0 24 24">
          <path d="m12 2 9 5v10l-9 5-9-5V7l9-5z" />
          <path d="m3 7 9 5 9-5M12 12v10" />
        </svg>
      );
    case 'printer':
      return (
        <svg viewBox="0 0 24 24">
          <polyline points="6 9 6 2 18 2 18 9" />
          <path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2" />
          <rect x="6" y="14" width="12" height="8" />
        </svg>
      );
    case 'printer-group':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M12 2 2 7l10 5 10-5-10-5z" />
          <path d="m2 12 10 5 10-5" />
          <path d="m2 17 10 5 10-5" />
        </svg>
      );
    case 'terminal':
      return (
        <svg viewBox="0 0 24 24">
          <rect x="2" y="3" width="20" height="14" rx="2" />
          <line x1="8" y1="21" x2="16" y2="21" />
          <line x1="12" y1="17" x2="12" y2="21" />
        </svg>
      );
    case 'users':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2" />
          <circle cx="12" cy="7" r="4" />
        </svg>
      );
    case 'logout':
      return (
        <svg viewBox="0 0 24 24">
          <path d="M10 17l5-5-5-5M15 12H3" />
          <path d="M12 3h7a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-7" />
        </svg>
      );
    default:
      return null;
  }
}

const SIDEBAR_ITEMS = [
  { key: 'dashboard', label: 'Dashboard', icon: 'dashboard', color: 'icon-green' },
  { key: 'sales', label: 'Sales', icon: 'sales', color: 'icon-green' },
  { key: 'reports', label: 'Reports', icon: 'reports', color: 'icon-purple' },
  { key: 'analytics', label: 'Analytics Dashboard', icon: 'analytics', color: 'icon-blue' },
  { key: 'business-details', label: 'Business Details', icon: 'building', color: 'icon-blue' },
  { key: 'locations', label: 'Business Locations', icon: 'location', color: 'icon-green' },
  {
    key: 'business-settings',
    label: 'Business Settings',
    icon: 'settings',
    color: 'icon-purple',
    defaultOpen: true,
    navigableParent: true,
    children: [
      { key: 'customer-settings', label: 'Customer Settings', icon: 'customers' },
    ],
  },
  { key: 'tables', label: 'Tables & QR Codes', icon: 'table', color: 'icon-green' },
  {
    key: 'smart-ordering',
    label: 'Smart Ordering',
    icon: 'qr',
    color: 'icon-purple',
    defaultOpen: true,
    children: [
      { key: 'smart-ordering-qr', label: 'Generate QR', icon: 'qr' },
      { key: 'smart-ordering-banners', label: 'Banner Image', icon: 'banner-img' },
      { key: 'smart-ordering-config', label: 'Smart Ordering', icon: 'sliders' },
    ],
  },
  {
    key: 'customers',
    label: 'Customers',
    icon: 'customers',
    color: 'icon-purple',
    defaultOpen: true,
    navigableParent: true,
    children: [
      { key: 'customer-credits', label: 'View Credits', icon: 'credits' },
    ],
  },
  { key: 'coupons', label: 'Coupon Management', icon: 'coupon', color: 'icon-orange' },
  {
    key: 'product-management',
    label: 'Product Management',
    icon: 'box',
    color: 'icon-orange',
    defaultOpen: false,
    children: [
      { key: 'categories', label: 'Category Management', icon: 'folder' },
      { key: 'products', label: 'Product Inventory', icon: 'box' },
      { key: 'modifiers', label: 'Add Modifier', icon: 'sliders' },
      { key: 'modifier-sets', label: 'Modifier Set', icon: 'layers' },
    ],
  },
  { key: 'printers', label: 'Printers', icon: 'printer', color: 'icon-pink' },
  { key: 'printer-groups', label: 'Printer Groups', icon: 'printer-group', color: 'icon-pink' },
  { key: 'terminals', label: 'Terminal Management', icon: 'terminal', color: 'icon-blue' },
  {
    key: 'sales-commission-nav',
    label: 'Sales Commission',
    icon: 'percent',
    color: 'icon-green',
    defaultOpen: false,
    children: [
      { key: 'sales-commission', label: 'Business Sales Commission Configuration', icon: 'sliders' },
      { key: 'commission-groups', label: 'Commission Groups', icon: 'layers' },
    ],
  },
  { key: 'users', label: 'Users', icon: 'users', color: 'icon-gray' },
];

export default function AdminSidebar({
  activeKey,
  businessId,
  businessName,
  user,
  collapsed,
  mobileOpen,
  onToggleCollapse,
  onCloseMobile,
  onNavigate,
  onLogout,
}) {
  const [openMenus, setOpenMenus] = useState(() => {
    const initial = {
      'business-settings': true,
      'smart-ordering': true,
      customers: true,
      'product-management': false,
    };
    try {
      const savedBiz = sessionStorage.getItem('nav_expanded_business-settings');
      if (savedBiz !== null) initial['business-settings'] = savedBiz === '1';
      const savedSmart = sessionStorage.getItem('nav_expanded_smart-ordering');
      if (savedSmart !== null) initial['smart-ordering'] = savedSmart === '1';
      const savedCust = sessionStorage.getItem('nav_expanded_customers');
      if (savedCust !== null) initial.customers = savedCust === '1';
      const savedProdMgmt = sessionStorage.getItem('nav_expanded_product-management');
      if (savedProdMgmt !== null) {
        initial['product-management'] = savedProdMgmt === '1';
      } else if (['categories', 'products', 'modifiers', 'modifier-sets'].includes(activeKey)) {
        initial['product-management'] = true;
      }
    } catch {
      // ignore
    }
    return initial;
  });

  // Automatically expand parent group when one of its children is active
  useEffect(() => {
    const parent = SIDEBAR_ITEMS.find(
      (item) =>
        item.children &&
        (item.key === activeKey || item.children.some((c) => c.key === activeKey))
    );
      if (parent) {
        setOpenMenus((prev) => (prev[parent.key] ? prev : { ...prev, [parent.key]: true }));
      }
    }, [activeKey]);

  const toggleGroup = (groupKey) => {
    setOpenMenus((prev) => {
      const nextVal = !prev[groupKey];
      try {
        sessionStorage.setItem(`nav_expanded_${groupKey}`, nextVal ? '1' : '0');
      } catch {
        // ignore
      }
      return { ...prev, [groupKey]: nextVal };
    });
  };

  const handleLinkClick = (e, routeKey) => {
    e.preventDefault();
    onNavigate(routeKey);
    if (onCloseMobile) onCloseMobile();
  };

  const displayCompany =
    user?.company_name || businessName || 'POS Management';
  const displayUsername = user?.username || 'Admin';
  const displayBizId = user?.business_id || businessId || '—';
  const avatarInitial = (displayUsername.trim().charAt(0) || 'A').toUpperCase();

  return (
    <>
      <div
        className={`admin-sidebar-backdrop ${mobileOpen ? 'mobile-open' : ''}`}
        onClick={onCloseMobile}
      />

      <aside
        className={`admin-sidebar ${collapsed ? 'collapsed' : ''} ${mobileOpen ? 'mobile-open' : ''
          }`}
      >
        {/* BRAND */}
        <div className="brand-header">
          <div className="brand-logo">IQ</div>
          <div className="brand-info">
            <h2>Admin Panel</h2>
          </div>
          {onToggleCollapse ? (
            <button
              type="button"
              className={`sidebar-list-toggle ${collapsed ? 'active' : ''}`}
              aria-label={collapsed ? 'Expand sidebar with labels' : 'Collapse sidebar to icons only'}
              title={collapsed ? 'Expand Sidebar' : 'Icons Only'}
              onClick={onToggleCollapse}
            >
              <FiList />
            </button>
          ) : null}
          <button
            type="button"
            className="sidebar-close-btn"
            aria-label="Close Navigation Sidebar"
            onClick={onCloseMobile}
          >
            &times;
          </button>
        </div>

        {/* NAVIGATION */}
        <nav className="nav-container" aria-label="Admin Portal Navigation">
          <ul className="nav-list">
            {SIDEBAR_ITEMS.map((item) => {
              if (item.children && item.children.length > 0) {
                const isOpen = !!openMenus[item.key];
                const isParentActive =
                  item.navigableParent && activeKey === item.key;

                return (
                  <li
                    key={item.key}
                    className={`nav-item ${isOpen ? 'open' : ''}`}
                  >
                    <a
                      href={
                        item.navigableParent
                          ? buildAdminUrl(item.key, displayBizId)
                          : '#'
                      }
                      title={collapsed ? item.label : undefined}
                      className={`nav-link ${isParentActive ? 'active' : ''}`}
                      onClick={(e) => {
                        e.preventDefault();
                        if (item.navigableParent) {
                          onNavigate(item.key);
                          if (!isOpen) toggleGroup(item.key);
                          if (onCloseMobile) onCloseMobile();
                        } else {
                          toggleGroup(item.key);
                        }
                      }}
                    >
                      <span className={`nav-icon ${item.color}`}>
                        <SidebarIcon id={item.icon} />
                      </span>
                      <span className="nav-label">{item.label}</span>
                      <button
                        type="button"
                        className="arrow-btn"
                        aria-label={`Toggle ${item.label} submenu`}
                        onClick={(e) => {
                          e.preventDefault();
                          e.stopPropagation();
                          toggleGroup(item.key);
                        }}
                      >
                        ▼
                      </button>
                    </a>

                    {isOpen && (
                      <ul className="submenu">
                        {item.children.map((child) => {
                          const isChildActive = activeKey === child.key;
                          return (
                            <li key={child.key}>
                              <a
                                href={buildAdminUrl(child.key, displayBizId)}
                                title={collapsed ? child.label : undefined}
                                className={isChildActive ? 'active-sub' : ''}
                                onClick={(e) => handleLinkClick(e, child.key)}
                              >
                                <span className="submenu-icon">↳</span>
                                {child.icon && (
                                  <span className="submenu-svg-wrap">
                                    <SidebarIcon id={child.icon} />
                                  </span>
                                )}
                                <span className="submenu-label">{child.label}</span>
                              </a>
                            </li>
                          );
                        })}
                      </ul>
                    )}
                  </li>
                );
              }

              const isActive = activeKey === item.key;
              return (
                <li key={item.key} className="nav-item">
                  <a
                    href={buildAdminUrl(item.key, displayBizId)}
                    title={collapsed ? item.label : undefined}
                    className={`nav-link ${isActive ? 'active' : ''}`}
                    onClick={(e) => handleLinkClick(e, item.key)}
                  >
                    <span className={`nav-icon ${item.color}`}>
                      <SidebarIcon id={item.icon} />
                    </span>
                    <span className="nav-label">{item.label}</span>
                  </a>
                </li>
              );
            })}
          </ul>
        </nav>

        {/* FOOTER */}
        <div className="sidebar-footer">
          <a
            href={buildAdminUrl('business-details', displayBizId)}
            title={collapsed ? `${displayUsername} · Business ${displayBizId}` : undefined}
            className="profile-card"
            onClick={(e) => handleLinkClick(e, 'business-details')}
          >
            <div className="profile-avatar">{avatarInitial}</div>
            <div className="profile-info">
              <h4>{displayUsername}</h4>
              <p>Business {displayBizId}</p>
            </div>
            <span className="profile-arrow">›</span>
          </a>

          <button
            type="button"
            title={collapsed ? 'Logout' : undefined}
            className="logout-btn"
            onClick={onLogout}
          >
            <SidebarIcon id="logout" />
            <span className="logout-label">Logout</span>
          </button>
        </div>
      </aside>
    </>
  );
}
