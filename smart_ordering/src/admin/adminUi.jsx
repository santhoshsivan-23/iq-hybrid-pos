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
  FiMapPin,
  FiArrowRight,
} from 'react-icons/fi';
import { AdminLocation, useAdminLocation } from './adminApi';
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

// ── Multi-Location UI Helpers & Pickers ──────────────────────────────────────

export function getEffectiveValuesForLocation(record, locationId) {
  const base = { ...(record || {}) };
  if (!record || !locationId) return base;
  const ovList = Array.isArray(record.location_overrides) ? record.location_overrides : [];
  const found = ovList.find((ov) => Number(ov.location_id) === Number(locationId));
  if (!found) return base;
  Object.keys(found).forEach((key) => {
    if (key === 'id' || key === 'location_id' || key === 'updated_at') return;
    if (found[key] !== null && found[key] !== undefined) {
      base[key] = found[key];
    }
  });
  return base;
}

export function LocationBadges({ item, maxVisible = 2 }) {
  const { activeLocations } = useAdminLocation();

  const locs = useMemo(() => {
    if (Array.isArray(item)) return item;
    if (item && Array.isArray(item.locations) && item.locations.length > 0) {
      return item.locations;
    }
    if (item && Array.isArray(item.location_ids) && item.location_ids.length > 0) {
      return item.location_ids.map((id) => AdminLocation.getById(id) || { id, name: `Loc #${id}` });
    }
    if (item && (item.location_name || item.location_id)) {
      const found = !item.location_name ? AdminLocation.getById(item.location_id) : null;
      return [
        {
          id: item.location_id,
          name: item.location_name || (found ? found.name : `Loc #${item.location_id}`),
          location_code: item.location_code || found?.location_code,
        },
      ];
    }
    return [];
  }, [item]);

  if (!locs.length) return <span className="loc-badge muted">—</span>;

  const totalAvailable = activeLocations.length;
  if (
    totalAvailable > 1 &&
    locs.length >= totalAvailable &&
    locs.every((l) => l.status !== 'Inactive')
  ) {
    return (
      <span
        className="loc-badge loc-badge-all"
        title={locs.map((l) => l.name).join(', ')}
      >
        All Locations ({locs.length})
      </span>
    );
  }

  const shown = locs.slice(0, maxVisible);
  const extraCount = locs.length - shown.length;
  return (
    <div className="loc-badges-wrap">
      {shown.map((l, idx) => (
        <span key={l.id ?? `${l.name}-${idx}`} className="loc-badge">
          {l.name || l.location_code || `#${l.id}`}
        </span>
      ))}
      {extraCount > 0 ? (
        <span
          className="loc-badge loc-badge-more"
          title={locs.slice(maxVisible).map((l) => l.name).join(', ')}
        >
          +{extraCount}
        </span>
      ) : null}
    </div>
  );
}

export function EditingLocationBanner({ location, subtitle }) {
  if (!location) return null;
  const locName = location.name || `Location #${location.id}`;
  return (
    <div className="loc-edit-banner">
      <div>
        <div>
          <strong>Editing Location: {locName}</strong>
          {location.location_code ? (
            <>
              {' '}
              <span className="loc-picker-code">{location.location_code}</span>
            </>
          ) : null}
        </div>
        <div className="loc-edit-banner-sub">
          {subtitle ||
            'Changes made here apply only to this location. Master ID stays shared across locations.'}
        </div>
      </div>
    </div>
  );
}

export function LocationPicker({
  mode = 'multi',
  selectedIds,
  selectedId,
  onChange,
  label,
  hint,
  includeInactive = false,
  disabled = false,
}) {
  const { locations: allLocs } = useAdminLocation();

  const currentIds = useMemo(() => {
    if (mode === 'single') {
      const n = Number(selectedId);
      return Number.isFinite(n) && n > 0 ? [n] : [];
    }
    return Array.isArray(selectedIds)
      ? selectedIds.map(Number).filter((n) => Number.isFinite(n) && n > 0)
      : [];
  }, [mode, selectedId, selectedIds]);

  const filteredLocs = useMemo(() => {
    return allLocs.filter(
      (l) => includeInactive || l.status === 'Active' || currentIds.includes(Number(l.id))
    );
  }, [allLocs, includeInactive, currentIds]);

  const resolvedLabel =
    label || (mode === 'single' ? 'Business Location *' : 'Visible in Locations');
  const resolvedHint =
    hint !== undefined
      ? hint
      : mode === 'single'
        ? 'Select the specific branch for this resource.'
        : 'Select one or more branches where this item is available.';

  if (mode === 'single') {
    const val = currentIds[0] ? String(currentIds[0]) : '';
    const options = filteredLocs.map((l) => {
      let lbl = `${l.name}${l.location_code ? ` (${l.location_code})` : ''}`;
      if (l.is_default) lbl += ' ★';
      if (l.status !== 'Active') lbl += ' [Inactive]';
      return { value: String(l.id), label: lbl };
    });

    return (
      <div className="loc-picker-field">
        <label className="loc-picker-main-label">{resolvedLabel}</label>
        <AdminSelect
          value={val}
          disabled={disabled || options.length === 0}
          placeholder={options.length === 0 ? 'No active locations found' : 'Select location...'}
          options={options}
          onChange={(nextVal) => {
            const parsed = parseInt(nextVal, 10);
            if (onChange) onChange(Number.isFinite(parsed) && parsed > 0 ? parsed : null);
          }}
        />
        {resolvedHint ? <span className="loc-picker-hint">{resolvedHint}</span> : null}
      </div>
    );
  }

  const allChecked =
    filteredLocs.length > 0 && filteredLocs.every((l) => currentIds.includes(Number(l.id)));

  const toggleAll = (checked) => {
    if (disabled) return;
    const next = checked ? filteredLocs.map((l) => Number(l.id)) : [];
    if (onChange) onChange(next);
  };

  const toggleOne = (locId, checked) => {
    if (disabled) return;
    const idNum = Number(locId);
    const next = checked
      ? [...new Set([...currentIds, idNum])]
      : currentIds.filter((id) => id !== idNum);
    if (onChange) onChange(next);
  };

  return (
    <div className="loc-picker-field">
      <div className="loc-picker-head">
        <label className="loc-picker-main-label" style={{ marginBottom: 0 }}>
          {resolvedLabel}{' '}
          <span className="loc-picker-count">
            ({currentIds.length}/{filteredLocs.length})
          </span>
        </label>
        {filteredLocs.length > 1 ? (
          <label className="loc-picker-select-all">
            <input
              type="checkbox"
              checked={allChecked}
              disabled={disabled}
              onChange={(e) => toggleAll(e.target.checked)}
            />
            <span>Select All Locations ({filteredLocs.length})</span>
          </label>
        ) : null}
      </div>

      <div className="loc-picker-list">
        {filteredLocs.length === 0 ? (
          <div className="loc-picker-hint" style={{ padding: 6 }}>
            No locations available.
          </div>
        ) : (
          filteredLocs.map((l) => {
            const checked = currentIds.includes(Number(l.id));
            return (
              <label key={l.id} className={`loc-picker-item ${checked ? 'checked' : ''}`}>
                <input
                  type="checkbox"
                  checked={checked}
                  disabled={disabled}
                  onChange={(e) => toggleOne(l.id, e.target.checked)}
                />
                <span className="loc-picker-name">{l.name}</span>
                {l.location_code ? (
                  <span className="loc-picker-code">{l.location_code}</span>
                ) : null}
                {l.is_default ? <span className="loc-picker-tag">Default</span> : null}
                {l.status !== 'Active' ? (
                  <span className="loc-picker-tag inactive">Inactive</span>
                ) : null}
              </label>
            );
          })
        )}
      </div>

      {resolvedHint ? <span className="loc-picker-hint">{resolvedHint}</span> : null}
    </div>
  );
}

export function LocationAddSelectorModal({
  open,
  title = 'Select Location(s)',
  subtitle = 'Choose All Locations or select specific location(s).',
  initialSelectedIds,
  includeInactive = false,
  onClose,
  onConfirm,
}) {
  const { locations: allLocs } = useAdminLocation();

  const locs = useMemo(() => {
    const filtered = allLocs.filter((l) => includeInactive || l.status === 'Active');
    return filtered.length > 0 ? filtered : allLocs;
  }, [allLocs, includeInactive]);

  const [selectedIds, setSelectedIds] = useState([]);

  useEffect(() => {
    if (!open) return;
    if (Array.isArray(initialSelectedIds) && initialSelectedIds.length > 0) {
      const validSet = new Set(locs.map((l) => Number(l.id)));
      const clean = initialSelectedIds.map(Number).filter((n) => validSet.has(n));
      if (clean.length > 0) {
        setSelectedIds(clean);
        return;
      }
    }
    const defId = AdminLocation.resolveForWrite();
    if (defId && locs.some((l) => Number(l.id) === Number(defId))) {
      setSelectedIds([Number(defId)]);
    } else if (locs[0]) {
      setSelectedIds([Number(locs[0].id)]);
    } else {
      setSelectedIds([]);
    }
  }, [open, initialSelectedIds, locs]);

  if (!open) return null;

  const allSelected =
    locs.length > 0 && locs.every((l) => selectedIds.includes(Number(l.id)));

  let continueLabel = 'Continue';
  if (allSelected && locs.length > 1) {
    continueLabel = `Continue — All Locations (${locs.length})`;
  } else if (selectedIds.length === 1) {
    const one = locs.find((l) => Number(l.id) === Number(selectedIds[0]));
    continueLabel = `Continue — ${one ? one.name : '1 Location'}`;
  } else if (selectedIds.length > 1) {
    continueLabel = `Continue (${selectedIds.length} Locations)`;
  }

  return (
    <AdminModal
      open={open}
      onClose={onClose}
      title={title}
      subtitle={subtitle}
      icon={<FiMapPin />}
      maxWidth={540}
      footer={
        <>
          <button type="button" className="adm-btn adm-btn-secondary" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="adm-btn adm-btn-primary"
            disabled={selectedIds.length === 0}
            onClick={() => {
              if (selectedIds.length === 0) return;
              onConfirm?.({ locationIds: selectedIds.slice(), allLocations: allSelected });
            }}
          >
            <span>{continueLabel}</span>
          </button>
        </>
      }
    >
      <label className={`loc-add-all-card ${allSelected ? 'active' : ''}`}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <input
            type="checkbox"
            checked={allSelected}
            onChange={(e) =>
              setSelectedIds(e.target.checked ? locs.map((l) => Number(l.id)) : [])
            }
          />
          <div>
            <div style={{ fontSize: 13.5, fontWeight: 700, color: '#0f172a' }}>All Locations</div>
            <div style={{ fontSize: 11.5, color: '#64748b' }}>
              Create and assign identical data to all {locs.length} location(s)
            </div>
          </div>
        </div>
        <span className="loc-picker-tag">{locs.length} total</span>
      </label>

      <div className="loc-picker-hint" style={{ marginBottom: 8, fontWeight: 600, color: '#475569' }}>
        Or select specific location(s):
      </div>

      <div className="loc-add-list">
        {locs.length === 0 ? (
          <div className="loc-picker-hint" style={{ padding: 8 }}>
            No locations available.
          </div>
        ) : (
          locs.map((loc) => {
            const checked = selectedIds.includes(Number(loc.id));
            return (
              <label key={loc.id} className={`loc-picker-item ${checked ? 'checked' : ''}`}>
                <input
                  type="checkbox"
                  checked={checked}
                  onChange={(e) => {
                    const idNum = Number(loc.id);
                    setSelectedIds((prev) =>
                      e.target.checked
                        ? [...new Set([...prev, idNum])]
                        : prev.filter((x) => x !== idNum)
                    );
                  }}
                />
                <span className="loc-picker-name" style={{ fontWeight: 600 }}>
                  {loc.name}
                </span>
                {loc.location_code ? (
                  <span className="loc-picker-code">{loc.location_code}</span>
                ) : null}
                {loc.is_default ? <span className="loc-picker-tag">Default</span> : null}
              </label>
            );
          })
        )}
      </div>
    </AdminModal>
  );
}

function summarizeLocationOverride(ov, fields) {
  if (!ov) return 'Uses master defaults';
  const parts = [];
  const specs = Array.isArray(fields) ? fields.slice(0, 3) : [];
  for (const sp of specs) {
    const v = ov[sp.name];
    if (v === null || v === undefined || v === '') continue;
    if (sp.type === 'checkbox') parts.push(`${sp.label}: ${v ? 'Yes' : 'No'}`);
    else if (sp.type === 'multiselect') parts.push(`${sp.label}: ${Array.isArray(v) ? v.length : 0}`);
    else parts.push(`${sp.label}: ${v}`);
  }
  return parts.length > 0 ? parts.join(' • ') : 'Custom override saved';
}

export function LocationEditSelectorModal({
  open,
  entityTitle = 'Select Location to Edit',
  subtitle = 'Choose a location to edit its configuration, or add another location.',
  record,
  fields = [],
  renderLocationFields,
  getBaseValues,
  getLocationSummary,
  validateCustomValues,
  onSelectLocation,
  onAssignLocations,
  onClose,
}) {
  const { locations: allLocs } = useAdminLocation();

  const { assignedLocs, unassignedLocs, ovByLoc } = useMemo(() => {
    if (!record) return { assignedLocs: [], unassignedLocs: [], ovByLoc: {} };
    const assignedIds =
      Array.isArray(record.location_ids) && record.location_ids.length > 0
        ? record.location_ids.map(Number)
        : Array.isArray(record.locations)
          ? record.locations.map((l) => Number(l.id))
          : [];
    const assigned = [];
    const unassigned = [];
    for (const l of allLocs) {
      if (assignedIds.includes(Number(l.id))) assigned.push(l);
      else if (l.status === 'Active') unassigned.push(l);
    }
    if (assigned.length === 0 && Array.isArray(record.locations) && record.locations.length > 0) {
      assigned.push(...record.locations);
    }
    const map = {};
    if (Array.isArray(record.location_overrides)) {
      for (const ov of record.location_overrides) {
        map[Number(ov.location_id)] = ov;
      }
    }
    return { assignedLocs: assigned, unassignedLocs: unassigned, ovByLoc: map };
  }, [allLocs, record]);

  const [showAddPanel, setShowAddPanel] = useState(false);
  const [selectedNewIds, setSelectedNewIds] = useState([]);
  const [assignMode, setAssignMode] = useState('same'); // 'same' | 'custom'
  const [sourceLocId, setSourceLocId] = useState(null);
  const [draftByLocId, setDraftByLocId] = useState({});
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!open || !record) return;
    setShowAddPanel(assignedLocs.length === 0);
    setSelectedNewIds([]);
    setAssignMode('same');
    setSourceLocId(assignedLocs[0] ? Number(assignedLocs[0].id) : null);
    setDraftByLocId({});
    setSaving(false);
    setError('');
  }, [open, record, assignedLocs]);

  if (!open || !record) return null;

  const computeBaseValues = () => {
    if (typeof getBaseValues === 'function') {
      return getBaseValues(record, sourceLocId);
    }
    return getEffectiveValuesForLocation(record, sourceLocId);
  };

  const getDraftForLoc = (locId) => {
    return draftByLocId[locId] ?? computeBaseValues();
  };

  const patchDraftField = (locId, fieldName, fieldVal) => {
    setDraftByLocId((prev) => ({
      ...prev,
      [locId]: {
        ...(prev[locId] ?? computeBaseValues()),
        [fieldName]: fieldVal,
      },
    }));
  };

  const sourceLocObj =
    assignedLocs.find((al) => Number(al.id) === Number(sourceLocId)) || assignedLocs[0] || null;
  const sourceLocName = sourceLocObj ? sourceLocObj.name : 'existing location';
  const selectedNewNames = selectedNewIds
    .map((nid) => {
      const u = unassignedLocs.find((l) => Number(l.id) === Number(nid));
      return u ? u.name : `Location #${nid}`;
    })
    .join(', ');

  const handleConfirmYes = async () => {
    if (selectedNewIds.length === 0) return;
    setAssignMode('same');
    const sameAssignments = selectedNewIds.map((lid) => ({ location_id: lid, mode: 'same' }));
    if (typeof onAssignLocations === 'function') {
      setSaving(true);
      setError('');
      try {
        await onAssignLocations(sameAssignments, sourceLocId);
        onClose?.();
      } catch (err) {
        setSaving(false);
        setError(err?.message || 'Failed to assign locations.');
      }
    } else {
      onClose?.();
    }
  };

  const handleConfirmCustom = async () => {
    if (selectedNewIds.length === 0) return;
    const assignments = [];
    for (const lid of selectedNewIds) {
      const locObj = unassignedLocs.find((u) => Number(u.id) === Number(lid)) || { id: lid };
      const vals = getDraftForLoc(lid);
      if (typeof validateCustomValues === 'function') {
        const errMsg = validateCustomValues(vals, locObj);
        if (errMsg) {
          setError(errMsg);
          return;
        }
      }
      assignments.push({ location_id: lid, mode: 'custom', values: vals });
    }
    if (typeof onAssignLocations === 'function') {
      setSaving(true);
      setError('');
      try {
        await onAssignLocations(assignments, sourceLocId);
        onClose?.();
      } catch (err) {
        setSaving(false);
        setError(err?.message || 'Failed to assign locations.');
      }
    } else {
      onClose?.();
    }
  };

  return (
    <AdminModal
      open={open}
      onClose={saving ? undefined : onClose}
      title={entityTitle}
      subtitle={subtitle}
      icon={<FiMapPin />}
      maxWidth={assignMode === 'custom' && selectedNewIds.length > 0 ? 700 : 580}
      footer={
        <button
          type="button"
          className="adm-btn adm-btn-secondary"
          disabled={saving}
          onClick={onClose}
        >
          Cancel
        </button>
      }
    >
      {assignedLocs.length > 0 ? (
        <div className="loc-sel-section">
          <div className="loc-sel-section-head">
            <h4>Assigned Locations ({assignedLocs.length})</h4>
          </div>
          <div className="loc-sel-assigned-list">
            {assignedLocs.map((loc) => {
              const ov = ovByLoc[Number(loc.id)] || null;
              const summary =
                typeof getLocationSummary === 'function'
                  ? getLocationSummary(loc, ov, record)
                  : summarizeLocationOverride(ov, fields);
              return (
                <button
                  key={loc.id}
                  type="button"
                  className="loc-sel-card-btn"
                  disabled={saving}
                  onClick={() => {
                    onClose?.();
                    onSelectLocation?.(loc, ov);
                  }}
                >
                  <div className="loc-sel-card-main">
                    <div className="loc-sel-card-title">
                      <span>{loc.name}</span>
                      {loc.location_code ? (
                        <span className="loc-picker-code">{loc.location_code}</span>
                      ) : null}
                      {loc.is_default ? <span className="loc-picker-tag">Default</span> : null}
                      {loc.status !== 'Active' ? (
                        <span className="loc-picker-tag inactive">Inactive</span>
                      ) : null}
                    </div>
                    <div className="loc-sel-card-meta">{summary}</div>
                  </div>
                  <span className="loc-sel-edit-pill">
                    Edit Location <FiArrowRight />
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      ) : null}

      {unassignedLocs.length > 0 ? (
        <div className="loc-sel-section">
          <div className="loc-sel-section-head">
            <h4>Add / Assign Another Location ({unassignedLocs.length} available)</h4>
            {assignedLocs.length > 0 ? (
              <button
                type="button"
                className="adm-btn adm-btn-secondary adm-btn-sm"
                disabled={saving}
                onClick={() => {
                  setShowAddPanel((prev) => !prev);
                  setError('');
                }}
              >
                {showAddPanel ? 'Hide' : '+ Add Another Location'}
              </button>
            ) : null}
          </div>

          {showAddPanel ? (
            <div className="loc-sel-add-box">
              <div className="loc-picker-hint" style={{ marginBottom: 6 }}>
                Select location(s) to assign this item to:
              </div>
              <div className="loc-sel-unassigned-list">
                {unassignedLocs.map((loc) => {
                  const checked = selectedNewIds.includes(Number(loc.id));
                  return (
                    <label key={loc.id} className={`loc-picker-item ${checked ? 'checked' : ''}`}>
                      <input
                        type="checkbox"
                        checked={checked}
                        disabled={saving}
                        onChange={(e) => {
                          const idNum = Number(loc.id);
                          setSelectedNewIds((prev) =>
                            e.target.checked
                              ? [...new Set([...prev, idNum])]
                              : prev.filter((x) => x !== idNum)
                          );
                          setError('');
                        }}
                      />
                      <span className="loc-picker-name">{loc.name}</span>
                      {loc.location_code ? (
                        <span className="loc-picker-code">{loc.location_code}</span>
                      ) : null}
                    </label>
                  );
                })}
              </div>

              {selectedNewIds.length > 0 ? (
                <>
                  {assignedLocs.length > 1 ? (
                    <div style={{ marginBottom: 10 }}>
                      <label className="loc-picker-main-label">Copy Values From</label>
                      <AdminSelect
                        value={sourceLocId ? String(sourceLocId) : ''}
                        disabled={saving}
                        options={assignedLocs.map((al) => ({
                          value: String(al.id),
                          label: al.name,
                        }))}
                        onChange={(val) => {
                          setSourceLocId(parseInt(val, 10) || null);
                          setDraftByLocId({});
                        }}
                      />
                    </div>
                  ) : null}

                  <div className="loc-sel-confirm-box">
                    <div className="loc-sel-confirm-title">
                      Do you also want to update the exact same details to {selectedNewNames}?
                    </div>
                    <div className="loc-sel-confirm-sub">
                      Click <strong>Yes</strong> to copy data from{' '}
                      <strong>{sourceLocName}</strong>, or click <strong>Update Data</strong> to
                      enter different values.
                    </div>
                    <div className="loc-sel-mode-row" style={{ margin: 0 }}>
                      <button
                        type="button"
                        className="adm-btn adm-btn-primary adm-btn-sm"
                        disabled={saving}
                        onClick={handleConfirmYes}
                      >
                        {saving && assignMode === 'same' ? 'Saving...' : 'Yes'}
                      </button>
                      <button
                        type="button"
                        className={`adm-btn adm-btn-sm ${
                          assignMode === 'custom' ? 'adm-btn-primary' : 'adm-btn-secondary'
                        }`}
                        disabled={saving}
                        onClick={() => {
                          setAssignMode('custom');
                          setError('');
                        }}
                      >
                        Update Data
                      </button>
                    </div>
                  </div>

                  {assignMode === 'custom' ? (
                    <>
                      <div className="loc-custom-cards-wrap">
                        {selectedNewIds.map((lid) => {
                          const locObj =
                            unassignedLocs.find((u) => Number(u.id) === Number(lid)) || { id: lid };
                          const vals = getDraftForLoc(lid);
                          return (
                            <div key={lid} className="loc-custom-card">
                              <div className="loc-custom-card-head">
                                <span className="loc-card-title">
                                  {locObj.name}{' '}
                                  {locObj.location_code ? (
                                    <span className="loc-picker-code">{locObj.location_code}</span>
                                  ) : null}
                                </span>
                                <span className="loc-picker-tag">Custom Values</span>
                              </div>
                              <div className="loc-custom-card-body">
                                {typeof renderLocationFields === 'function'
                                  ? renderLocationFields({
                                      location: locObj,
                                      values: vals,
                                      onChange: (field, value) => patchDraftField(lid, field, value),
                                    })
                                  : fields.map((spec) => {
                                      const val =
                                        vals && vals[spec.name] !== undefined && vals[spec.name] !== null
                                          ? vals[spec.name]
                                          : spec.defaultValue !== undefined
                                            ? spec.defaultValue
                                            : '';
                                      if (spec.type === 'checkbox') {
                                        const isChk =
                                          val === true || val === 1 || val === '1' || val === 'true';
                                        return (
                                          <div
                                            key={spec.name}
                                            className={`loc-custom-field ${
                                              spec.fullWidth ? 'full-span' : ''
                                            }`}
                                          >
                                            <label className="loc-custom-cb-label">
                                              <input
                                                type="checkbox"
                                                checked={isChk}
                                                disabled={saving}
                                                onChange={(e) =>
                                                  patchDraftField(
                                                    lid,
                                                    spec.name,
                                                    spec.valueType === 'int'
                                                      ? e.target.checked
                                                        ? 1
                                                        : 0
                                                      : e.target.checked
                                                  )
                                                }
                                              />
                                              <span>{spec.label}</span>
                                            </label>
                                          </div>
                                        );
                                      }
                                      if (spec.type === 'select') {
                                        const optsList = (spec.options || []).map((o) =>
                                          typeof o === 'object'
                                            ? { value: String(o.value), label: o.label }
                                            : { value: String(o), label: String(o) }
                                        );
                                        return (
                                          <div
                                            key={spec.name}
                                            className={`loc-custom-field ${
                                              spec.fullWidth ? 'full-span' : ''
                                            }`}
                                          >
                                            <label>{spec.label}</label>
                                            <AdminSelect
                                              value={String(val)}
                                              disabled={saving}
                                              options={optsList}
                                              onChange={(nextV) => patchDraftField(lid, spec.name, nextV)}
                                            />
                                          </div>
                                        );
                                      }
                                      if (spec.type === 'multiselect') {
                                        const selArr = Array.isArray(val) ? val.map(String) : [];
                                        const optsList = spec.options || [];
                                        return (
                                          <div key={spec.name} className="loc-custom-field full-span">
                                            <label>{spec.label}</label>
                                            <div className="loc-sel-checkgrid">
                                              {optsList.length === 0 ? (
                                                <span className="loc-picker-hint">None available</span>
                                              ) : (
                                                optsList.map((opt) => {
                                                  const oVal = String(
                                                    typeof opt === 'object' ? opt.value : opt
                                                  );
                                                  const oLbl = String(
                                                    typeof opt === 'object' ? opt.label : opt
                                                  );
                                                  const chk = selArr.includes(oVal);
                                                  return (
                                                    <label key={oVal}>
                                                      <input
                                                        type="checkbox"
                                                        checked={chk}
                                                        disabled={saving}
                                                        onChange={(e) => {
                                                          const nextArr = e.target.checked
                                                            ? [...new Set([...selArr, oVal])]
                                                            : selArr.filter((x) => x !== oVal);
                                                          const parsed =
                                                            spec.valueType === 'string'
                                                              ? nextArr
                                                              : nextArr.map((x) => {
                                                                  const n = parseInt(x, 10);
                                                                  return Number.isNaN(n) ? x : n;
                                                                });
                                                          patchDraftField(lid, spec.name, parsed);
                                                        }}
                                                      />
                                                      <span>{oLbl}</span>
                                                    </label>
                                                  );
                                                })
                                              )}
                                            </div>
                                          </div>
                                        );
                                      }
                                      return (
                                        <div
                                          key={spec.name}
                                          className={`loc-custom-field ${
                                            spec.fullWidth ? 'full-span' : ''
                                          }`}
                                        >
                                          <label>{spec.label}</label>
                                          <input
                                            type={spec.type || 'text'}
                                            step={
                                              spec.step !== undefined
                                                ? spec.step
                                                : spec.type === 'number'
                                                  ? 'any'
                                                  : undefined
                                            }
                                            min={spec.min}
                                            max={spec.max}
                                            placeholder={spec.placeholder}
                                            disabled={saving}
                                            value={val}
                                            onChange={(e) => {
                                              const v = e.target.value;
                                              if (spec.type === 'number') {
                                                const trimV = v.trim();
                                                patchDraftField(
                                                  lid,
                                                  spec.name,
                                                  trimV === ''
                                                    ? spec.nullable
                                                      ? null
                                                      : ''
                                                    : Number(trimV)
                                                );
                                              } else {
                                                patchDraftField(lid, spec.name, v);
                                              }
                                            }}
                                          />
                                        </div>
                                      );
                                    })}
                              </div>
                            </div>
                          );
                        })}
                      </div>

                      <div
                        style={{
                          display: 'flex',
                          justifyContent: 'flex-end',
                          gap: 8,
                          marginTop: 12,
                        }}
                      >
                        <button
                          type="button"
                          className="adm-btn adm-btn-primary adm-btn-sm"
                          disabled={saving}
                          onClick={handleConfirmCustom}
                        >
                          {saving ? 'Saving...' : `Save / Done (${selectedNewIds.length})`}
                        </button>
                      </div>
                    </>
                  ) : null}
                </>
              ) : null}

              {error ? <div className="loc-sel-error">{error}</div> : null}
            </div>
          ) : null}
        </div>
      ) : (
        <div className="loc-picker-hint" style={{ marginTop: 6 }}>
          This item is already assigned to all active locations.
        </div>
      )}
    </AdminModal>
  );
}
