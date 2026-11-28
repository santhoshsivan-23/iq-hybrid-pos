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
import { ADMIN_API_BASE, AdminApi, AdminSession } from '../adminApi';
import {
  AdminCheckbox,
  AdminDatePicker,
  AdminModal,
  AdminPagination,
  AdminSelect,
  AdminSwitch,
  useAdminFeedback,
} from '../adminUi';
import './ProductsPage.css';

const PRODUCT_TYPES = [
  { value: 'normal', label: 'Normal Product', hint: 'A single item with one price.' },
  { value: 'combo', label: 'Combo Product', hint: 'A bundle sold at its own price.' },
  { value: 'modifier', label: 'Modifier Product', hint: 'An item with customizable extras.' },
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
    stock: '',
    status: 'Active',
    stock_status: 'InStock',
    image_url: '',
    product_type: productType,
    modifiers: [],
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
    stock: isTracked && row.stock !== null && row.stock !== undefined ? String(row.stock) : '',
    status: row.status === 'Inactive' ? 'Inactive' : 'Active',
    stock_status: row.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock',
    image_url: normalizeImageUrl(row.image_url || ''),
    product_type: row.product_type || 'normal',
    modifiers: (row.modifiers || []).map((m) => ({
      name: m.name || '',
      price: m.price === null || m.price === undefined ? '' : String(m.price),
    })),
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
  if (d.product_type === 'modifier') {
    const named = (d.modifiers || []).filter((m) => String(m.name || '').trim() !== '');
    if (!named.length) errors.push('Add at least one modifier with a valid name.');
    if (named.some((m) => String(m.price ?? '').trim() !== '' && Number.isNaN(parseFloat(m.price)))) {
      errors.push('Every modifier price must be a number.');
    }
  }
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
  const seqStr = String(d.serving_sequence ?? '').trim();
  const body = {
    name: String(d.name || '').trim(),
    subtitle: String(d.subtitle || '').trim() || null,
    category_id: d.category_id === '' || d.category_id == null ? null : parseInt(d.category_id, 10),
    sku: String(d.sku || '').trim() || null,
    brand: String(d.brand || '').trim() || null,
    price: parseFloat(d.price),
    track_stock: isTracked,
    stock: isTracked ? Math.max(0, parseInt(d.stock, 10) || 0) : 0,
    status: d.status === 'Inactive' ? 'Inactive' : 'Active',
    stock_status: d.stock_status === 'OutOfStock' ? 'OutOfStock' : 'InStock',
    image_url: String(d.image_url || '').trim() || null,
    product_type: ['normal', 'modifier', 'combo'].includes(d.product_type) ? d.product_type : 'normal',
    serving_start_date: String(d.serving_start_date || '').trim() || null,
    serving_end_date: String(d.serving_end_date || '').trim() || null,
    serving_start_time: String(d.serving_start_time || '').trim() || null,
    serving_end_time: String(d.serving_end_time || '').trim() || null,
    serving_days: normalizeDaysCsv(d.serving_days),
    serving_sequence: seqStr === '' ? null : parseInt(seqStr, 10),
  };
  if (body.product_type === 'modifier') {
    body.modifiers = (d.modifiers || [])
      .filter((m) => String(m.name || '').trim() !== '')
      .map((m) => ({ name: String(m.name).trim(), price: parseFloat(m.price) || 0 }));
  }
  if (body.product_type === 'combo') {
    body.combo_item_ids = (d.combo_item_ids || []).map((id) => parseInt(id, 10)).filter((id) => !Number.isNaN(id));
  }
  return body;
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

  const [products, setProducts] = useState([]);
  const [categories, setCategories] = useState([]);
  const [total, setTotal] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [categoryId, setCategoryId] = useState('');
  const [loading, setLoading] = useState(true);
  const [counts, setCounts] = useState({ total: 0, normal: '…', combo: '…', modifier: '…' });
  const limit = 20;

  // Single modal
  const [modalOpen, setModalOpen] = useState(false);
  const [editingId, setEditingId] = useState(null);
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
  const [bulkUploading, setBulkUploading] = useState(false);
  const [bulkProgress, setBulkProgress] = useState({ show: false, done: 0, total: 0 });
  const [bulkErrModal, setBulkErrModal] = useState({ open: false, problems: [] });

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
        AdminApi.get('/api/products?page=1&limit=1&product_type=modifier'),
      ])
        .then(([nRes, cRes, mRes]) => {
          setCounts((prev) => ({
            ...prev,
            normal: nRes.pagination ? nRes.pagination.total : '—',
            combo: cRes.pagination ? cRes.pagination.total : '—',
            modifier: mRes.pagination ? mRes.pagination.total : '—',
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
  }, [page, categoryId, search]);

  useEffect(() => {
    if (!modalOpen || draft.product_type !== 'combo' || !comboQuery.trim()) {
      setComboResults([]);
      return;
    }
    const t = setTimeout(() => {
      AdminApi.get(`/api/products?page=1&limit=20&product_type_not=combo&search=${encodeURIComponent(comboQuery.trim())}`)
        .then((res) => setComboResults(res.products || []))
        .catch(() => {});
    }, 250);
    return () => clearTimeout(t);
  }, [modalOpen, draft.product_type, comboQuery]);

  const openSingleModal = (p = null) => {
    setModalErrs([]);
    setComboQuery('');
    setComboResults([]);
    setLocalPreview('');
    if (p) {
      setEditingId(p.id);
      setDraft(fromApiProduct(p));
    } else {
      setEditingId(null);
      setDraft(emptyProduct('normal'));
    }
    setModalOpen(true);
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
    if (errs.length) {
      setModalErrs(errs);
      return;
    }
    setModalErrs([]);
    setSaving(true);
    try {
      const payload = toProductPayload(draft);
      if (editingId) {
        await AdminApi.put(`/api/products/${editingId}`, payload);
        toast('Product updated.', 'success');
      } else {
        await AdminApi.post('/api/products', payload);
        toast('Product created.', 'success');
      }
      setModalOpen(false);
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
      await AdminApi.del(`/api/products/${p.id}`);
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
    setBulkProgress({ show: false, done: 0, total: 0 });
    setBulkTypeOpen(false);
    setBulkOpen(true);
  };

  const uploadBulkRows = async () => {
    if (bulkUploading) return;
    if (!bulkRows.length) return toast('Add at least one row before uploading.', 'error');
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

    const payloads = bulkRows.map((row) => toProductPayload(row));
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
            <p>Normal, combo and modifier products. Everything added here is on the POS menu immediately.</p>
          </div>
        </div>
        <div className="prd-header-actions">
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
        <div className="prd-stat-card">
          <div>
            <p>Modifier</p>
            <h2 style={{ color: '#ea8500' }}>{counts.modifier}</h2>
          </div>
          <div className="prd-stat-icon orange">
            <FiSliders />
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
                  const stockQty = p.stock != null ? parseInt(p.stock, 10) : 0;
                  const rowCls =
                    p.product_type === 'combo' ? 'is-combo' : p.product_type === 'modifier' ? 'is-modifier' : '';
                  const typeBadgeCls =
                    p.product_type === 'combo'
                      ? 'adm-badge-blue'
                      : p.product_type === 'modifier'
                      ? 'adm-badge-amber'
                      : 'adm-badge-gray';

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
                          </div>
                        </div>
                      </td>
                      <td>
                        <span className={`adm-badge ${typeBadgeCls}`}>
                          {p.product_type === 'combo' ? 'Combo' : p.product_type === 'modifier' ? 'Modifier' : 'Normal'}
                        </span>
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
        onClose={() => setModalOpen(false)}
        title={editingId ? 'Edit Product' : 'Add Product'}
        subtitle="Changes publish to POS & Smart Ordering menus immediately."
        icon={<FiPackage />}
        iconColor="green"
        size="lg"
        footer={
          <>
            <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setModalOpen(false)}>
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

          <div className="prd-type-grid">
            {PRODUCT_TYPES.map((t) => {
              const Icon = t.value === 'combo' ? FiLayers : t.value === 'modifier' ? FiSliders : FiBox;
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

          {draft.product_type === 'modifier' && (
            <div className="adm-modal-section" style={{ marginBottom: 0 }}>
              <div className="adm-modal-section-title">
                <FiSliders /> Modifiers *
              </div>
              {draft.modifiers.map((m, idx) => (
                <div key={idx} className="prd-modifier-row">
                  <input
                    className="adm-input"
                    placeholder="Extra cheese"
                    value={m.name}
                    onChange={(e) =>
                      setDraft((p) => ({
                        ...p,
                        modifiers: p.modifiers.map((item, i) => (i === idx ? { ...item, name: e.target.value } : item)),
                      }))
                    }
                  />
                  <input
                    className="adm-input"
                    type="number"
                    step="0.01"
                    min="0"
                    placeholder="0.00"
                    value={m.price}
                    onChange={(e) =>
                      setDraft((p) => ({
                        ...p,
                        modifiers: p.modifiers.map((item, i) =>
                          i === idx ? { ...item, price: e.target.value } : item,
                        ),
                      }))
                    }
                  />
                  <button
                    type="button"
                    className="adm-act-btn delete"
                    style={{ height: 40 }}
                    onClick={() =>
                      setDraft((p) => ({ ...p, modifiers: p.modifiers.filter((_, i) => i !== idx) }))
                    }
                  >
                    <FiTrash2 />
                  </button>
                </div>
              ))}
              <button
                type="button"
                className="adm-btn adm-btn-secondary adm-btn-sm"
                onClick={() => setDraft((p) => ({ ...p, modifiers: [...p.modifiers, { name: '', price: '' }] }))}
              >
                <FiPlus color="#16a34a" /> Add Modifier
              </button>
            </div>
          )}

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
            const Icon = t.value === 'combo' ? FiLayers : t.value === 'modifier' ? FiSliders : FiBox;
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
                        const copy = { ...row, modifiers: [...(row.modifiers || [])] };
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
    </div>
  );
}
