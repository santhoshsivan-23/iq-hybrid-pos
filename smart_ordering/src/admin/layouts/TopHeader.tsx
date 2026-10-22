import React, { useState, useEffect, useRef } from 'react';
import { useLocation, Link } from 'react-router-dom';
import {
  Menu,
  ExternalLink,
  Building2,
  Bell,
  Monitor,
  CheckCircle2,
  X,
  Utensils,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { useBusiness } from '@/shared/context/BusinessContext';
import { terminalService } from '@/services/terminalService';
import { orderService } from '@/services/orderService';
import { Terminal, Order } from '@/types';
import { playOrderChime } from '@/shared/utils/audioChime';
import { formatCurrency, formatDateTime } from '@/shared/utils/formatters';

interface TopHeaderProps {
  onToggleSidebar: () => void;
}

export const TopHeader: React.FC<TopHeaderProps> = ({ onToggleSidebar }) => {
  const { user } = useAdminAuth();
  const { businessId, setBusinessId } = useBusiness();
  const location = useLocation();

  // Strictly enforce the logged-in user's business ID
  const effectiveBusinessId = user?.business_id || businessId;

  // Keep BusinessContext in sync with the logged-in user
  useEffect(() => {
    if (user?.business_id && user.business_id !== businessId) {
      setBusinessId(user.business_id);
    }
  }, [user?.business_id, businessId, setBusinessId]);

  // Terminals & Heartbeat State
  const [terminals, setTerminals] = useState<Terminal[]>([]);

  // Real-time Orders & Notifications
  const [recentOrders, setRecentOrders] = useState<Order[]>([]);
  const [showNotifications, setShowNotifications] = useState(false);
  const [newOrderAlert, setNewOrderAlert] = useState<Order | null>(null);
  const initialLoadRef = useRef(true);
  const latestOrderIdRef = useRef<string | null>(null);

  // 1. Subscribe to Terminals strictly for the logged-in user's business
  useEffect(() => {
    const unsub = terminalService.subscribeToTerminals((list) => {
      setTerminals(list);
    }, effectiveBusinessId);

    return () => unsub();
  }, [effectiveBusinessId]);

  // Compute online terminals
  const onlineTerminalsCount = terminals.filter((t) => terminalService.isTerminalOnline(t)).length;

  // 2. Subscribe to Recent Orders strictly for the logged-in user's business
  useEffect(() => {
    initialLoadRef.current = true;
    latestOrderIdRef.current = null;

    const unsub = orderService.subscribeToRecentOrders(
      (orders) => {
        if (orders.length > 0) {
          const latest = orders[0];
          const previousLatestId = latestOrderIdRef.current;

          // If not initial load and a brand new order appeared
          if (!initialLoadRef.current && previousLatestId && latest.id !== previousLatestId) {
            playOrderChime();
            setNewOrderAlert(latest);

            // Auto-dismiss alert banner after 6 seconds
            setTimeout(() => {
              setNewOrderAlert((cur) => (cur?.id === latest.id ? null : cur));
            }, 6000);
          }

          latestOrderIdRef.current = latest.id;
        }

        setRecentOrders(orders);
        initialLoadRef.current = false;
      },
      15,
      effectiveBusinessId
    );

    return () => unsub();
  }, [effectiveBusinessId]);

  const activeOrdersCount = recentOrders.filter(
    (o) => o.order_status === 'Placed' || o.order_status === 'Processing' || o.order_status === 'KitchenIn'
  ).length;

  const getBreadcrumb = () => {
    const path = location.pathname.replace('/admin/', '');
    if (!path || path === 'dashboard') return 'Dashboard';
    return path
      .split('-')
      .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
      .join(' ');
  };

  return (
    <header className="admin-top-header" style={{ position: 'relative' }}>
      <div className="header-left">
        <button
          onClick={onToggleSidebar}
          className="mobile-menu-btn"
          aria-label="Toggle Navigation"
        >
          <Menu size={22} />
        </button>

        <div className="header-breadcrumbs">
          <span>Portal</span>
          <span>/</span>
          <span className="current">{getBreadcrumb()}</span>
        </div>
      </div>

      <div className="header-right">
        {/* Live Device Concurrency Badge */}
        <div
          className="tenant-pill"
          style={{ background: '#f8fafc', borderColor: 'var(--border)' }}
          title={`${onlineTerminalsCount} of ${terminals.length} terminals online`}
        >
          <span
            style={{
              width: '8px',
              height: '8px',
              borderRadius: '50%',
              background: onlineTerminalsCount > 0 ? '#10b981' : '#94a3b8',
              boxShadow: onlineTerminalsCount > 0 ? '0 0 0 2px rgba(16, 185, 129, 0.25)' : 'none',
            }}
          />
          <Monitor size={13} style={{ color: 'var(--text-muted)' }} />
          <span style={{ fontSize: '12px', fontWeight: 600, color: 'var(--text-main)' }}>
            {onlineTerminalsCount} POS Online
          </span>
        </div>

        {/* Live Order Notifications Bell */}
        <div style={{ position: 'relative' }}>
          <button
            onClick={() => setShowNotifications((prev) => !prev)}
            className="admin-btn admin-btn-secondary admin-btn-sm"
            style={{ padding: '6px 10px', position: 'relative' }}
            title="Live Order Notifications"
          >
            <Bell size={15} />
            {activeOrdersCount > 0 && (
              <span
                style={{
                  position: 'absolute',
                  top: '-4px',
                  right: '-4px',
                  background: '#ef4444',
                  color: 'white',
                  borderRadius: '999px',
                  padding: '1px 5px',
                  fontSize: '10px',
                  fontWeight: 800,
                  boxShadow: '0 2px 5px rgba(239, 68, 68, 0.4)',
                }}
              >
                {activeOrdersCount}
              </span>
            )}
          </button>

          {/* Notifications Dropdown */}
          {showNotifications && (
            <div
              className="admin-card animate-fade-in"
              style={{
                position: 'absolute',
                right: 0,
                top: '40px',
                width: '320px',
                zIndex: 100,
                boxShadow: 'var(--shadow-lg)',
                padding: '0',
                border: '1px solid var(--border)',
              }}
            >
              <div
                style={{
                  padding: '12px 16px',
                  borderBottom: '1px solid var(--border)',
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                }}
              >
                <div style={{ fontWeight: 800, fontSize: '13.5px', color: 'var(--text-main)' }}>
                  Live Orders Feed
                </div>
                <span
                  style={{
                    fontSize: '11px',
                    fontWeight: 700,
                    padding: '2px 6px',
                    borderRadius: '4px',
                    background: 'rgba(16, 185, 129, 0.1)',
                    color: '#059669',
                  }}
                >
                  Sub-second Sync
                </span>
              </div>

              <div style={{ maxHeight: '300px', overflowY: 'auto' }}>
                {recentOrders.length === 0 ? (
                  <div style={{ padding: '24px', textAlign: 'center', color: 'var(--text-muted)', fontSize: '13px' }}>
                    No recent orders.
                  </div>
                ) : (
                  recentOrders.slice(0, 8).map((ord) => (
                    <div
                      key={ord.id}
                      style={{
                        padding: '10px 16px',
                        borderBottom: '1px solid var(--border)',
                        display: 'flex',
                        justifyContent: 'space-between',
                        alignItems: 'center',
                        fontSize: '12.5px',
                      }}
                    >
                      <div>
                        <div style={{ fontWeight: 700, color: 'var(--text-main)' }}>
                          Order #{ord.order_number} · Table {ord.table_number || ord.table_id}
                        </div>
                        <div style={{ color: 'var(--text-muted)', fontSize: '11.5px' }}>
                          {ord.customer_name || 'Guest'} · {ord.items?.length || 0} items
                        </div>
                      </div>
                      <div style={{ textAlign: 'right' }}>
                        <div style={{ fontWeight: 800, color: 'var(--primary)' }}>
                          {formatCurrency(ord.grand_total)}
                        </div>
                        <span
                          className={`badge-pill badge-${ord.order_status === 'Completed' ? 'success' : 'warning'}`}
                          style={{ fontSize: '10px', padding: '1px 6px' }}
                        >
                          {ord.order_status}
                        </span>
                      </div>
                    </div>
                  ))
                )}
              </div>
            </div>
          )}
        </div>

        {/* Logged-In User's Business ID Badge (Display only logged-in business ID) */}
        <div
          className="tenant-pill"
          style={{
            background: 'var(--primary-light)',
            border: '1px solid var(--primary-border)',
            color: 'var(--primary-dark)',
            padding: '5px 12px',
            borderRadius: 'var(--radius-sm)',
            display: 'inline-flex',
            alignItems: 'center',
            gap: '6px',
            fontWeight: 700,
            fontSize: '12.5px',
          }}
          title={`Active Session for Business ID #${effectiveBusinessId}`}
        >
          <Building2 size={14} style={{ color: 'var(--primary)' }} />
          <span>Business ID: #{effectiveBusinessId}</span>
        </div>

        <Link
          to={`/table/1?businessId=${effectiveBusinessId}`}
          target="_blank"
          className="admin-btn admin-btn-secondary admin-btn-sm"
          style={{ textDecoration: 'none' }}
          title="Open live customer QR menu for Table 1"
        >
          <ExternalLink size={13} />
          <span>Customer Site</span>
        </Link>
      </div>

      {/* ── SUB-SECOND LIVE ORDER ALERT BANNER (Flies in when Customer places order) ── */}
      {newOrderAlert && (
        <div
          className="animate-fade-in"
          style={{
            position: 'fixed',
            top: '70px',
            right: '24px',
            zIndex: 9999,
            background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
            color: 'white',
            padding: '14px 18px',
            borderRadius: '12px',
            boxShadow: '0 10px 25px -5px rgba(16, 185, 129, 0.5), 0 8px 10px -6px rgba(16, 185, 129, 0.5)',
            display: 'flex',
            alignItems: 'center',
            gap: '12px',
            maxWidth: '380px',
            animation: 'fadeIn 0.25s ease-out',
          }}
        >
          <div
            style={{
              width: '36px',
              height: '36px',
              borderRadius: '50%',
              background: 'rgba(255, 255, 255, 0.25)',
              display: 'grid',
              placeItems: 'center',
              flexShrink: 0,
            }}
          >
            <Utensils size={18} />
          </div>

          <div style={{ flex: 1 }}>
            <div style={{ fontSize: '11px', textTransform: 'uppercase', letterSpacing: '0.6px', opacity: 0.9 }}>
              ⚡ New Table Order Received!
            </div>
            <div style={{ fontSize: '14px', fontWeight: 800 }}>
              Order #{newOrderAlert.order_number} · Table {newOrderAlert.table_number || newOrderAlert.table_id}
            </div>
            <div style={{ fontSize: '12px', opacity: 0.95 }}>
              {newOrderAlert.customer_name || 'Guest'} · {formatCurrency(newOrderAlert.grand_total)}
            </div>
          </div>

          <button
            onClick={() => setNewOrderAlert(null)}
            style={{
              background: 'none',
              border: 'none',
              color: 'white',
              cursor: 'pointer',
              padding: '4px',
              opacity: 0.8,
            }}
          >
            <X size={16} />
          </button>
        </div>
      )}
    </header>
  );
};

export default TopHeader;
