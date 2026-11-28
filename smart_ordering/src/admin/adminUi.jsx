import React, { createContext, useContext, useState, useCallback, useEffect, useRef, useMemo } from 'react';
import { createPortal } from 'react-dom';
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
  FiChevronDown,
} from 'react-icons/fi';
import './AdminShared.css';

const AdminFeedbackContext =
  (typeof globalThis !== 'undefined' && globalThis.__ADMIN_FEEDBACK_CONTEXT__) ||
  (() => {
    const ctx = createContext(null);
    if (typeof globalThis !== 'undefined') {
      globalThis.__ADMIN_FEEDBACK_CONTEXT__ = ctx;
    }
    return ctx;
  })();

const FALLBACK_FEEDBACK = Object.freeze({
  toast: () => {},
  confirm: async () => false,
});

export function AdminSelect({
  value,
  onChange,
  options,
  children,
  id,
  placeholder = 'Select option…',
  disabled = false,
  size = 'md',
  style,
}) {
  const [open, setOpen] = useState(false);
  const [coords, setCoords] = useState({ top: 0, left: 0, width: 180, openUp: false });
  const triggerRef = useRef(null);
  const menuRef = useRef(null);

  const items = useMemo(() => {
    if (Array.isArray(options)) return options;
    return React.Children.toArray(children)
      .filter((child) => React.isValidElement(child) && child.type === 'option')
      .map((child) => ({
        value: child.props.value !== undefined ? String(child.props.value) : String(child.props.children ?? ''),
        label: child.props.children,
        disabled: Boolean(child.props.disabled),
      }));
  }, [options, children]);

  const strVal = value === null || value === undefined ? '' : String(value);
  const selectedItem = items.find((opt) => String(opt.value) === strVal);

  const updatePosition = useCallback(() => {
    const el = triggerRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const menuEst = Math.min(items.length * 38 + 14, 240);
    const spaceBelow = window.innerHeight - rect.bottom;
    const openUp = spaceBelow < menuEst + 12 && rect.top > menuEst + 12;
    const nextTop = openUp ? rect.top - 6 : rect.bottom + 6;
    const nextLeft = rect.left;
    const nextWidth = Math.max(rect.width, 130);
    setCoords((prev) =>
      prev.top === nextTop &&
        prev.left === nextLeft &&
        prev.width === nextWidth &&
        prev.openUp === openUp
        ? prev
        : {
          top: nextTop,
          left: nextLeft,
          width: nextWidth,
          openUp,
        }
    );
  }, [items.length]);

  useEffect(() => {
    if (!open) return;
    updatePosition();
    const onDocDown = (e) => {
      if (
        triggerRef.current &&
        !triggerRef.current.contains(e.target) &&
        menuRef.current &&
        !menuRef.current.contains(e.target)
      ) {
        setOpen(false);
      }
    };
    const onKey = (e) => {
      if (e.key === 'Escape') setOpen(false);
    };
    const onScrollOrResize = () => updatePosition();
    document.addEventListener('mousedown', onDocDown);
    window.addEventListener('keydown', onKey);
    window.addEventListener('resize', onScrollOrResize);
    window.addEventListener('scroll', onScrollOrResize, true);
    return () => {
      document.removeEventListener('mousedown', onDocDown);
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('resize', onScrollOrResize);
      window.removeEventListener('scroll', onScrollOrResize, true);
    };
  }, [open, updatePosition]);

  return (
    <div className={`adm-cselect ${size === 'sm' ? 'sm' : ''}`} style={style}>
      <button
        ref={triggerRef}
        id={id}
        type="button"
        disabled={disabled}
        aria-haspopup="listbox"
        aria-expanded={open}
        className={`adm-cselect-trigger ${open ? 'open' : ''}`}
        onClick={() => {
          if (!disabled) setOpen((prev) => !prev);
        }}
      >
        <span className={`adm-cselect-value ${selectedItem ? '' : 'placeholder'}`}>
          {selectedItem ? selectedItem.label : placeholder}
        </span>
        <span className="adm-cselect-chevron">
          <FiChevronDown />
        </span>
      </button>

      {open &&
        createPortal(
          <div
            ref={menuRef}
            role="listbox"
            className="adm-cselect-menu"
            style={{
              position: 'fixed',
              top: coords.openUp ? 'auto' : coords.top,
              bottom: coords.openUp ? window.innerHeight - coords.top : 'auto',
              left: Math.min(coords.left, window.innerWidth - coords.width - 12),
              width: coords.width,
            }}
          >
            {items.map((opt) => {
              const isSel = String(opt.value) === strVal;
              return (
                <button
                  key={String(opt.value)}
                  type="button"
                  role="option"
                  aria-selected={isSel}
                  disabled={opt.disabled}
                  className={`adm-cselect-option ${isSel ? 'selected' : ''}`}
                  onClick={() => {
                    if (opt.disabled) return;
                    setOpen(false);
                    if (onChange) onChange(String(opt.value));
                  }}
                >
                  <span style={{ flex: 1, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                    {opt.label}
                  </span>
                  {isSel ? (
                    <span className="adm-cselect-check">
                      <FiCheck />
                    </span>
                  ) : null}
                </button>
              );
            })}
          </div>,
          document.body,
        )}
    </div>
  );
}

export function AdminCheckbox({
  checked,
  onChange,
  label,
  description,
  disabled = false,
  id,
  name,
  style,
}) {
  return (
    <label className={`adm-check ${disabled ? 'disabled' : ''}`} style={style} htmlFor={id}>
      <input
        id={id}
        name={name}
        type="checkbox"
        className="adm-check-input"
        checked={Boolean(checked)}
        disabled={disabled}
        onChange={(e) => onChange && onChange(e.target.checked)}
      />
      <span className="adm-check-box" aria-hidden="true">
        {checked ? <FiCheck size={13} strokeWidth={3} /> : null}
      </span>
      {(label || description) && (
        <span className="adm-check-text">
          {label ? <span className="adm-check-title">{label}</span> : null}
          {description ? <span className="adm-check-desc">{description}</span> : null}
        </span>
      )}
    </label>
  );
}

export function AdminSwitch({
  checked,
  onChange,
  disabled = false,
  label,
  description,
  activeText = 'Active',
  inactiveText = 'Inactive',
  id,
}) {
  return (
    <div className={`adm-switch-row ${checked ? 'enabled' : ''}`}>
      {(label || description) && (
        <div style={{ minWidth: 0 }}>
          {label ? (
            <div style={{ fontSize: 13.2, fontWeight: 700, color: '#111827', lineHeight: 1.3 }}>{label}</div>
          ) : null}
          {description ? (
            <div style={{ fontSize: 11.8, color: '#6b7280', marginTop: 2, lineHeight: 1.4 }}>{description}</div>
          ) : null}
        </div>
      )}
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 10, flexShrink: 0 }}>
        <span className={`adm-switch-status ${checked ? 'on' : ''}`}>
          {checked ? activeText : inactiveText}
        </span>
        <label className="adm-switch" htmlFor={id}>
          <input
            id={id}
            type="checkbox"
            checked={Boolean(checked)}
            disabled={disabled}
            onChange={(e) => onChange && onChange(e.target.checked)}
          />
          <span className="adm-switch-slider" />
        </label>
      </div>
    </div>
  );
}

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

const DP_POPPER_PROPS = { strategy: 'fixed' };

function dateDepKey(val) {
  return val instanceof Date ? val.getTime() : val ?? '';
}

function parseDateDepKey(key) {
  if (key === '' || key === null || key === undefined) return null;
  if (typeof key === 'number') {
    const d = new Date(key);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  return parseYmdLocal(key);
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
  const valueKey = dateDepKey(value);
  const minKey = dateDepKey(minDate);
  const maxKey = dateDepKey(maxDate);
  const startKey = dateDepKey(startDate);
  const endKey = dateDepKey(endDate);

  const selectedDate = useMemo(() => parseDateDepKey(valueKey), [valueKey]);
  const parsedMin = useMemo(() => parseDateDepKey(minKey), [minKey]);
  const parsedMax = useMemo(() => parseDateDepKey(maxKey), [maxKey]);
  const parsedStart = useMemo(() => parseDateDepKey(startKey), [startKey]);
  const parsedEnd = useMemo(() => parseDateDepKey(endKey), [endKey]);

  const handleDateChange = useCallback(
    (date) => {
      if (onChange) onChange(date ? toYmdLocal(date) : '');
    },
    [onChange]
  );

  return (
    <div className={`adm-dp-wrap ${size === 'sm' ? 'sm' : ''}`}>
      <span className="adm-dp-icon">
        <FiCalendar />
      </span>
      <DatePicker
        id={id}
        name={name}
        selected={selectedDate}
        onChange={handleDateChange}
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
        popperProps={DP_POPPER_PROPS}
        portalId="adm-dp-portal"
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

  const settleConfirm = useCallback((result) => {
    setConfirmState((prev) => {
      if (prev?.resolve) {
        prev.resolve(result);
      }
      return null;
    });
  }, []);

  useEffect(() => {
    if (!confirmState) return;
    const onKey = (e) => {
      if (e.key === 'Escape') settleConfirm(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [confirmState, settleConfirm]);

  const feedbackValue = useMemo(() => ({ toast, confirm }), [toast, confirm]);

  return (
    <AdminFeedbackContext.Provider value={feedbackValue}>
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
  return ctx || FALLBACK_FEEDBACK;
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
