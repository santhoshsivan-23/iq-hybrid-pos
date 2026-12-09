import React, { useEffect, useRef, useState } from 'react';
import {
  FiAlertTriangle,
  FiBox,
  FiCalendar,
  FiCheckCircle,
  FiClock,
  FiCopy,
  FiDollarSign,
  FiDownload,
  FiEdit2,
  FiFileText,
  FiFolder,
  FiHash,
  FiImage,
  FiLayers,
  FiPackage,
  FiPlus,
  FiSave,
  FiSearch,
  FiSliders,
  FiTag,
  FiTrash2,
  FiUpload,
  FiUploadCloud,
  FiX,
} from 'react-icons/fi';
import { ADMIN_API_BASE, AdminApi, AdminSession, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminDatePicker,
  AdminModal,
  AdminPagination,
  AdminSelect,
  AdminSwitch,
  EditingLocationBanner,
  LocationAddSelectorModal,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import ProductExcelBulkModal from '../components/ProductExcelBulkModal';
import './ProductsPage.css';

const PRODUCT_TYPES = [
  { value: 'normal', label: 'Product', hint: 'A single item with one price.' },
  { value: 'combo', label: 'Combo Product', hint: 'A bundle sold at its own price.' },
];

const WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const WEEKDAY_ALIASES = {
  mon: 'Mon', monday: 'Mon', '1': 'Mon',
  tue: 'Tue', tues: 'Tue', tuesday: 'Tue', '2': 'Tue',
  wed: 'Wed', weds: 'Wed', wednesday: 'Wed', '3': 'Wed',
  thu: 'Thu', thur: 'Thu', thurs: 'Thu', thursday: 'Thu', '4': 'Thu',
  fri: 'Fri', friday: 'Fri', '5': 'Fri',
  sat: 'Sat', saturday: 'Sat', '6': 'Sat',
  sun: 'Sun', sunday: 'Sun', '7': 'Sun', '0': 'Sun',
};

function normalizeDaysList(raw) {
  if (!raw) return [];
  const tokens = Array.isArray(raw) ? raw : String(raw).split(/[,;|]+/);
  const set = new Set();
  tokens.forEach((tok) => {
    const mapped = WEEKDAY_ALIASES[String(tok || '').trim().toLowerCase()];
    if (mapped) set.add(mapped);
  });
  return WEEKDAYS.filter((d) => set.has(d));
}

function normalizeDaysCsv(raw) {
  const list = normalizeDaysList(raw);
  return list.length ? list.join(',') : null;
}

function toYmdValue(raw) {
  if (!raw) return '';
  const m = String(raw).trim().match(/^(\d{4}-\d{2}-\d{2})/);
  return m ? m[1] : '';
}

function toTimeInputValue(raw) {
  if (!raw) return '';
  const m = String(raw).trim().match(/^(\d{1,2}):(\d{2})/);
  if (!m) return '';
  return `${m[1].padStart(2, '0')}:${m[2]}`;
}

function parseCsvLine(line) {
  const out = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i];
    if (inQuotes) {
      if (ch === '"' && line[i + 1] === '"') {
        cur += '"';
        i += 1;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cur += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      out.push(cur);
      cur = '';
    } else {
      cur += ch;
    }
  }
  out.push(cur);
  return out.map((v) => v.trim());
}

function parseBulkCsvRows(csvText, bulkType, categories) {
  const lines = String(csvText || '')
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    .split('\n')
    .filter((l) => l.trim() !== '');
  if (lines.length < 2) return [];

  const headers = parseCsvLine(lines[0]).map((h) => h.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, ''));
  const catByName = new Map(categories.map((c) => [String(c.name || '').trim().toLowerCase(), String(c.id)]));

  const imported = [];
  for (let r = 1; r < lines.length; r += 1) {
    const cols = parseCsvLine(lines[r]);
    const rec = {};
    headers.forEach((h, idx) => {
      if (h) rec[h] = cols[idx] ?? '';
    });
    const draft = emptyProduct(bulkType);
    draft.name = rec.name || rec.product_name || '';
    draft.price = rec.price || '';
    draft.subtitle = rec.subtitle || '';
    draft.sku = rec.sku || '';
    draft.brand = rec.brand || '';

    const rawCatId = rec.category_id || '';
    const rawCatName = (rec.category || rec.category_name || '').trim().toLowerCase();
    draft.category_id = rawCatId ? String(rawCatId) : (catByName.get(rawCatName) || '');

    const rawTrack = String(rec.track_stock || '').trim().toLowerCase();
    const isTracked = rawTrack === 'true' || rawTrack === '1' || rawTrack === 'yes';
    draft.track_stock = isTracked ? 'true' : 'false';
    draft.stock = isTracked ? (rec.stock || '0') : '';
    const rawLabel = String(
      rec.label_printer_enabled ?? rec.label_printer ?? rec.enable_label ?? '',
    )
      .trim()
      .toLowerCase();
    const isLabelEnabled =
      rawLabel === 'enable' ||
      rawLabel === 'enabled' ||
      rawLabel === 'true' ||
      rawLabel === '1' ||
      rawLabel === 'yes';
    draft.label_printer_enabled = isLabelEnabled ? 'true' : 'false';
    draft.status = String(rec.status || '').trim().toLowerCase() === 'inactive' ? 'Inactive' : 'Active';
    draft.stock_status = String(rec.stock_status || '').trim().toLowerCase() === 'outofstock' ? 'OutOfStock' : 'InStock';

    draft.serving_start_date = toYmdValue(rec.serving_start_date);
    draft.serving_end_date = toYmdValue(rec.serving_end_date);
    draft.serving_start_time = toTimeInputValue(rec.serving_start_time);
    draft.serving_end_time = toTimeInputValue(rec.serving_end_time);
    draft.serving_days = normalizeDaysList(rec.serving_days).join(',');
    draft.serving_sequence = rec.serving_sequence ? String(rec.serving_sequence).trim() : '';

    imported.push(draft);
  }
  return imported;
}

function normalizeImageUrl(url) {
  if (!url) return '';
  const str = String(url).trim();
  if (!str) return '';
  const m = str.match(/\/uploads\/[^?#\s]+/);
  return m ? m[0] : str;
}

function resolveImgSrc(url) {
  const norm = normalizeImageUrl(url);
  if (!norm) return '';
  if (norm.startsWith('http://') || norm.startsWith('https://') || norm.startsWith('data:')) return norm;
  return `${ADMIN_API_BASE}${norm.startsWith('/') ? '' : '/'}${norm}`;
}

function emptyProduct(productType = 'normal') {
  return {
    name: '',
    price: '',
    category_id: '',
    subtitle: '',
    sku: '',
    brand: '',
    track_stock: 'false',
    label_printer_enabled: 'false',
    stock: '',
    status: 'Active',
    stock_status: 'InStock',
    image_url: '',
    product_type: productType === 'combo' ? 'combo' : 'normal',
    combo_item_ids: [],
    _combo_items: [],
    serving_start_date: '',
    serving_end_date: '',
    serving_start_time: '',
    serving_end_time: '',
    serving_days: '',
    serving_sequence: '',
    _uploading: 0,
  };
}

function fromApiProduct(row) {
  const isTracked =
    row.track_stock === true || row.track_stock === 1 || row.track_stock === '1' || row.track_stock === 'true';
  const isLabelEnabled =
    row.label_printer_enabled === true ||
    row.label_printer_enabled === 1 ||
    row.label_printer_enabled === '1' ||
    row.label_printer_enabled === 'true';
  const comboItems = (row.combo_items || []).map((ci) => ({
    id: ci.id,
    name: ci.name,
    price: ci.price,
    category_name: ci.category_name || '',
  }));
  return {
    name: row.name || '',
    price: row.price === null || row.price === undefined ? '' : String(row.price),
    category_id: row.category_id === null || row.category_id === undefined ? '' : String(row.category_id),
    subtitle: row.subtitle || '',
    sku: row.sku || '',
    brand: row.brand || '',
    track_stock: isTracked ? 'true' : 'false',
    label_printer_enabled: isLabelEnabled ? 'true' : 'false',
    stock: isTracked && row.stock !== null && row.stock !== undefined ? String(row.stock) : '',
    status: row.status === 'Inactive' ? 'Inactive' : 'Active',
    stock_status: row.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock',
    image_url: normalizeImageUrl(row.image_url || ''),
    product_type: row.product_type === 'combo' ? 'combo' : 'normal',
    combo_item_ids: comboItems.map((c) => c.id),
    _combo_items: comboItems,
    serving_start_date: toYmdValue(row.serving_start_date),
    serving_end_date: toYmdValue(row.serving_end_date),
    serving_start_time: toTimeInputValue(row.serving_start_time),
    serving_end_time: toTimeInputValue(row.serving_end_time),
    serving_days: normalizeDaysList(row.serving_days).join(','),
    serving_sequence:
      row.serving_sequence === null || row.serving_sequence === undefined ? '' : String(row.serving_sequence),
    _uploading: 0,
  };
}

function validateProductDraft(d) {
  const errors = [];
  if (!String(d.name || '').trim()) errors.push('Product name is required.');
  const priceText = String(d.price ?? '').trim();
  if (priceText === '' || Number.isNaN(parseFloat(priceText))) {
    errors.push('Valid price is required.');
  } else if (parseFloat(priceText) < 0) {
    errors.push('Price cannot be negative.');
  }
  const isTracked = d.track_stock === true || d.track_stock === 'true';
  const stockText = String(d.stock ?? '').trim();
  if (isTracked) {
    if (stockText === '') errors.push('Stock quantity is required when stock tracking is enabled.');
    else if (Number.isNaN(parseInt(stockText, 10)) || parseInt(stockText, 10) < 0) {
      errors.push('Stock must be a whole number of zero or more.');
    }
  }
  if ((d._uploading || 0) > 0) errors.push('Image is still uploading — please wait a moment.');
  if (d.product_type === 'combo' && !(d.combo_item_ids || []).length) {
    errors.push('Select at least one product for the combo.');
  }
  const sDate = String(d.serving_start_date || '').trim();
  const eDate = String(d.serving_end_date || '').trim();
  if (sDate && eDate && sDate > eDate) {
    errors.push('Serving end date cannot be earlier than serving start date.');
  }
  const seqStr = String(d.serving_sequence ?? '').trim();
  if (seqStr !== '' && (!/^-?\d+$/.test(seqStr) || parseInt(seqStr, 10) < 0)) {
    errors.push('Serving sequence must be a whole number of zero or more.');
  }
  return errors;
}

function toProductPayload(d) {
  const isTracked = d.track_stock === true || d.track_stock === 'true';
  const isLabelEnabled =
    d.label_printer_enabled === true ||
    d.label_printer_enabled === 'true' ||
    d.label_printer_enabled === 1 ||
    d.label_printer_enabled === '1';
  const seqStr = String(d.serving_sequence ?? '').trim();
  const body = {
    name: String(d.name || '').trim(),
    subtitle: String(d.subtitle || '').trim() || null,
    category_id: d.category_id === '' || d.category_id == null ? null : parseInt(d.category_id, 10),
    sku: String(d.sku || '').trim() || null,
    brand: String(d.brand || '').trim() || null,
    price: parseFloat(d.price),
    track_stock: isTracked,
    label_printer_enabled: isLabelEnabled ? 1 : 0,
    stock: isTracked ? Math.max(0, parseInt(d.stock, 10) || 0) : 0,
    status: d.status === 'Inactive' ? 'Inactive' : 'Active',
    stock_status: d.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock',
    image_url: String(d.image_url || '').trim() || null,
    product_type: d.product_type === 'combo' ? 'combo' : 'normal',
    serving_start_date: String(d.serving_start_date || '').trim() || null,
    serving_end_date: String(d.serving_end_date || '').trim() || null,
    serving_start_time: String(d.serving_start_time || '').trim() || null,
    serving_end_time: String(d.serving_end_time || '').trim() || null,
    serving_days: normalizeDaysCsv(d.serving_days),
    serving_sequence: seqStr === '' ? null : parseInt(seqStr, 10),
  };
  if (body.product_type === 'combo') {
    body.combo_item_ids = (d.combo_item_ids || []).map((id) => parseInt(id, 10)).filter((id) => !Number.isNaN(id));
  }
  return body;
}

function masterFieldsSnapshot(payload = {}) {
  const comboIds = Array.isArray(payload.combo_item_ids)
    ? payload.combo_item_ids
        .map(Number)
        .filter((n) => !Number.isNaN(n))
        .sort((a, b) => a - b)
    : [];
  return JSON.stringify({
    name: payload.name || '',
    subtitle: payload.subtitle || null,
    category_id: payload.category_id || null,
    sku: payload.sku || null,
    brand: payload.brand || null,
    label_printer_enabled: payload.label_printer_enabled ? 1 : 0,
    image_url: payload.image_url || null,
    product_type: payload.product_type === 'combo' ? 'combo' : 'normal',
    combo_item_ids: comboIds,
  });
}

async function uploadProductImageFile(file) {
  const fd = new FormData();
  fd.append('image', file);
  const token = AdminSession.token();
  const res = await fetch(`${ADMIN_API_BASE}/api/upload`, {
    method: 'POST',
    headers: token ? { Authorization: `Bearer ${token}` } : {},
    body: fd,
  });
  const payload = await res.json().catch(() => {
    throw new Error(`Upload failed (HTTP ${res.status})`);
  });
  if (!payload || payload.success === false) {
    throw new Error(payload?.message || 'Image upload failed.');
  }
  return payload.path || normalizeImageUrl(payload.imageUrl) || '';
}

export default function ProductsPage() {
  const { toast, confirm } = useAdminFeedback();
  const { locations, activeLocations, version: locVersion, writeLocationId } = useAdminLocation();

  const [products, setProducts] = useState([]);
  const [categories, setCategories] = useState([]);
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [categoryId, setCategoryId] = useState('');
  const [loading, setLoading] = useState(true);
  const [counts, setCounts] = useState({ total: 0, normal: '…', combo: '…' });
  const limit = 20;

  // Single modal & multi-location edit/add selectors
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
  const [editingProductLoc, setEditingProductLoc] = useState(null);
  const [addingProductLocIds, setAddingProductLocIds] = useState(null);
  const [locationIds, setLocationIds] = useState([]);
  const [initialMasterJson, setInitialMasterJson] = useState('');
  const [addLocSelectorOpen, setAddLocSelectorOpen] = useState(false);
  const [editLocSelectorProduct, setEditLocSelectorProduct] = useState(null);
  const [draft, setDraft] = useState(() => emptyProduct('normal'));
  const [localPreview, setLocalPreview] = useState('');
  const [modalErrs, setModalErrs] = useState([]);
  const [saving, setSaving] = useState(false);
  const [comboQuery, setComboQuery] = useState('');
  const [comboResults, setComboResults] = useState([]);

  // Bulk modals
  const csvInputRef = useRef(null);
  const [bulkTypeOpen, setBulkTypeOpen] = useState(false);
  const [bulkOpen, setBulkOpen] = useState(false);
  const [bulkType, setBulkType] = useState('normal');
  const [bulkRows, setBulkRows] = useState([]);
  const [bulkLocationIds, setBulkLocationIds] = useState([]);
  const [bulkUploading, setBulkUploading] = useState(false);
  const [bulkProgress, setBulkProgress] = useState({ show: false, done: 0, total: 0 });
  const [bulkErrModal, setBulkErrModal] = useState({ open: false, problems: [] });
  const [excelUploadOpen, setExcelUploadOpen] = useState(false);

  const load = async (targetPage = page, targetCat = categoryId, targetSearch = search) => {
    setLoading(true);
    try {
      const catParam = targetCat ? encodeURIComponent(targetCat) : 'all';
      let url = `/api/category-products?category_id=${catParam}&page=${targetPage}&limit=${limit}`;
      if (targetSearch.trim()) url += `&search=${encodeURIComponent(targetSearch.trim())}`;
      const res = await AdminApi.get(url);
      setCategories(res.categories || []);
      setProducts(res.products || []);
      const pg = res.pagination || {};
      setTotal(pg.total || 0);
      setTotalPages(pg.totalPages || 1);
      setCounts((prev) => ({
        ...prev,
        total: res.stats?.totalProducts ?? pg.total ?? 0,
      }));

      Promise.all([
        AdminApi.get('/api/products?page=1&limit=1&product_type=normal'),
        AdminApi.get('/api/products?page=1&limit=1&product_type=combo'),
      ])
        .then(([nRes, cRes]) => {
          setCounts((prev) => ({
            ...prev,
            normal: nRes.pagination ? nRes.pagination.total : '—',
            combo: cRes.pagination ? cRes.pagination.total : '—',
          }));
        })
        .catch(() => {});
    } catch (err) {
      toast(err.message || 'Could not load products.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const t = setTimeout(() => {
      load(page, categoryId, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, categoryId, search, locVersion]);

  useEffect(() => {
    if (!modalOpen || draft.product_type !== 'combo' || !comboQuery.trim()) {
      setComboResults([]);
      return;
    }
    const t = setTimeout(() => {
      AdminApi.get(
        `/api/products?page=1&limit=20&product_type_not=combo&search=${encodeURIComponent(comboQuery.trim())}`,
        editingProductLoc ? { locationId: editingProductLoc.id } : undefined
      )
        .then((res) => setComboResults(res.products || []))
        .catch(() => {});
    }, 250);
    return () => clearTimeout(t);
  }, [modalOpen, draft.product_type, comboQuery, editingProductLoc]);

  const openProductFormForLocation = (p = null, locationObj = null, preselectedAddLocIds = null) => {
    setModalErrs([]);
    setComboQuery('');
    setComboResults([]);
    setLocalPreview('');
    const locObj = locationObj || null;
    const preLocs =
      !p && !locObj && Array.isArray(preselectedAddLocIds) && preselectedAddLocIds.length > 0
        ? preselectedAddLocIds.slice()
        : null;
    setEditingProductLoc(locObj);
    setAddingProductLocIds(preLocs);

    if (p) {
      const eff = locObj ? getEffectiveValuesForLocation(p, locObj.id) : p;
      const nextDraft = fromApiProduct(eff);
      if (p.combo_items && (!nextDraft.combo_item_ids || nextDraft.combo_item_ids.length === 0)) {
        const ci = p.combo_items.map((item) => ({
          id: item.id,
          name: item.name,
          price: item.price,
          category_name: item.category_name || '',
        }));
        nextDraft._combo_items = ci;
        nextDraft.combo_item_ids = ci.map((item) => item.id);
      }
      setEditingId(p.id);
      setDraft(nextDraft);
      setInitialMasterJson(locObj ? masterFieldsSnapshot(toProductPayload(nextDraft)) : '');
      setLocationIds(
        Array.isArray(p.location_ids)
          ? p.location_ids
          : p.location_id
            ? [p.location_id]
            : writeLocationId
              ? [writeLocationId]
              : []
      );
    } else {
      setEditingId(null);
      setDraft(emptyProduct('normal'));
      setInitialMasterJson('');
      setLocationIds(preLocs || (writeLocationId ? [writeLocationId] : []));
    }
    setModalOpen(true);
  };

  const openSingleModal = (p = null) => {
    if (!p) {
      setAddLocSelectorOpen(true);
      return;
    }
    setEditLocSelectorProduct(p);
  };

  const handleSingleImagePick = async (file) => {
    if (!file) return;
    const reader = new FileReader();
    reader.onload = (ev) => setLocalPreview(String(ev.target?.result || ''));
    reader.readAsDataURL(file);
    setDraft((prev) => ({ ...prev, _uploading: (prev._uploading || 0) + 1 }));
    try {
      const path = await uploadProductImageFile(file);
      setDraft((prev) => ({
        ...prev,
        image_url: path,
        _uploading: Math.max(0, (prev._uploading || 1) - 1),
      }));
      setLocalPreview('');
      toast('Image uploaded.', 'success');
    } catch (err) {
      setLocalPreview('');
      setDraft((prev) => ({
        ...prev,
        image_url: '',
        _uploading: Math.max(0, (prev._uploading || 1) - 1),
      }));
      toast(err.message || 'Image upload failed.', 'error');
    }
  };

  const handleSaveSingle = async (e) => {
    e?.preventDefault();
    const errs = validateProductDraft(draft);
    const chosenLocs = addingProductLocIds?.length ? addingProductLocIds : locationIds;
    if (!editingProductLoc && (!chosenLocs || chosenLocs.length === 0)) {
      errs.push('Please select at least one business location.');
    }
    if (errs.length) {
      setModalErrs(errs);
      return;
    }
    setModalErrs([]);
    setSaving(true);
    try {
      const fullPayload = toProductPayload(draft);
      let payload = fullPayload;
      let reqOpts;
      if (editingId && editingProductLoc) {
        if (masterFieldsSnapshot(fullPayload) !== initialMasterJson) {
          payload = {
            ...fullPayload,
            edit_scope: 'location',
            location_id: editingProductLoc.id,
            update_master: true,
          };
        } else {
          payload = {
            edit_scope: 'location',
            location_id: editingProductLoc.id,
            price: fullPayload.price,
            stock: fullPayload.stock,
            track_stock: fullPayload.track_stock,
            stock_status: fullPayload.stock_status,
            status: fullPayload.status,
            serving_start_date: fullPayload.serving_start_date,
            serving_end_date: fullPayload.serving_end_date,
            serving_start_time: fullPayload.serving_start_time,
            serving_end_time: fullPayload.serving_end_time,
            serving_days: fullPayload.serving_days,
            serving_sequence: fullPayload.serving_sequence,
          };
        }
        reqOpts = { locationId: editingProductLoc.id };
      } else {
        payload = {
          ...fullPayload,
          location_ids: chosenLocs,
        };
      }

      if (editingId) {
        await AdminApi.put(`/api/products/${editingId}`, payload, reqOpts);
        toast('Product updated.', 'success');
      } else {
        await AdminApi.post('/api/products', payload);
        toast('Product created.', 'success');
      }
      setModalOpen(false);
      setEditingProductLoc(null);
      setAddingProductLocIds(null);
      await load(page, categoryId, search);
    } catch (err) {
      setModalErrs([err.message || 'Failed to save product.']);
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (p) => {
    const ok = await confirm({
      title: 'Delete Product?',
      itemName: p.name,
      message: 'This product will be removed from POS & Smart Ordering menus. Past order records remain unchanged.',
      confirmLabel: 'Delete Product',
      danger: true,
    });
    if (!ok) return;
    try {
      const pLocId = p.location_id || (Array.isArray(p.location_ids) && p.location_ids[0]);
      await AdminApi.del(
        `/api/products/${p.id}`,
        pLocId ? { locationId: pLocId } : undefined
      );
      toast('Product deleted.', 'success');
      await load(page, categoryId, search);
    } catch (err) {
      toast(err.message || 'Failed to delete product.', 'error');
    }
  };

  // Bulk handlers
  const startBulkGrid = (type) => {
    setBulkType(type);
    setBulkRows([emptyProduct(type), emptyProduct(type), emptyProduct(type)]);
    setBulkLocationIds(writeLocationId ? [writeLocationId] : []);
    setBulkProgress({ show: false, done: 0, total: 0 });
    setBulkTypeOpen(false);
    setBulkOpen(true);
  };

  const uploadBulkRows = async () => {
    if (bulkUploading) return;
    if (!bulkRows.length) return toast('Add at least one row before uploading.', 'error');
    const chosenBulkLocs =
      bulkLocationIds.length > 0 ? bulkLocationIds : writeLocationId ? [writeLocationId] : [];
    if (chosenBulkLocs.length === 0) {
      return toast('Select at least one business location before uploading.', 'error');
    }
    if (bulkRows.some((r) => (r._uploading || 0) > 0)) {
      return toast('One or more images are still uploading. Wait a moment.', 'error');
    }
    const problems = [];
    bulkRows.forEach((row, index) => {
      const errs = validateProductDraft(row);
      if (errs.length) problems.push({ index, errors: errs });
    });
    if (problems.length) {
      setBulkErrModal({ open: true, problems });
      return;
    }

    setBulkUploading(true);
    const totalCount = bulkRows.length;
    setBulkProgress({ show: true, done: 0, total: totalCount });

    const payloads = bulkRows.map((row) => ({
      ...toProductPayload(row),
      location_ids: chosenBulkLocs,
    }));
    let failedIndices = [];
    let succeededCount = 0;

    try {
      const bulkRes = await AdminApi.post('/api/products/bulk', { products: payloads });
      const results = Array.isArray(bulkRes?.results) ? bulkRes.results : [];
      results.forEach((r) => {
        if (!r.success) {
          failedIndices.push({ index: r.index, message: r.message || 'Failed to create product.' });
        }
      });
      succeededCount =
        bulkRes?.created_count !== undefined
          ? bulkRes.created_count
          : totalCount - failedIndices.length;
      setBulkProgress({ show: true, done: totalCount, total: totalCount });
    } catch (bulkErr) {
      // If bulk endpoint returned 400 with per-row results or 404 on older servers, handle appropriately
      const msg = String(bulkErr?.message || '');
      if (msg.includes('404')) {
        let done = 0;
        const BATCH = 5;
        for (let i = 0; i < totalCount; i += BATCH) {
          const slice = payloads.slice(i, i + BATCH);
          await Promise.all(
            slice.map(async (payload, offset) => {
              const idx = i + offset;
              try {
                await AdminApi.post('/api/products', payload);
              } catch (err) {
                failedIndices.push({ index: idx, message: err.message });
              } finally {
                done += 1;
                setBulkProgress({ show: true, done, total: totalCount });
              }
            }),
          );
        }
        succeededCount = totalCount - failedIndices.length;
      } else {
        setBulkUploading(false);
        setBulkProgress({ show: false, done: 0, total: 0 });
        toast(msg || 'Bulk upload failed.', 'error');
        return;
      }
    }

    setBulkUploading(false);
    if (!failedIndices.length) {
      toast(`${succeededCount} products uploaded.`, 'success');
      setBulkOpen(false);
      setPage(1);
      await load(1, categoryId, search);
    } else {
      toast(`${succeededCount} uploaded, ${failedIndices.length} failed.`, 'error');
      const keep = failedIndices.map((f) => ({ ...bulkRows[f.index], _error: f.message }));
      setBulkRows(keep);
      load(1, categoryId, search);
    }
  };

  const handleBulkCsvPick = async (file) => {
    if (!file) return;
    try {
      const text = await file.text();
      const parsed = parseBulkCsvRows(text, bulkType, categories);
      if (!parsed.length) {
        toast('CSV file is empty or missing data rows.', 'error');
        return;
      }
      setBulkRows(parsed);
      toast(`Loaded ${parsed.length} row(s) from CSV.`, 'success');
    } catch (err) {
      toast(err.message || 'Could not read CSV file.', 'error');
    } finally {
      if (csvInputRef.current) csvInputRef.current.value = '';
    }
  };

  const downloadSampleCsv = () => {
    const headers = [
      'name',
      'price',
      'category',
      'sku',
      'subtitle',
      'brand',
      'track_stock',
      'stock',
      'status',
      'stock_status',
      'serving_start_date',
      'serving_end_date',
      'serving_start_time',
      'serving_end_time',
      'serving_days',
      'serving_sequence',
      'label_printer',
    ].join(',');
    const row1 = [
      '"Masala Dosa"',
      '120',
      'Breakfast',
      'DOSA-01',
      '"Morning Special"',
      'House',
      'false',
      '',
      'Active',
      'InStock',
      '2026-11-01',
      '2026-12-31',
      '07:00',
      '11:30',
      '"Mon,Tue,Wed,Thu,Fri"',
      '1',
      'enable',
    ].join(',');
    const row2 = [
      '"Filter Coffee"',
      '45',
      'Beverages',
      'COF-01',
      '"Fresh brew"',
      'House',
      'false',
      '',
      'Active',
      'InStock',
      '',
      '',
      '',
      '',
      '',
      '',
      '',
    ].join(',');
    const blob = new Blob([[headers, row1, row2].join('\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `bulk_products_${bulkType}_sample.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const activePreviewImg = localPreview || (draft.image_url ? resolveImgSrc(draft.image_url) : '');

  return (
    <div className="prd-page">
      <header className="prd-header">
        <div className="prd-header-left">
          <div className="prd-header-icon">
            <FiPackage />
          </div>
          <div>
            <h1>Product Inventory</h1>
            <p>Products and combo products. Assign modifiers centrally under Modifier Sets.</p>
          </div>
        </div>
        <div className="prd-header-actions">
          <button
            type="button"
            className="adm-btn adm-btn-secondary prd-excel-btn"
            onClick={() => setExcelUploadOpen(true)}
          >
            <FiFileText /> Add Bulk Product using Excel
          </button>
          <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setBulkTypeOpen(true)}>
            <FiLayers /> Bulk Add
          </button>
          <button type="button" className="adm-btn adm-btn-primary" onClick={() => openSingleModal(null)}>
            <FiPlus /> Add Product
          </button>
        </div>
      </header>

      <section className="prd-stats-grid">
        <div className="prd-stat-card">
          <div>
            <p>Total Products</p>
            <h2>{counts.total}</h2>
          </div>
          <div className="prd-stat-icon green">
            <FiBox />
          </div>
        </div>
        <div className="prd-stat-card">
          <div>
            <p>Normal</p>
            <h2 style={{ color: '#16833b' }}>{counts.normal}</h2>
          </div>
          <div className="prd-stat-icon blue">
            <FiTag />
          </div>
        </div>
        <div className="prd-stat-card">
          <div>
            <p>Combo</p>
            <h2 style={{ color: '#9333ea' }}>{counts.combo}</h2>
          </div>
          <div className="prd-stat-icon purple">
            <FiLayers />
          </div>
        </div>
      </section>

      <section className="prd-card">
        <div className="prd-card-header">
          <div className="prd-card-title">
            <div className="prd-title-icon">
              <FiPackage />
            </div>
            <span>Products</span>
          </div>
          <div className="prd-filters">
            <select
              className="prd-cat-select"
              value={categoryId}
              onChange={(e) => {
                setCategoryId(e.target.value);
                setPage(1);
              }}
            >
              <option value="">All Categories</option>
              {categories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} {c.product_count !== undefined ? `(${c.product_count})` : ''}
                </option>
              ))}
            </select>

            <div className="prd-search-wrap">
              <FiSearch />
              <input
                type="text"
                className="prd-search-input"
                placeholder="Search name, SKU or barcode..."
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>
          </div>
        </div>

        <div className="prd-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>Loading products…</div>
          ) : !products.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              No products found. Click <strong>Add Product</strong> or <strong>Bulk Add</strong> to create one.
            </div>
          ) : (
            <table className="prd-table">
              <thead>
                <tr>
                  <th>Product</th>
                  <th>Type</th>
                  <th>Category</th>
                  <th>Price</th>
                  <th>Stock</th>
                  <th>Availability</th>
                  <th>Status</th>
                  <th style={{ textAlign: 'right' }}>Actions</th>
                </tr>
              </thead>
              <tbody>
                {products.map((p) => {
                  const outOfStock = p.stock_status === 'OutOfStock';
                  const isTracked =
                    p.track_stock === true ||
                    p.track_stock === 1 ||
                    p.track_stock === '1' ||
                    p.track_stock === 'true';
                  const isLabelEnabled =
                    p.label_printer_enabled === true ||
                    p.label_printer_enabled === 1 ||
                    p.label_printer_enabled === '1' ||
                    p.label_printer_enabled === 'true';
                  const stockQty = p.stock != null ? parseInt(p.stock, 10) : 0;
                  const rowCls = p.product_type === 'combo' ? 'is-combo' : '';
                  const typeBadgeCls = p.product_type === 'combo' ? 'adm-badge-blue' : 'adm-badge-gray';

                  return (
                    <tr key={p.id} className={rowCls}>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
                          <div className="prd-thumb">
                            {p.image_url ? (
                              <img src={resolveImgSrc(p.image_url)} alt="" />
                            ) : (
                              <FiImage size={17} />
                            )}
                          </div>
                          <div>
                            <div style={{ fontWeight: 700, color: '#111827' }}>{p.name}</div>
                            {p.sku ? <div style={{ fontSize: 11, color: '#94a3b8' }}>SKU: {p.sku}</div> : null}
                            {(p.locations || p.location_ids) ? (
                              <div style={{ marginTop: 4 }}>
                                <LocationBadges item={p} maxVisible={2} />
                              </div>
                            ) : null}
                          </div>
                        </div>
                      </td>
                      <td>
                        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
                          <span className={`adm-badge ${typeBadgeCls}`}>
                            {p.product_type === 'combo' ? 'Combo' : 'Product'}
                          </span>
                          {isLabelEnabled ? (
                            <span className="adm-badge adm-badge-blue" title="USB Label Printing Enabled">
                              Label ON
                            </span>
                          ) : null}
                        </div>
                      </td>
                      <td>{p.category_name || '—'}</td>
                      <td>
                        <strong>₹{Number(p.price || 0).toFixed(2)}</strong>
                      </td>
                      <td>
                        {isTracked ? (
                          stockQty <= 0 || outOfStock ? (
                            <span className="adm-badge adm-badge-red">
                              <span className="adm-status-dot" /> 0 in stock
                            </span>
                          ) : stockQty <= 5 ? (
                            <span className="adm-badge adm-badge-amber">
                              <span className="adm-status-dot" /> {stockQty} left (low)
                            </span>
                          ) : (
                            <span className="adm-badge adm-badge-green">
                              <span className="adm-status-dot" /> {stockQty} in stock
                            </span>
                          )
                        ) : (
                          <span className="adm-badge adm-badge-gray">∞ Unlimited</span>
                        )}
                      </td>
                      <td>
                        <span className={`adm-badge ${outOfStock ? 'adm-badge-red' : 'adm-badge-green'}`}>
                          <span className="adm-status-dot" />
                          {outOfStock ? 'Out of Stock' : 'In Stock'}
                        </span>
                      </td>
                      <td>
                        <span className={`adm-badge ${p.status === 'Inactive' ? 'adm-badge-gray' : 'adm-badge-green'}`}>
                          <span className="adm-status-dot" />
                          {p.status === 'Inactive' ? 'Inactive' : 'Active'}
                        </span>
                      </td>
                      <td>
                        <div className="adm-act-group">
                          <button
                            type="button"
                            className="adm-act-btn edit"
                            onClick={() => openSingleModal(p)}
                          >
                            <FiEdit2 /> Edit
                          </button>
                          <button
                            type="button"
                            className="adm-act-btn delete"
                            onClick={() => handleDelete(p)}
                          >
                            <FiTrash2 /> Delete
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={total}
          limit={limit}
          label="products"
          onPageChange={setPage}
        />
      </section>

      {/* MODAL 1: ADD / EDIT PRODUCT */}
      <AdminModal
        open={modalOpen}
        onClose={() => {
          setModalOpen(false);
          setEditingProductLoc(null);
          setAddingProductLocIds(null);
        }}
        title={
          editingId
            ? `Edit Product${editingProductLoc ? ` — ${editingProductLoc.name}` : ''}`
            : 'Add Product'
        }
        subtitle="Changes publish to POS & Smart Ordering menus immediately."
        icon={<FiPackage />}
        iconColor="green"
        size="lg"
        footer={
          <>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => {
                setModalOpen(false);
                setEditingProductLoc(null);
                setAddingProductLocIds(null);
              }}
            >
              <FiX />
              <span>Cancel</span>
            </button>
            <button type="button" className="adm-btn adm-btn-primary" disabled={saving} onClick={handleSaveSingle}>
              <FiSave />
              <span>{saving ? 'Saving…' : editingId ? 'Save Changes' : 'Save Product'}</span>
            </button>
          </>
        }
      >
        <form onSubmit={handleSaveSingle}>
          {modalErrs.length > 0 ? (
            <div className="adm-alert-error">
              {modalErrs.map((m, i) => (
                <div key={i}>{m}</div>
              ))}
            </div>
          ) : null}

          {addingProductLocIds && addingProductLocIds.length > 0 ? (
            (() => {
              const isAll =
                activeLocations.length > 0 &&
                activeLocations.every((l) => addingProductLocIds.includes(Number(l.id)));
              const names = addingProductLocIds
                .map((id) => {
                  const found = locations.find((l) => Number(l.id) === Number(id));
                  return found ? found.name : `Location #${id}`;
                })
                .join(', ');
              const headline =
                isAll && activeLocations.length > 1
                  ? `All Locations (${addingProductLocIds.length})`
                  : names;
              return (
                <div className="loc-add-summary-banner">
                  <div>
                    <strong>Selected Location{addingProductLocIds.length > 1 ? 's' : ''}:</strong>{' '}
                    {headline}
                    {isAll && activeLocations.length > 1 ? (
                      <div style={{ fontSize: 11.5, color: '#15803d', marginTop: 2 }}>{names}</div>
                    ) : null}
                  </div>
                  <button
                    type="button"
                    className="adm-btn adm-btn-secondary adm-btn-sm"
                    onClick={() => setAddLocSelectorOpen(true)}
                  >
                    Change
                  </button>
                </div>
              );
            })()
          ) : editingProductLoc ? (
            <EditingLocationBanner
              location={editingProductLoc}
              subtitle="Per-location pricing, stock & schedule save here; name/category/SKU/brand/image sync across assigned branches."
            />
          ) : (
            <div className="adm-modal-section">
              <LocationPicker
                mode="multi"
                includeInactive={Boolean(editingId)}
                selectedIds={locationIds}
                onChange={setLocationIds}
                label="Visible in Locations *"
              />
            </div>
          )}

          <div className="prd-type-grid">
            {PRODUCT_TYPES.map((t) => {
              const Icon = t.value === 'combo' ? FiLayers : FiBox;
              const active = draft.product_type === t.value;
              return (
                <button
                  key={t.value}
                  type="button"
                  className={`prd-type-btn ${active ? 'on' : ''}`}
                  onClick={() => setDraft((p) => ({ ...p, product_type: t.value }))}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    <span
                      style={{
                        width: 28,
                        height: 28,
                        borderRadius: 8,
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        background: active ? '#16a34a' : '#dcfce7',
                        color: active ? '#ffffff' : '#16a34a',
                        fontSize: 14,
                        flexShrink: 0,
                      }}
                    >
                      <Icon />
                    </span>
                    <strong style={{ fontSize: 13.5, color: '#111827' }}>{t.label}</strong>
                  </div>
                  <span style={{ fontSize: 11.8, color: '#6b7280' }}>{t.hint}</span>
                </button>
              );
            })}
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiTag /> Product Details &amp; Category
            </div>

            <div className="prd-field-grid">
              <div className="adm-field">
                <label className="adm-label"><FiTag /> Product Name *</label>
                <input
                  className="adm-input"
                  placeholder="Chicken Biryani"
                  value={draft.name}
                  onChange={(e) => setDraft((p) => ({ ...p, name: e.target.value }))}
                  required
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiDollarSign /> Price *</label>
                <input
                  className="adm-input"
                  type="number"
                  step="0.01"
                  min="0"
                  placeholder="0.00"
                  value={draft.price}
                  onChange={(e) => setDraft((p) => ({ ...p, price: e.target.value }))}
                  required
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiFolder /> Category</label>
                <AdminSelect
                  value={draft.category_id}
                  onChange={(val) => setDraft((p) => ({ ...p, category_id: val }))}
                  options={[
                    { value: '', label: 'No category' },
                    ...categories.map((c) => ({ value: String(c.id), label: c.name })),
                  ]}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiEdit2 /> Subtitle</label>
                <input
                  className="adm-input"
                  placeholder="Serves one"
                  value={draft.subtitle}
                  onChange={(e) => setDraft((p) => ({ ...p, subtitle: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiHash /> SKU</label>
                <input
                  className="adm-input"
                  placeholder="SKU-001"
                  value={draft.sku}
                  onChange={(e) => setDraft((p) => ({ ...p, sku: e.target.value }))}
                />
              </div>

              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label"><FiLayers /> Brand</label>
                <input
                  className="adm-input"
                  placeholder="House"
                  value={draft.brand}
                  onChange={(e) => setDraft((p) => ({ ...p, brand: e.target.value }))}
                />
              </div>
            </div>
          </div>

          <div className="adm-modal-section">
            <div className="adm-modal-section-title">
              <FiBox /> Stock, Availability &amp; Status
            </div>

            <div style={{ marginBottom: 12 }}>
              <AdminSwitch
                checked={draft.track_stock === 'true'}
                activeText="Tracked"
                inactiveText="Unlimited"
                label="Track Stock Quantity"
                description="Turn on to count unit stock or keep off for unlimited supply."
                onChange={(checked) =>
                  setDraft((p) => ({
                    ...p,
                    track_stock: checked ? 'true' : 'false',
                    stock: checked ? p.stock || '0' : '',
                  }))
                }
              />
            </div>

            <div style={{ marginBottom: 12 }}>
              <AdminSwitch
                checked={draft.label_printer_enabled === 'true'}
                activeText="Enabled"
                inactiveText="Disabled"
                label="Label Printer"
                description="Default OFF. Turn ON to print sticker labels for this product when a USB Label Printer is active."
                onChange={(checked) =>
                  setDraft((p) => ({
                    ...p,
                    label_printer_enabled: checked ? 'true' : 'false',
                  }))
                }
              />
            </div>

            <div className="prd-field-grid">
              <div className="adm-field" style={{ marginBottom: 0 }}>
                <label className="adm-label">
                  <FiHash /> Stock Quantity {draft.track_stock === 'true' ? '*' : ''}
                </label>
                <input
                  className="adm-input"
                  type="number"
                  step="1"
                  min="0"
                  disabled={draft.track_stock !== 'true'}
                  placeholder={draft.track_stock === 'true' ? '0' : '∞ Unlimited'}
                  value={draft.stock}
                  onChange={(e) => setDraft((p) => ({ ...p, stock: e.target.value }))}
                  style={draft.track_stock !== 'true' ? { background: '#f3f4f6' } : undefined}
                />
              </div>

              <div className="prd-status-avail-grid">
                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label"><FiCheckCircle /> Status</label>
                  <AdminSelect
                    value={draft.status}
                    onChange={(val) => setDraft((p) => ({ ...p, status: val }))}
                    options={[
                      { value: 'Active', label: 'Active' },
                      { value: 'Inactive', label: 'Inactive' },
                    ]}
                  />
                </div>

                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label"><FiPackage /> Availability</label>
                  <AdminSelect
                    value={draft.stock_status}
                    onChange={(val) => setDraft((p) => ({ ...p, stock_status: val }))}
                    options={[
                      { value: 'InStock', label: 'In Stock' },
                      { value: 'OutOfStock', label: 'Out of Stock' },
                    ]}
                  />
                </div>
              </div>
            </div>
          </div>

          <div className="adm-modal-section">
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10, flexWrap: 'wrap', marginBottom: 12 }}>
              <div className="adm-modal-section-title" style={{ marginBottom: 0 }}>
                <FiCalendar /> Serving Schedule (Optional)
              </div>
              <button
                type="button"
                className="adm-act-btn delete"
                onClick={() =>
                  setDraft((p) => ({
                    ...p,
                    serving_start_date: '',
                    serving_end_date: '',
                    serving_start_time: '',
                    serving_end_time: '',
                    serving_days: '',
                    serving_sequence: '',
                  }))
                }
              >
                <FiTrash2 /> Remove
              </button>
            </div>

            <div className="prd-schedule-grid">
              <div className="adm-field">
                <label className="adm-label"><FiCalendar /> Start Date</label>
                <AdminDatePicker
                  value={draft.serving_start_date}
                  onChange={(val) => setDraft((p) => ({ ...p, serving_start_date: val }))}
                  placeholder="Select start date"
                  isClearable
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiCalendar /> End Date</label>
                <AdminDatePicker
                  value={draft.serving_end_date}
                  onChange={(val) => setDraft((p) => ({ ...p, serving_end_date: val }))}
                  minDate={draft.serving_start_date || undefined}
                  placeholder="Select end date"
                  isClearable
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiClock /> Start Time</label>
                <input
                  type="time"
                  className="adm-input"
                  value={draft.serving_start_time}
                  onChange={(e) => setDraft((p) => ({ ...p, serving_start_time: e.target.value }))}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiClock /> End Time</label>
                <input
                  type="time"
                  className="adm-input"
                  value={draft.serving_end_time}
                  onChange={(e) => setDraft((p) => ({ ...p, serving_end_time: e.target.value }))}
                />
              </div>

              <div className="adm-field">
                <label className="adm-label"><FiHash /> Serving Sequence</label>
                <input
                  type="number"
                  min="0"
                  step="1"
                  className="adm-input"
                  placeholder="e.g. 1"
                  value={draft.serving_sequence}
                  onChange={(e) => setDraft((p) => ({ ...p, serving_sequence: e.target.value }))}
                />
              </div>
            </div>

            <div className="adm-field" style={{ marginBottom: 0 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginBottom: 8 }}>
                <label className="adm-label" style={{ marginBottom: 0 }}>
                  <FiCalendar /> Serving Days
                </label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button
                    type="button"
                    className="adm-btn adm-btn-secondary adm-btn-sm"
                    onClick={() => setDraft((p) => ({ ...p, serving_days: WEEKDAYS.join(',') }))}
                  >
                    All Days
                  </button>
                  <button
                    type="button"
                    className="adm-btn adm-btn-secondary adm-btn-sm"
                    onClick={() => setDraft((p) => ({ ...p, serving_days: 'Mon,Tue,Wed,Thu,Fri' }))}
                  >
                    Weekdays
                  </button>
                </div>
              </div>
              <div className="prd-weekday-grid">
                {WEEKDAYS.map((day) => {
                  const selectedList = normalizeDaysList(draft.serving_days);
                  const isChecked = selectedList.includes(day);
                  return (
                    <div key={day} className={`prd-weekday-pill ${isChecked ? 'checked' : ''}`}>
                      <AdminCheckbox
                        checked={isChecked}
                        label={day}
                        onChange={(checked) => {
                          const set = new Set(normalizeDaysList(draft.serving_days));
                          if (checked) set.add(day);
                          else set.delete(day);
                          setDraft((p) => ({
                            ...p,
                            serving_days: WEEKDAYS.filter((d) => set.has(d)).join(','),
                          }));
                        }}
                      />
                    </div>
                  );
                })}
              </div>
            </div>
          </div>

          <div className="adm-modal-section" style={{ marginBottom: draft.product_type === 'normal' ? 0 : 16 }}>
            <div className="adm-modal-section-title">
              <FiImage /> Product Image
            </div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
              <input
                type="file"
                accept="image/*"
                style={{ maxWidth: '100%' }}
                onChange={(e) => handleSingleImagePick(e.target.files?.[0])}
              />
              {activePreviewImg ? (
                <img
                  src={activePreviewImg}
                  alt="Preview"
                  style={{ width: 52, height: 52, borderRadius: 10, objectFit: 'cover', border: '1px solid #e5e7eb' }}
                />
              ) : null}
              {draft._uploading > 0 ? <span style={{ fontSize: 12, color: '#16a34a', fontWeight: 600 }}>Uploading…</span> : null}
            </div>
          </div>

          {draft.product_type === 'combo' && (
            <div className="adm-modal-section" style={{ marginBottom: 0 }}>
              <div className="adm-modal-section-title">
                <FiLayers /> Combo Items *
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginBottom: 10 }}>
                {!draft._combo_items.length ? (
                  <span style={{ fontSize: 12, color: '#6b7280' }}>No items selected yet.</span>
                ) : (
                  draft._combo_items.map((item) => (
                    <span key={item.id} className="prd-combo-chip">
                      <span>{item.name}</span>
                      <button
                        type="button"
                        onClick={() =>
                          setDraft((p) => ({
                            ...p,
                            combo_item_ids: p.combo_item_ids.filter((id) => id !== item.id),
                            _combo_items: p._combo_items.filter((x) => x.id !== item.id),
                          }))
                        }
                        style={{ background: 'none', border: 'none', cursor: 'pointer', color: '#15803d', padding: 0 }}
                      >
                        <FiX size={13} />
                      </button>
                    </span>
                  ))
                )}
              </div>

              <input
                className="adm-input"
                placeholder="Search non-combo products to add…"
                value={comboQuery}
                onChange={(e) => setComboQuery(e.target.value)}
              />

              {comboResults.length > 0 && (
                <div style={{ marginTop: 8, maxHeight: 160, overflowY: 'auto', border: '1px solid #cbd5e1', borderRadius: 8, background: '#fff' }}>
                  {comboResults.map((resP) => {
                    const added = draft.combo_item_ids.includes(resP.id);
                    return (
                      <div
                        key={resP.id}
                        style={{
                          display: 'flex',
                          justifyContent: 'space-between',
                          alignItems: 'center',
                          padding: '8px 12px',
                          borderBottom: '1px solid #f1f5f9',
                        }}
                      >
                        <div>
                          <div style={{ fontSize: 13, fontWeight: 700 }}>{resP.name}</div>
                          <div style={{ fontSize: 11, color: '#64748b' }}>
                            ₹{Number(resP.price || 0).toFixed(2)} · {resP.category_name || 'Uncategorized'}
                          </div>
                        </div>
                        <button
                          type="button"
                          className="adm-btn adm-btn-secondary adm-btn-sm"
                          disabled={added}
                          onClick={() =>
                            setDraft((p) => ({
                              ...p,
                              combo_item_ids: [...p.combo_item_ids, resP.id],
                              _combo_items: [
                                ...p._combo_items,
                                { id: resP.id, name: resP.name, price: resP.price, category_name: resP.category_name },
                              ],
                            }))
                          }
                        >
                          {added ? 'Added' : '+ Add'}
                        </button>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </form>
      </AdminModal>

      {/* MODAL 2: BULK TYPE PICKER */}
      <AdminModal
        open={bulkTypeOpen}
        onClose={() => setBulkTypeOpen(false)}
        title="Bulk Add · Choose Product Type"
        subtitle="Select which product structure to batch enter."
        icon={<FiLayers />}
        iconColor="green"
        size="md"
        footer={
          <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setBulkTypeOpen(false)}>
            <FiX />
            <span>Cancel</span>
          </button>
        }
      >
        <div className="prd-type-grid" style={{ marginBottom: 0 }}>
          {PRODUCT_TYPES.map((t) => {
            const Icon = t.value === 'combo' ? FiLayers : FiBox;
            return (
              <button key={t.value} type="button" className="prd-type-btn" onClick={() => startBulkGrid(t.value)}>
                <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                  <span
                    style={{
                      width: 30,
                      height: 30,
                      borderRadius: 8,
                      background: '#dcfce7',
                      color: '#16a34a',
                      display: 'inline-flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      fontSize: 15,
                      flexShrink: 0,
                    }}
                  >
                    <Icon />
                  </span>
                  <strong style={{ fontSize: 13.5, color: '#111827' }}>{t.label}</strong>
                </div>
                <span style={{ fontSize: 12, color: '#6b7280' }}>{t.hint}</span>
              </button>
            );
          })}
        </div>
      </AdminModal>

      {/* MODAL 3: BULK ADD GRID */}
      <AdminModal
        open={bulkOpen}
        onClose={() => {
          if (!bulkUploading) setBulkOpen(false);
        }}
        title={`Bulk Add · ${bulkType.toUpperCase()} (${bulkRows.length} rows)`}
        subtitle="Add multiple products at once via the standard API endpoint."
        icon={<FiUploadCloud />}
        iconColor="green"
        size="xl"
        footer={
          <>
            <input
              ref={csvInputRef}
              type="file"
              accept=".csv,text/csv"
              style={{ display: 'none' }}
              onChange={(e) => handleBulkCsvPick(e.target.files?.[0])}
            />
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              onClick={downloadSampleCsv}
            >
              <FiDownload color="#16a34a" /> Sample CSV
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              onClick={() => csvInputRef.current?.click()}
            >
              <FiUpload color="#16a34a" /> Import CSV
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              onClick={() => setBulkRows((p) => [...p, emptyProduct(bulkType)])}
            >
              <FiPlus color="#16a34a" /> +1 Row
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              onClick={() =>
                setBulkRows((p) => [...p, ...Array.from({ length: 10 }, () => emptyProduct(bulkType))])
              }
            >
              <FiPlus color="#16a34a" /> +10 Rows
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              disabled={bulkUploading}
              onClick={() => setBulkOpen(false)}
            >
              <FiX />
              <span>Cancel</span>
            </button>
            <button
              type="button"
              className="adm-btn adm-btn-primary"
              disabled={bulkUploading}
              onClick={uploadBulkRows}
            >
              <FiUploadCloud /> {bulkUploading ? 'Uploading…' : 'Upload Products'}
            </button>
          </>
        }
      >
        {bulkProgress.show ? (
          <div style={{ marginBottom: 14, background: '#f8fafc', border: '1px solid #cbd5e1', borderRadius: 10, padding: 12 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12.5, fontWeight: 700, marginBottom: 6 }}>
              <span>Uploading Batch…</span>
              <span>{bulkProgress.done} of {bulkProgress.total}</span>
            </div>
            <div style={{ height: 8, background: '#e2e8f0', borderRadius: 999, overflow: 'hidden' }}>
              <div
                style={{
                  height: '100%',
                  background: '#16a34a',
                  width: `${bulkProgress.total ? Math.round((bulkProgress.done / bulkProgress.total) * 100) : 0}%`,
                  transition: 'width 0.2s',
                }}
              />
            </div>
          </div>
        ) : null}

        <div style={{ marginBottom: 12 }}>
          <LocationPicker
            mode="multi"
            selectedIds={bulkLocationIds}
            onChange={setBulkLocationIds}
            label="Assign All Uploaded Products to Locations *"
          />
        </div>

        <div style={{ maxHeight: '55vh', overflowY: 'auto' }}>
          {bulkRows.map((row, idx) => (
            <div key={idx} className="prd-bulk-row">
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginBottom: 10 }}>
                <strong style={{ fontSize: 13 }}>Row #{idx + 1}</strong>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button
                    type="button"
                    className="adm-btn adm-btn-secondary adm-btn-sm"
                    onClick={() =>
                      setBulkRows((p) => {
                        const copy = { ...row };
                        const next = [...p];
                        next.splice(idx + 1, 0, copy);
                        return next;
                      })
                    }
                  >
                    <FiCopy /> Duplicate
                  </button>
                  <button
                    type="button"
                    className="adm-act-btn delete"
                    onClick={() => setBulkRows((p) => p.filter((_, i) => i !== idx))}
                  >
                    <FiTrash2 /> Remove
                  </button>
                </div>
              </div>

              <div className="prd-bulk-grid">
                <input
                  className="adm-input"
                  placeholder="Name *"
                  value={row.name}
                  onChange={(e) =>
                    setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, name: e.target.value } : r)))
                  }
                />
                <input
                  className="adm-input"
                  type="number"
                  step="0.01"
                  placeholder="Price *"
                  value={row.price}
                  onChange={(e) =>
                    setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, price: e.target.value } : r)))
                  }
                />
                <AdminSelect
                  size="sm"
                  placeholder="No category"
                  value={row.category_id}
                  onChange={(val) =>
                    setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, category_id: val } : r)))
                  }
                  options={[
                    { value: '', label: 'No category' },
                    ...categories.map((c) => ({ value: String(c.id), label: c.name })),
                  ]}
                />
                <input
                  className="adm-input"
                  placeholder="SKU"
                  value={row.sku}
                  onChange={(e) =>
                    setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, sku: e.target.value } : r)))
                  }
                />
              </div>

              <div style={{ marginTop: 10, marginBottom: 8 }}>
                <AdminSwitch
                  checked={row.label_printer_enabled === 'true'}
                  activeText="Enabled"
                  inactiveText="Disabled"
                  label="Label Printer"
                  description="Default OFF. Enable to print sticker labels for this product."
                  onChange={(checked) =>
                    setBulkRows((p) =>
                      p.map((r, i) =>
                        i === idx ? { ...r, label_printer_enabled: checked ? 'true' : 'false' } : r,
                      ),
                    )
                  }
                />
              </div>

              <div className="prd-bulk-schedule-bar">
                <div className="prd-bulk-schedule-head">
                  <span><FiCalendar /> Serving Schedule (Optional)</span>
                  <button
                    type="button"
                    className="adm-act-btn delete"
                    style={{ height: 28, fontSize: 11.5 }}
                    onClick={() =>
                      setBulkRows((p) =>
                        p.map((r, i) =>
                          i === idx
                            ? {
                                ...r,
                                serving_start_date: '',
                                serving_end_date: '',
                                serving_start_time: '',
                                serving_end_time: '',
                                serving_days: '',
                                serving_sequence: '',
                              }
                            : r,
                        ),
                      )
                    }
                  >
                    <FiTrash2 size={12} /> Clear
                  </button>
                </div>
                <div className="prd-bulk-schedule-grid">
                  <div>
                    <label className="prd-mini-label">Start Date</label>
                    <input
                      type="date"
                      className="adm-input"
                      value={row.serving_start_date || ''}
                      onChange={(e) =>
                        setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, serving_start_date: e.target.value } : r)))
                      }
                    />
                  </div>
                  <div>
                    <label className="prd-mini-label">End Date</label>
                    <input
                      type="date"
                      className="adm-input"
                      value={row.serving_end_date || ''}
                      onChange={(e) =>
                        setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, serving_end_date: e.target.value } : r)))
                      }
                    />
                  </div>
                  <div>
                    <label className="prd-mini-label">Start Time</label>
                    <input
                      type="time"
                      className="adm-input"
                      value={row.serving_start_time || ''}
                      onChange={(e) =>
                        setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, serving_start_time: e.target.value } : r)))
                      }
                    />
                  </div>
                  <div>
                    <label className="prd-mini-label">End Time</label>
                    <input
                      type="time"
                      className="adm-input"
                      value={row.serving_end_time || ''}
                      onChange={(e) =>
                        setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, serving_end_time: e.target.value } : r)))
                      }
                    />
                  </div>
                  <div>
                    <label className="prd-mini-label">Sequence</label>
                    <input
                      type="number"
                      min="0"
                      step="1"
                      className="adm-input"
                      placeholder="Seq"
                      value={row.serving_sequence || ''}
                      onChange={(e) =>
                        setBulkRows((p) => p.map((r, i) => (i === idx ? { ...r, serving_sequence: e.target.value } : r)))
                      }
                    />
                  </div>
                </div>
                <div className="prd-bulk-days">
                  {WEEKDAYS.map((day) => {
                    const checked = normalizeDaysList(row.serving_days).includes(day);
                    return (
                      <button
                        key={day}
                        type="button"
                        className={`prd-bulk-day-chip ${checked ? 'checked' : ''}`}
                        onClick={() =>
                          setBulkRows((p) =>
                            p.map((r, i) => {
                              if (i !== idx) return r;
                              const set = new Set(normalizeDaysList(r.serving_days));
                              if (set.has(day)) set.delete(day);
                              else set.add(day);
                              return { ...r, serving_days: WEEKDAYS.filter((d) => set.has(d)).join(',') };
                            }),
                          )
                        }
                      >
                        {day}
                      </button>
                    );
                  })}
                </div>
              </div>

              {row._error ? <div style={{ color: '#dc2626', fontSize: 12, marginTop: 6 }}>{row._error}</div> : null}
            </div>
          ))}
        </div>
      </AdminModal>

      {/* MODAL 4: BULK VALIDATION POPUP */}
      <AdminModal
        open={bulkErrModal.open}
        onClose={() => setBulkErrModal({ open: false, problems: [] })}
        title={`Validation Errors (${bulkErrModal.problems.length} rows)`}
        icon={<FiAlertTriangle />}
        iconColor="red"
        size="md"
        zIndex={10005}
        footer={
          <button
            type="button"
            className="adm-btn adm-btn-primary"
            onClick={() => setBulkErrModal({ open: false, problems: [] })}
          >
            Fix Rows
          </button>
        }
      >
        <div style={{ maxHeight: '45vh', overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 10 }}>
          {bulkErrModal.problems.map((p) => (
            <div key={p.index} style={{ background: '#fef2f2', border: '1px solid #fecaca', borderRadius: 10, padding: 12 }}>
              <strong style={{ color: '#991b1b', fontSize: 13 }}>Row #{p.index + 1}</strong>
              <div style={{ fontSize: 12.5, color: '#b91c1c', marginTop: 4 }}>{p.errors.join(' · ')}</div>
            </div>
          ))}
        </div>
      </AdminModal>

      <ProductExcelBulkModal
        open={excelUploadOpen}
        onClose={() => setExcelUploadOpen(false)}
        onImported={() => {
          setPage(1);
          return load(1, categoryId, search);
        }}
      />

      <LocationAddSelectorModal
        open={addLocSelectorOpen}
        title={
          modalOpen
            ? 'Select Location(s) for New Product'
            : 'Add Product — Select Location(s)'
        }
        subtitle="Select All Locations to assign the new product to every branch, or choose specific location(s)."
        initialSelectedIds={
          addingProductLocIds && addingProductLocIds.length > 0
            ? addingProductLocIds
            : undefined
        }
        onClose={() => setAddLocSelectorOpen(false)}
        onConfirm={({ locationIds: pickedIds }) => {
          setAddLocSelectorOpen(false);
          if (modalOpen && !editingId) {
            setAddingProductLocIds(pickedIds);
            setLocationIds(pickedIds);
          } else {
            openProductFormForLocation(null, null, pickedIds);
          }
        }}
      />

      <LocationEditSelectorModal
        open={Boolean(editLocSelectorProduct)}
        entityTitle={
          editLocSelectorProduct ? `Edit Product — ${editLocSelectorProduct.name || ''}` : ''
        }
        record={editLocSelectorProduct}
        getBaseValues={(rec, srcLocId) => {
          const eff = getEffectiveValuesForLocation(rec, srcLocId);
          return fromApiProduct(eff);
        }}
        getLocationSummary={(_loc, ov) => {
          const eff = ov || editLocSelectorProduct || {};
          const priceTxt = `₹${Number(eff.price || 0).toFixed(2)}`;
          const stockTxt = eff.track_stock ? `Stock: ${eff.stock ?? 0}` : 'Unlimited';
          const availTxt = eff.stock_status === 'OutOfStock' ? 'Out of Stock' : 'In Stock';
          return `${priceTxt} · ${stockTxt} · ${availTxt} · ${eff.status || 'Active'}`;
        }}
        renderLocationFields={({ values, onChange }) => {
          const tracked =
            values.track_stock === true ||
            values.track_stock === 1 ||
            values.track_stock === 'true' ||
            values.track_stock === '1';
          const stockStatus = values.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock';
          const statusVal = values.status === 'Inactive' ? 'Inactive' : 'Active';
          const selectedDays = normalizeDaysList(values.serving_days);
          return (
            <>
              <div className="loc-sel-field">
                <label>Price *</label>
                <input
                  type="number"
                  step="0.01"
                  min="0"
                  value={values.price ?? 0}
                  onChange={(e) => onChange({ ...values, price: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Status</label>
                <select
                  value={statusVal}
                  onChange={(e) => onChange({ ...values, status: e.target.value })}
                >
                  <option value="Active">Active</option>
                  <option value="Inactive">Inactive</option>
                </select>
              </div>
              <div className="loc-sel-field">
                <label style={{ display: 'flex', alignItems: 'center', gap: 8, cursor: 'pointer', marginTop: 6 }}>
                  <input
                    type="checkbox"
                    checked={tracked}
                    onChange={(e) =>
                      onChange({
                        ...values,
                        track_stock: e.target.checked ? 'true' : 'false',
                        stock: e.target.checked ? values.stock || '0' : '',
                      })
                    }
                    style={{ width: 16, height: 16, accentColor: '#2563eb' }}
                  />
                  <span>Track Stock Quantity</span>
                </label>
              </div>
              <div className="loc-sel-field">
                <label>Stock Quantity</label>
                <input
                  type="number"
                  min="0"
                  step="1"
                  placeholder={tracked ? '0' : 'Unlimited'}
                  disabled={!tracked}
                  value={tracked ? (values.stock ?? '') : ''}
                  onChange={(e) => onChange({ ...values, stock: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Availability Status</label>
                <select
                  value={stockStatus}
                  onChange={(e) => onChange({ ...values, stock_status: e.target.value })}
                >
                  <option value="InStock">In Stock</option>
                  <option value="OutOfStock">Out of Stock</option>
                </select>
              </div>
              <div className="loc-sel-field">
                <label>Serving Sequence</label>
                <input
                  type="number"
                  min="0"
                  step="1"
                  placeholder="Optional"
                  value={values.serving_sequence ?? ''}
                  onChange={(e) => onChange({ ...values, serving_sequence: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Serving Start Date</label>
                <input
                  type="date"
                  value={(values.serving_start_date || '').slice(0, 10)}
                  onChange={(e) => onChange({ ...values, serving_start_date: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Serving End Date</label>
                <input
                  type="date"
                  value={(values.serving_end_date || '').slice(0, 10)}
                  onChange={(e) => onChange({ ...values, serving_end_date: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Serving Start Time</label>
                <input
                  type="time"
                  value={String(values.serving_start_time || '').slice(0, 5)}
                  onChange={(e) => onChange({ ...values, serving_start_time: e.target.value })}
                />
              </div>
              <div className="loc-sel-field">
                <label>Serving End Time</label>
                <input
                  type="time"
                  value={String(values.serving_end_time || '').slice(0, 5)}
                  onChange={(e) => onChange({ ...values, serving_end_time: e.target.value })}
                />
              </div>
              <div className="loc-sel-field full-span">
                <label>Serving Days (Optional)</label>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  {WEEKDAYS.map((day) => {
                    const checked = selectedDays.includes(day);
                    return (
                      <button
                        key={day}
                        type="button"
                        className={`prd-day-chip ${checked ? 'on' : ''}`}
                        onClick={() => {
                          const set = new Set(selectedDays);
                          if (set.has(day)) set.delete(day);
                          else set.add(day);
                          const nextList = WEEKDAYS.filter((d) => set.has(d));
                          onChange({ ...values, serving_days: nextList.join(',') });
                        }}
                      >
                        {day}
                      </button>
                    );
                  })}
                </div>
              </div>
            </>
          );
        }}
        validateCustomValues={(vals, loc) => {
          const price = Number(vals.price);
          if (!Number.isFinite(price) || price < 0) {
            return `${loc.name}: Valid non-negative price is required.`;
          }
          const tracked =
            vals.track_stock === true ||
            vals.track_stock === 1 ||
            vals.track_stock === 'true' ||
            vals.track_stock === '1';
          if (tracked && (!Number.isInteger(Number(vals.stock)) || Number(vals.stock) < 0)) {
            return `${loc.name}: Stock quantity must be 0 or greater.`;
          }
          return null;
        }}
        onSelectLocation={async (loc) => {
          const rec = editLocSelectorProduct;
          setEditLocSelectorProduct(null);
          try {
            const res = await AdminApi.get(`/api/products/${rec.id}`, { locationId: loc.id });
            openProductFormForLocation(res?.product || rec, loc);
          } catch {
            openProductFormForLocation(rec, loc);
          }
        }}
        onAssignLocations={async (assignments, sourceLocId) => {
          const rec = editLocSelectorProduct;
          const normalized = assignments.map((a) => {
            if (a.mode === 'custom' && a.values) {
              const v = a.values;
              const tracked =
                v.track_stock === true ||
                v.track_stock === 1 ||
                v.track_stock === 'true' ||
                v.track_stock === '1';
              const seqRaw = String(v.serving_sequence ?? '').trim();
              return {
                location_id: a.location_id,
                mode: 'custom',
                values: {
                  price: Number(v.price),
                  track_stock: tracked,
                  stock: tracked ? parseInt(v.stock, 10) || 0 : 0,
                  stock_status: v.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock',
                  status: v.status === 'Inactive' ? 'Inactive' : 'Active',
                  serving_start_date: String(v.serving_start_date || '').trim() || null,
                  serving_end_date: String(v.serving_end_date || '').trim() || null,
                  serving_start_time: String(v.serving_start_time || '').trim() || null,
                  serving_end_time: String(v.serving_end_time || '').trim() || null,
                  serving_days: normalizeDaysCsv(v.serving_days),
                  serving_sequence: seqRaw === '' ? null : parseInt(seqRaw, 10),
                },
              };
            }
            return a;
          });
          await AdminApi.put(`/api/products/${rec.id}`, {
            edit_scope: 'assign_locations',
            source_location_id: sourceLocId,
            new_location_assignments: normalized,
          });
          toast('Product assigned to selected location(s).', 'success');
          setEditLocSelectorProduct(null);
          await load(page, categoryId, search);
        }}
        onClose={() => setEditLocSelectorProduct(null)}
      />
    </div>
  );
}
