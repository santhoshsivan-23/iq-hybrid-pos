import React, { createContext, useContext, useState, useCallback, useEffect } from 'react';
import { FiCheckCircle, FiAlertCircle, FiX, FiAlertTriangle } from 'react-icons/fi';
import './AdminShared.css';

const AdminFeedbackContext = createContext(null);

export function AdminFeedbackProvider({ children }) {
  const [toasts, setToasts] = useState([]);
  const [confirmState, setConfirmState] = useState(null);

  const toast = useCallback((message, type = 'success') => {
    const id = Date.now() + Math.random();
    setToasts((prev) => [...prev, { id, message, type }]);
    setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 3600);
  }, []);

  const confirm = useCallback((options) => {
    return new Promise((resolve) => {
      setConfirmState({
        title: options?.title || 'Confirm Action',
        message: options?.message || 'Are you sure?',
        confirmLabel: options?.confirmLabel || 'Confirm',
        cancelLabel: options?.cancelLabel || 'Cancel',
        danger: Boolean(options?.danger),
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

  useEffect(() => {
    if (!confirmState) return;
    const onKey = (e) => {
      if (e.key === 'Escape') settleConfirm(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [confirmState]);

  return (
    <AdminFeedbackContext.Provider value={{ toast, confirm }}>
      {children}

      {/* Toast Stack */}
      <div className="admin-toast-stack">
        {toasts.map((t) => (
          <div key={t.id} className={`admin-toast ${t.type === 'error' ? 'error' : ''}`}>
            <span className="admin-toast-icon">
              {t.type === 'error' ? <FiAlertCircle /> : <FiCheckCircle />}
            </span>
            <span>{t.message}</span>
          </div>
        ))}
      </div>

      {/* Confirm Dialog */}
      {confirmState && (
        <div
          className="admin-modal-backdrop"
          style={{ zIndex: 3000 }}
          onMouseDown={(e) => {
            if (e.target === e.currentTarget) settleConfirm(false);
          }}
        >
          <div className="admin-modal modal-sm">
            <div className="admin-modal-head">
              <div className="admin-modal-head-left">
                <div className={`admin-modal-icon ${confirmState.danger ? 'red' : 'orange'}`}>
                  <FiAlertTriangle />
                </div>
                <div>
                  <h3 className="admin-modal-title">{confirmState.title}</h3>
                </div>
              </div>
              <button
                type="button"
                className="admin-modal-close"
                onClick={() => settleConfirm(false)}
                aria-label="Close"
              >
                <FiX />
              </button>
            </div>
            <div className="admin-modal-body">
              <p style={{ color: '#475569', fontSize: '14px', lineHeight: 1.55 }}>
                {confirmState.message}
              </p>
            </div>
            <div className="admin-modal-foot">
              <button
                type="button"
                className="am-btn am-btn-secondary"
                onClick={() => settleConfirm(false)}
              >
                {confirmState.cancelLabel}
              </button>
              <button
                type="button"
                className={`am-btn ${confirmState.danger ? 'am-btn-danger' : 'am-btn-primary'}`}
                onClick={() => settleConfirm(true)}
                autoFocus
              >
                {confirmState.confirmLabel}
              </button>
            </div>
          </div>
        </div>
      )}
    </AdminFeedbackContext.Provider>
  );
}

export function useAdminFeedback() {
  const ctx = useContext(AdminFeedbackContext);
  if (!ctx) {
    return {
      toast: () => {},
      confirm: async () => false,
    };
  }
  return ctx;
}

export function AdminModal({
  open,
  onClose,
  title,
  subtitle,
  icon,
  iconColor = 'green',
  size = 'md',
  footer,
  children,
  zIndex = 2000,
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e) => {
      if (e.key === 'Escape' && onClose) onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  const sizeClass =
    size === 'sm' ? 'modal-sm' : size === 'lg' ? 'modal-lg' : size === 'xl' ? 'modal-xl' : '';

  return (
    <div
      className="admin-modal-backdrop"
      style={{ zIndex }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget && onClose) onClose();
      }}
    >
      <div className={`admin-modal ${sizeClass}`}>
        <div className="admin-modal-head">
          <div className="admin-modal-head-left">
            {icon && (
              <div className={`admin-modal-icon ${iconColor}`}>
                {icon}
              </div>
            )}
            <div style={{ minWidth: 0 }}>
              <h3 className="admin-modal-title">{title}</h3>
              {subtitle && <p className="admin-modal-subtitle">{subtitle}</p>}
            </div>
          </div>
          {onClose && (
            <button
              type="button"
              className="admin-modal-close"
              onClick={onClose}
              aria-label="Close"
            >
              <FiX />
            </button>
          )}
        </div>
        <div className="admin-modal-body">{children}</div>
        {footer && <div className="admin-modal-foot">{footer}</div>}
      </div>
    </div>
  );
}

export function AdminDrawer({
  open,
  onClose,
  title,
  subtitle,
  icon,
  headerExtra,
  footer,
  children,
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e) => {
      if (e.key === 'Escape' && onClose) onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="admin-drawer-backdrop"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget && onClose) onClose();
      }}
    >
      <div className="admin-drawer-panel">
        <div className="admin-drawer-head">
          <div className="admin-modal-head-left" style={{ flex: 1 }}>
            {icon && <div className="admin-modal-icon green">{icon}</div>}
            <div style={{ minWidth: 0, flex: 1 }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                <h3 className="admin-modal-title">{title}</h3>
                {headerExtra}
              </div>
              {subtitle && <p className="admin-modal-subtitle">{subtitle}</p>}
            </div>
          </div>
          {onClose && (
            <button
              type="button"
              className="admin-modal-close"
              onClick={onClose}
              aria-label="Close"
            >
              <FiX />
            </button>
          )}
        </div>
        <div className="admin-drawer-body">{children}</div>
        {footer && <div className="admin-drawer-foot">{footer}</div>}
      </div>
    </div>
  );
}

export function AdminPagination({ page, totalPages, total, pageSize = 20, itemLabel = 'items', onPageChange }) {
  if (total === 0 || totalPages <= 1) {
    return (
      <div className="admin-pagination">
        <span className="admin-pagination-info">
          {total} {itemLabel}
        </span>
      </div>
    );
  }

  const from = (page - 1) * pageSize + 1;
  const to = Math.min(page * pageSize, total);

  const delta = 2;
  const pages = [];
  for (let i = Math.max(1, page - delta); i <= Math.min(totalPages, page + delta); i += 1) {
    pages.push(i);
  }
  if (pages[0] > 1) {
    if (pages[0] > 2) pages.unshift(-1);
    pages.unshift(1);
  }
  if (pages[pages.length - 1] < totalPages) {
    if (pages[pages.length - 1] < totalPages - 1) pages.push(-2);
    pages.push(totalPages);
  }

  return (
    <div className="admin-pagination">
      <span className="admin-pagination-info">
        Showing {from}–{to} of {total} {itemLabel}
      </span>
      <div className="admin-pagination-controls">
        <button
          type="button"
          className="admin-page-btn"
          disabled={page <= 1}
          onClick={() => onPageChange(page - 1)}
        >
          ← Prev
        </button>
        {pages.map((p) =>
          p < 0 ? (
            <span key={`e-${p}`} className="admin-page-ellipsis">
              …
            </span>
          ) : (
            <button
              key={p}
              type="button"
              className={`admin-page-btn ${p === page ? 'active' : ''}`}
              onClick={() => {
                if (p !== page) onPageChange(p);
              }}
            >
              {p}
            </button>
          )
        )}
        <button
          type="button"
          className="admin-page-btn"
          disabled={page >= totalPages}
          onClick={() => onPageChange(page + 1)}
        >
          Next →
        </button>
      </div>
    </div>
  );
}

export function formatMoney(val) {
  const num = parseFloat(val) || 0;
  return `₹${num.toFixed(2)}`;
}

export function formatMoneyIN(val) {
  const num = parseFloat(val) || 0;
  return `₹${num.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}

export function formatDate(value) {
  if (!value) return '—';
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleDateString(undefined, {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  });
}

export function formatDateTime(val) {
  if (!val) return '—';
  const d = new Date(val);
  if (Number.isNaN(d.getTime())) return String(val);
  return d.toLocaleString('en-IN', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  });
}
