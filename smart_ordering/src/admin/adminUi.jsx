import React, { createContext, useContext, useState, useCallback, useEffect } from 'react';
import DatePicker from 'react-datepicker';
import 'react-datepicker/dist/react-datepicker.css';
import {
  FiCheckCircle,
  FiAlertCircle,
  FiX,
  FiAlertTriangle,
  FiCalendar,
  FiTrash2,
  FiCheck,
} from 'react-icons/fi';
import './AdminShared.css';

const AdminFeedbackContext = createContext(null);

function parseYmdLocal(val) {
  if (!val) return null;
  if (val instanceof Date) return Number.isNaN(val.getTime()) ? null : val;
  const s = String(val).trim();
  const m = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (m) {
    return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  }
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

function toYmdLocal(d) {
  if (!(d instanceof Date) || Number.isNaN(d.getTime())) return '';
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function AdminDatePicker({
  value,
  onChange,
  placeholder = 'Select date',
  minDate,
  maxDate,
  selectsStart = false,
  selectsEnd = false,
  startDate,
  endDate,
  isClearable = false,
  disabled = false,
  size = 'md',
  id,
  name,
  required = false,
}) {
  const selectedDate = parseYmdLocal(value);
  const parsedMin = parseYmdLocal(minDate);
  const parsedMax = parseYmdLocal(maxDate);
  const parsedStart = parseYmdLocal(startDate);
  const parsedEnd = parseYmdLocal(endDate);

  return (
    <div className={`adm-dp-wrap ${size === 'sm' ? 'sm' : ''}`}>
      <span className="adm-dp-icon">
        <FiCalendar />
      </span>
      <DatePicker
        id={id}
        name={name}
        selected={selectedDate}
        onChange={(date) => onChange(date ? toYmdLocal(date) : '')}
        dateFormat="dd MMM yyyy"
        placeholderText={placeholder}
        minDate={parsedMin || undefined}
        maxDate={parsedMax || undefined}
        selectsStart={selectsStart}
        selectsEnd={selectsEnd}
        startDate={parsedStart || undefined}
        endDate={parsedEnd || undefined}
        disabled={disabled}
        required={required}
        className="adm-dp-input"
        calendarClassName="adm-dp-calendar"
        popperPlacement="bottom-start"
        showPopperArrow={false}
        autoComplete="off"
        showMonthDropdown
        showYearDropdown
        dropdownMode="select"
      />
      {isClearable && value && !disabled ? (
        <button
          type="button"
          className="adm-dp-clear"
          title="Clear date"
          aria-label="Clear date"
          onClick={() => onChange('')}
        >
          <FiX />
        </button>
      ) : null}
    </div>
  );
}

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
        itemName: options?.itemName || '',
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
              <div className="adm-confirm-card">
                {confirmState.itemName ? (
                  <div className={`adm-confirm-target ${confirmState.danger ? '' : 'warn'}`}>
                    <FiAlertTriangle size={15} />
                    <span>{confirmState.itemName}</span>
                  </div>
                ) : null}
                <p style={{ color: '#475569', fontSize: '13.8px', lineHeight: 1.58, margin: 0 }}>
                  {confirmState.message}
                </p>
              </div>
            </div>
            <div className="admin-modal-foot">
              <button
                type="button"
                className="adm-btn adm-btn-secondary"
                onClick={() => settleConfirm(false)}
              >
                <FiX />
                <span>{confirmState.cancelLabel}</span>
              </button>
              <button
                type="button"
                className={`adm-btn ${confirmState.danger ? 'adm-btn-danger-solid' : 'adm-btn-primary'}`}
                onClick={() => settleConfirm(true)}
                autoFocus
              >
                {confirmState.danger ? <FiTrash2 /> : <FiCheck />}
                <span>{confirmState.confirmLabel}</span>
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

export function AdminPagination({
  page,
  totalPages,
  total,
  pageSize = 20,
  limit,
  itemLabel = 'items',
  label,
  onPageChange,
}) {
  const effectiveSize = limit ?? pageSize;
  const effectiveLabel = label ?? itemLabel;

  if (total === 0 || totalPages <= 1) {
    return (
      <div className="admin-pagination">
        <span className="admin-pagination-info">
          {total} {effectiveLabel}
        </span>
      </div>
    );
  }

  const from = (page - 1) * effectiveSize + 1;
  const to = Math.min(page * effectiveSize, total);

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
        Showing {from}–{to} of {total} {effectiveLabel}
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
