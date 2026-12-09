import React, { useEffect, useState } from 'react';
import {
  FiGrid,
  FiUsers,
  FiFolder,
  FiBox,
  FiMonitor,
  FiUserCheck,
  FiTag,
  FiArrowRight,
  FiSettings,
  FiBriefcase,
  FiCreditCard,
  FiTrendingUp,
  FiMapPin,
} from 'react-icons/fi';
import { MdOutlineTableRestaurant } from 'react-icons/md';
import { AdminApi, useAdminLocation } from '../adminApi';
import './DashboardPage.css';

const MODULES = [
  {
    key: 'sales',
    title: 'Sales Management',
    body: 'Review real-time sales transactions, filter orders, view receipts, and process refunds.',
    action: 'Open sales',
    icon: <FiCreditCard />,
    color: 'green',
  },
  {
    key: 'analytics',
    title: 'Analytics Dashboard',
    body: 'Track daily revenue trends, payment mix, top-selling dishes, and category performance.',
    action: 'Open analytics',
    icon: <FiTrendingUp />,
    color: 'blue',
  },
  {
    key: 'tables',
    title: 'Tables & QR Codes',
    body: 'Floor & table management. Generate, view and print Smart Ordering QR codes for tables.',
    action: 'Open tables & QR',
    icon: <MdOutlineTableRestaurant />,
    color: 'green',
  },
  {
    key: 'customers',
    title: 'Customers',
    body: 'Registered smart ordering customers, credits ledger, and password registration toggle.',
    action: 'Open customers',
    icon: <FiUsers />,
    color: 'purple',
  },
  {
    key: 'business-details',
    title: 'Business Details',
    body: 'View business profile information and configure enabled POS modules.',
    action: 'Open business details',
    icon: <FiBriefcase />,
    color: 'blue',
  },
  {
    key: 'locations',
    title: 'Business Locations',
    body: 'Manage branches, set your default location, and inspect branch terminals, staff, and tables.',
    action: 'Open business locations',
    icon: <FiMapPin />,
    color: 'green',
  },
  {
    key: 'business-settings',
    title: 'Business Settings',
    body: 'Configure Tax, Tax Groups, Payment Methods, and Round-Off settings for POS.',
    action: 'Open business settings',
    icon: <FiSettings />,
    color: 'purple',
  },
  {
    key: 'coupons',
    title: 'Coupon Management',
    body: 'Create and manage Discount, Promo Code, and Voucher offers with GST rules and limits.',
    action: 'Open coupons',
    icon: <FiTag />,
    color: 'orange',
  },
  {
    key: 'categories',
    title: 'Category Management',
    body: 'Create and edit the categories products are filed under. Synced with POS immediately.',
    action: 'Open categories',
    icon: <FiFolder />,
    color: 'orange',
  },
  {
    key: 'products',
    title: 'Product Inventory',
    body: 'Add products and combo products one at a time, or in bulk.',
    action: 'Open inventory',
    icon: <FiBox />,
    color: 'orange',
  },
  {
    key: 'terminals',
    title: 'Terminal Management',
    body: 'One Primary terminal handles printing and live orders; Sub terminals create them.',
    action: 'Open terminals',
    icon: <FiMonitor />,
    color: 'blue',
  },
  {
    key: 'users',
    title: 'Users',
    body: 'Staff accounts for this business, and who may reach this panel.',
    action: 'Open users',
    icon: <FiUserCheck />,
    color: 'gray',
  },
];

export default function DashboardPage({ user, businessId, onNavigate }) {
  const { version: locVersion } = useAdminLocation();
  const [counts, setCounts] = useState({
    tables: '—',
    customers: '—',
    categories: '—',
    products: '—',
    terminals: '—',
    users: '—',
    coupons: '—',
  });

  useEffect(() => {
    let cancelled = false;
    const setStat = (key, val) => {
      if (!cancelled) setCounts((prev) => ({ ...prev, [key]: val }));
    };

    AdminApi.get('/api/tables')
      .then((p) => setStat('tables', (p.tables || []).length))
      .catch(() => setStat('tables', '—'));

    AdminApi.get('/api/customers/all?page=1&limit=1')
      .then((p) => setStat('customers', p.pagination ? p.pagination.total : '—'))
      .catch(() => setStat('customers', '—'));

    AdminApi.get('/api/categories?page=1&limit=1')
      .then((p) => setStat('categories', p.pagination ? p.pagination.total : '—'))
      .catch(() => setStat('categories', '—'));

    AdminApi.get('/api/products?page=1&limit=1')
      .then((p) => setStat('products', p.pagination ? p.pagination.total : '—'))
      .catch(() => setStat('products', '—'));

    AdminApi.get('/api/terminals')
      .then((p) => setStat('terminals', (p.terminals || []).length))
      .catch(() => setStat('terminals', '—'));

    AdminApi.get('/api/users')
      .then((p) => setStat('users', (p.users || []).length))
      .catch(() => setStat('users', '—'));

    AdminApi.get('/api/coupons')
      .then((p) => setStat('coupons', (p.coupons || []).length))
      .catch(() => setStat('coupons', '—'));

    return () => {
      cancelled = true;
    };
  }, [businessId, locVersion]);

  const statItems = [
    { key: 'tables', label: 'Tables', value: counts.tables, icon: <MdOutlineTableRestaurant />, color: 'green' },
    { key: 'customers', label: 'Customers', value: counts.customers, icon: <FiUsers />, color: 'purple' },
    { key: 'categories', label: 'Categories', value: counts.categories, icon: <FiFolder />, color: 'orange' },
    { key: 'products', label: 'Products', value: counts.products, icon: <FiBox />, color: 'orange' },
    { key: 'terminals', label: 'Terminals', value: counts.terminals, icon: <FiMonitor />, color: 'blue' },
    { key: 'users', label: 'Users', value: counts.users, icon: <FiUserCheck />, color: 'gray' },
    { key: 'coupons', label: 'Coupons', value: counts.coupons, icon: <FiTag />, color: 'green' },
  ];

  return (
    <div className="dash-page">
      <div className="dash-header">
        <div className="dash-header-left">
          <div className="dash-header-icon">
            <FiGrid />
          </div>
          <div>
            <h1>Admin Panel</h1>
            <p>
              Signed in as {user?.username || 'Admin'} · Business {businessId || user?.business_id || '—'}
            </p>
          </div>
        </div>
      </div>

      <div className="dash-stat-grid">
        {statItems.map((s) => (
          <div
            key={s.key}
            className="dash-stat-card"
            onClick={() => onNavigate(s.key)}
            role="button"
            tabIndex={0}
            onKeyDown={(e) => {
              if (e.key === 'Enter' || e.key === ' ') onNavigate(s.key);
            }}
          >
            <div className={`dash-stat-icon ${s.color}`}>{s.icon}</div>
            <div>
              <div className="dash-stat-label">{s.label}</div>
              <div className="dash-stat-val">{s.value}</div>
            </div>
          </div>
        ))}
      </div>

      <div className="dash-modules-card">
        <div className="dash-modules-head">
          <h2>Modules</h2>
          <span>Quick navigation across your restaurant POS administration</span>
        </div>
        <div className="dash-module-grid">
          {MODULES.map((m) => (
            <button
              key={m.key}
              type="button"
              className="dash-module-card"
              onClick={() => onNavigate(m.key)}
            >
              <div className="dash-module-top">
                <div className={`dash-module-icon ${m.color}`}>{m.icon}</div>
                <span className="dash-module-title">{m.title}</span>
              </div>
              <p className="dash-module-body">{m.body}</p>
              <span className="dash-module-action">
                {m.action} <FiArrowRight />
              </span>
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}
