import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  FiAlertTriangle,
  FiArrowLeft,
  FiCheckCircle,
  FiDownload,
  FiFileText,
  FiUpload,
  FiUploadCloud,
  FiX,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminModal, AdminPagination, LocationPicker, useAdminFeedback } from '../adminUi';

const TEMPLATE_COLUMNS_DISPLAY = [
  'Product Name',
  'Price',
  'Category',
  'Subtitle',
  'SKU',
  'Brand',
  'Track Stock',
  'Stock Quantity',
  'Status',
  'Availability',
  'Image',
  'Sequence',
  'Label Printer',
];

const PREVIEW_PAGE_SIZE = 100;
const ALLOWED_CONTROL_KEYS = new Set([
  'Backspace',
  'Delete',
  'Tab',
  'Escape',
  'Enter',
  'ArrowLeft',
  'ArrowRight',
  'ArrowUp',
  'ArrowDown',
  'Home',
  'End',
]);

function triggerBlobDownload(blob, filename) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function sanitizeDigitsOnly(raw) {
  return String(raw || '').replace(/\D+/g, '');
}

export default function ProductExcelBulkModal({ open, onClose, onImported }) {
  const { toast } = useAdminFeedback();
  const { writeLocationId } = useAdminLocation();
  const fileInputRef = useRef(null);

  const [step, setStep] = useState('menu'); // 'menu' | 'template' | 'preview' | 'summary'
  const [selectedLocationIds, setSelectedLocationIds] = useState([]);
  const [templateRowCount, setTemplateRowCount] = useState('100');
  const [templateError, setTemplateError] = useState('');
  const [downloadingTemplate, setDownloadingTemplate] = useState(false);

  const [validatingFile, setValidatingFile] = useState(false);
  const [uploadedFile, setUploadedFile] = useState(null);
  const [previewData, setPreviewData] = useState(null);
  const [previewFilter, setPreviewFilter] = useState('all'); // 'all' | 'valid' | 'invalid' | 'skipped'
  const [previewPage, setPreviewPage] = useState(1);

  const [categoryAlert, setCategoryAlert] = useState({ open: false, messages: [] });

  const [importing, setImporting] = useState(false);
  const [importSummary, setImportSummary] = useState(null);
  const [downloadingFailed, setDownloadingFailed] = useState(false);

  const resetAllState = () => {
    setStep('menu');
    setSelectedLocationIds(writeLocationId ? [writeLocationId] : []);
    setTemplateRowCount('100');
    setTemplateError('');
    setDownloadingTemplate(false);
    setValidatingFile(false);
    setUploadedFile(null);
    setPreviewData(null);
    setPreviewFilter('all');
    setPreviewPage(1);
    setCategoryAlert({ open: false, messages: [] });
    setImporting(false);
    setImportSummary(null);
    setDownloadingFailed(false);
    if (fileInputRef.current) fileInputRef.current.value = '';
  };

  useEffect(() => {
    if (open && writeLocationId && selectedLocationIds.length === 0) {
      setSelectedLocationIds([writeLocationId]);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, writeLocationId]);

  const handleClose = () => {
    if (validatingFile || importing || downloadingTemplate || downloadingFailed) return;
    resetAllState();
    onClose?.();
  };

  const handleNumericKeyDown = (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if (ALLOWED_CONTROL_KEYS.has(e.key)) return;
    if (/^[0-9]$/.test(e.key)) return;
    e.preventDefault();
  };

  const handleDownloadTemplate = async (e) => {
    e?.preventDefault();
    const cleaned = sanitizeDigitsOnly(templateRowCount);
    if (!cleaned) {
      setTemplateError('Please enter a valid number of product rows (digits only).');
      return;
    }
    const count = parseInt(cleaned, 10);
    if (!Number.isInteger(count) || count < 1 || count > 50000) {
      setTemplateError('Number of rows must be between 1 and 50,000.');
      return;
    }

    setTemplateError('');
    setDownloadingTemplate(true);
    try {
      const { blob, filename } = await AdminApi.fetchBlob(
        `/api/products/excel/template?rows=${count}`,
        { fallbackError: 'Failed to generate Excel template.' }
      );
      triggerBlobDownload(blob, filename || `product_upload_template_${count}_rows.xlsx`);
      toast(`Excel template with ${count} row(s) downloaded.`, 'success');
    } catch (err) {
      toast(err.message || 'Could not download Excel template.', 'error');
    } finally {
      setDownloadingTemplate(false);
    }
  };

  const handleExcelFileSelected = async (file) => {
    if (!file) return;
    const nameLower = String(file.name || '').toLowerCase();
    if (!nameLower.endsWith('.xlsx') && !nameLower.endsWith('.xls')) {
      toast('Please upload a valid .xlsx or .xls Excel file.', 'error');
      if (fileInputRef.current) fileInputRef.current.value = '';
      return;
    }

    setValidatingFile(true);
    try {
      const fd = new FormData();
      fd.append('file', file);
      const res = await AdminApi.uploadFormData('/api/products/excel/validate', fd);

      setUploadedFile(file);
      setPreviewData(res);
      setPreviewFilter('all');
      setPreviewPage(1);
      setStep('preview');

      if (Array.isArray(res.category_errors) && res.category_errors.length > 0) {
        setCategoryAlert({
          open: true,
          messages: res.category_errors,
        });
      }
    } catch (err) {
      toast(err.message || 'Could not validate Excel file.', 'error');
    } finally {
      setValidatingFile(false);
      if (fileInputRef.current) fileInputRef.current.value = '';
    }
  };

  const handleConfirmImport = async () => {
    if (importing || !uploadedFile) return;
    const chosenLocs =
      selectedLocationIds.length > 0
        ? selectedLocationIds
        : writeLocationId
          ? [writeLocationId]
          : [];
    if (chosenLocs.length === 0) {
      toast('Please select at least one location for the imported products.', 'error');
      return;
    }
    setImporting(true);
    try {
      const fd = new FormData();
      fd.append('file', uploadedFile);
      fd.append('location_ids', JSON.stringify(chosenLocs));
      fd.append('location_id', String(chosenLocs[0]));
      const res = await AdminApi.uploadFormData('/api/products/excel/import', fd);
      setImportSummary(res);
      setStep('summary');

      if ((res.imported_count || 0) > 0) {
        toast(`${res.imported_count} product(s) imported successfully.`, 'success');
        if (onImported) {
          await onImported();
        }
      } else if ((res.failed_count || 0) > 0) {
        toast(`${res.failed_count} product(s) failed validation.`, 'error');
      } else {
        toast('All valid entries already exist and were skipped.', 'success');
      }
    } catch (err) {
      toast(err.message || 'Excel import failed.', 'error');
    } finally {
      setImporting(false);
    }
  };

  const handleDownloadFailedExcel = async () => {
    const failedRows = importSummary?.failed_rows || [];
    if (!failedRows.length || downloadingFailed) return;
    setDownloadingFailed(true);
    try {
      const { blob, filename } = await AdminApi.fetchBlob(
        '/api/products/excel/errors-export',
        {
          method: 'POST',
          body: { failed_rows: failedRows },
          fallbackError: 'Failed to export failed product records.',
        }
      );
      triggerBlobDownload(blob, filename || 'failed_products_errors.xlsx');
      toast('Failed records Excel downloaded.', 'success');
    } catch (err) {
      toast(err.message || 'Could not download failed records Excel.', 'error');
    } finally {
      setDownloadingFailed(false);
    }
  };

  const filteredPreviewRows = useMemo(() => {
    const all = previewData?.rows || [];
    if (previewFilter === 'all') return all;
    return all.filter((r) => r.validation_status === previewFilter);
  }, [previewData, previewFilter]);

  const previewTotalPages = Math.max(1, Math.ceil(filteredPreviewRows.length / PREVIEW_PAGE_SIZE));
  const pagedPreviewRows = useMemo(() => {
    const safePage = Math.min(previewPage, previewTotalPages);
    const start = (safePage - 1) * PREVIEW_PAGE_SIZE;
    return filteredPreviewRows.slice(start, start + PREVIEW_PAGE_SIZE);
  }, [filteredPreviewRows, previewPage, previewTotalPages]);

  const modalTitle =
    step === 'template'
      ? 'Download Example Excel Template'
      : step === 'preview'
        ? 'Excel Import Preview'
        : step === 'summary'
          ? 'Excel Import Summary'
          : 'Add Bulk Product using Excel';

  const modalSubtitle =
    step === 'template'
      ? 'Enter the exact number of product rows to generate with default values pre-filled.'
      : step === 'preview'
        ? `File: ${previewData?.file_name || uploadedFile?.name || 'Excel'}`
        : step === 'summary'
          ? 'Review imported, failed, and skipped records below.'
          : 'Download an Excel template or upload a filled .xlsx / .xls file for preview and validation.';

  const modalSize = step === 'preview' || step === 'summary' ? 'xl' : 'md';

  const hiddenFileInput = (
    <input
      ref={fileInputRef}
      type="file"
      accept=".xlsx,.xls,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,application/vnd.ms-excel"
      style={{ display: 'none' }}
      onChange={(e) => handleExcelFileSelected(e.target.files?.[0])}
    />
  );

  let footer = null;
  if (step === 'menu') {
    footer = (
      <button
        type="button"
        className="adm-btn adm-btn-secondary"
        disabled={validatingFile}
        onClick={handleClose}
      >
        <FiX />
        <span>Close</span>
      </button>
    );
  } else if (step === 'template') {
    footer = (
      <>
        <button
          type="button"
          className="adm-btn adm-btn-secondary"
          disabled={downloadingTemplate}
          onClick={() => {
            setTemplateError('');
            setStep('menu');
          }}
        >
          <FiArrowLeft />
          <span>Back</span>
        </button>
        <button
          type="button"
          className="adm-btn adm-btn-primary"
          disabled={downloadingTemplate}
          onClick={handleDownloadTemplate}
        >
          <FiDownload />
          <span>{downloadingTemplate ? 'Generating…' : 'Download Example Template'}</span>
        </button>
      </>
    );
  } else if (step === 'preview') {
    footer = (
      <>
        <button
          type="button"
          className="adm-btn adm-btn-secondary"
          disabled={importing || validatingFile}
          onClick={() => fileInputRef.current?.click()}
        >
          <FiUpload />
          <span>{validatingFile ? 'Validating…' : 'Choose Another File'}</span>
        </button>
        <button
          type="button"
          className="adm-btn adm-btn-secondary"
          disabled={importing}
          onClick={handleClose}
        >
          <FiX />
          <span>Cancel</span>
        </button>
        <button
          type="button"
          className="adm-btn adm-btn-primary"
          disabled={importing || !previewData || previewData.total_records === 0}
          onClick={handleConfirmImport}
        >
          <FiCheckCircle />
          <span>
            {importing
              ? 'Importing…'
              : `Confirm Import (${previewData?.valid_records || 0} Valid)`}
          </span>
        </button>
      </>
    );
  } else if (step === 'summary') {
    footer = (
      <>
        {(importSummary?.failed_count || 0) > 0 && (
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            disabled={downloadingFailed}
            onClick={handleDownloadFailedExcel}
          >
            <FiDownload color="#dc2626" />
            <span>
              {downloadingFailed
                ? 'Preparing Excel…'
                : `Download Failed Records (${importSummary.failed_count})`}
            </span>
          </button>
        )}
        <button
          type="button"
          className="adm-btn adm-btn-primary"
          onClick={handleClose}
        >
          <FiCheckCircle />
          <span>Done</span>
        </button>
      </>
    );
  }

  return (
    <>
      <AdminModal
        open={open}
        onClose={handleClose}
        title={modalTitle}
        subtitle={modalSubtitle}
        icon={<FiFileText />}
        iconColor={step === 'summary' && (importSummary?.failed_count || 0) > 0 ? 'orange' : 'green'}
        size={modalSize}
        footer={footer}
      >
        {hiddenFileInput}

        {step === 'menu' && (
          <div>
            {validatingFile ? (
              <div className="prd-xl-loading">
                <div className="prd-xl-spinner" />
                <div>
                  <div style={{ fontWeight: 700, fontSize: 14, color: '#111827' }}>
                    Validating Excel File…
                  </div>
                  <div style={{ fontSize: 12.5, color: '#64748b', marginTop: 2 }}>
                    Checking headers, categories, stock rules, and values on the server.
                  </div>
                </div>
              </div>
            ) : (
              <div className="prd-xl-choice-grid">
                <button
                  type="button"
                  className="prd-xl-choice-card"
                  onClick={() => {
                    setTemplateError('');
                    setStep('template');
                  }}
                >
                  <span className="prd-xl-choice-icon green">
                    <FiDownload />
                  </span>
                  <div className="prd-xl-choice-body">
                    <strong>Download Example Template</strong>
                    <span>
                      Generate a customizable `.xlsx` template with your requested number of rows and pre-filled defaults.
                    </span>
                  </div>
                </button>

                <button
                  type="button"
                  className="prd-xl-choice-card"
                  onClick={() => fileInputRef.current?.click()}
                >
                  <span className="prd-xl-choice-icon blue">
                    <FiUploadCloud />
                  </span>
                  <div className="prd-xl-choice-body">
                    <strong>Upload Excel File</strong>
                    <span>
                      Select a `.xlsx` or `.xls` spreadsheet to validate rows, check categories, and preview before importing.
                    </span>
                  </div>
                </button>
              </div>
            )}
          </div>
        )}

        {step === 'template' && (
          <form onSubmit={handleDownloadTemplate}>
            <div className="adm-modal-section">
              <div className="adm-modal-section-title">
                <FiFileText /> Template Row Configuration
              </div>

              <div className="adm-field" style={{ marginBottom: 8 }}>
                <label className="adm-label" htmlFor="excel-template-row-count">
                  Number of Product Rows *
                </label>
                <input
                  id="excel-template-row-count"
                  type="text"
                  inputMode="numeric"
                  pattern="[0-9]*"
                  className="adm-input"
                  placeholder="Enter number of rows (e.g. 100)"
                  value={templateRowCount}
                  onKeyDown={handleNumericKeyDown}
                  onPaste={(e) => {
                    e.preventDefault();
                    const pasted = sanitizeDigitsOnly(e.clipboardData?.getData('text'));
                    setTemplateRowCount(pasted);
                    setTemplateError('');
                  }}
                  onChange={(e) => {
                    const cleaned = sanitizeDigitsOnly(e.target.value);
                    setTemplateRowCount(cleaned);
                    setTemplateError('');
                  }}
                  autoFocus
                />
                <span className="adm-hint">
                  Numbers only (1 to 50,000). Alphabets and special characters are not allowed.
                </span>
              </div>

              {templateError ? (
                <div className="adm-alert-error" style={{ marginTop: 10, marginBottom: 0 }}>
                  {templateError}
                </div>
              ) : null}
            </div>

            <div className="adm-modal-section" style={{ marginBottom: 0 }}>
              <div className="adm-modal-section-title">
                Included Columns &amp; Default Values
              </div>
              <div className="prd-xl-defaults-box">
                <div>
                  <strong>Pre-populated Defaults per Row:</strong>{' '}
                  Track Stock = <code>disabled</code> · Status = <code>active</code> · Availability = <code>instock</code> · Label Printer = <em>empty</em> (OFF / <code>0</code>; type <code>enable</code> to set <code>1</code>)
                </div>
                <div className="prd-xl-col-chips">
                  {TEMPLATE_COLUMNS_DISPLAY.map((col) => (
                    <span key={col} className="prd-xl-col-chip">
                      {col}
                    </span>
                  ))}
                </div>
              </div>
            </div>
          </form>
        )}

        {step === 'preview' && previewData && (
          <div>
            <div className="prd-xl-stat-row">
              <div className="prd-xl-stat-box">
                <span>Total Records</span>
                <strong>{previewData.total_records}</strong>
              </div>
              <div className="prd-xl-stat-box valid">
                <span>Valid Records</span>
                <strong>{previewData.valid_records}</strong>
              </div>
              <div className="prd-xl-stat-box invalid">
                <span>Invalid Records</span>
                <strong>{previewData.invalid_records}</strong>
              </div>
              {(previewData.skipped_records || 0) > 0 && (
                <div className="prd-xl-stat-box skipped">
                  <span>Duplicates (Skipped)</span>
                  <strong>{previewData.skipped_records}</strong>
                </div>
              )}
            </div>

            <div className="prd-xl-filter-bar">
              {[
                { key: 'all', label: `All (${previewData.total_records})` },
                { key: 'valid', label: `Valid (${previewData.valid_records})` },
                { key: 'invalid', label: `Invalid (${previewData.invalid_records})` },
                ...((previewData.skipped_records || 0) > 0
                  ? [{ key: 'skipped', label: `Skipped (${previewData.skipped_records})` }]
                  : []),
              ].map((tab) => (
                <button
                  key={tab.key}
                  type="button"
                  className={`prd-xl-filter-btn ${previewFilter === tab.key ? 'active' : ''}`}
                  onClick={() => {
                    setPreviewFilter(tab.key);
                    setPreviewPage(1);
                  }}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            <div className="prd-xl-table-wrap">
              <table className="prd-xl-table">
                <thead>
                  <tr>
                    <th>Row</th>
                    <th>Result</th>
                    <th>Product Name</th>
                    <th>Price</th>
                    <th>Category</th>
                    <th>Subtitle</th>
                    <th>SKU</th>
                    <th>Brand</th>
                    <th>Track Stock</th>
                    <th>Stock Qty</th>
                    <th>Status</th>
                    <th>Availability</th>
                    <th>Image</th>
                    <th>Sequence</th>
                    <th>Label Printer</th>
                    <th>Validation Error</th>
                  </tr>
                </thead>
                <tbody>
                  {pagedPreviewRows.length === 0 ? (
                    <tr>
                      <td colSpan={16} style={{ textAlign: 'center', padding: 24, color: '#64748b' }}>
                        No rows match the selected filter.
                      </td>
                    </tr>
                  ) : (
                    pagedPreviewRows.map((r) => {
                      const statusCls =
                        r.validation_status === 'invalid'
                          ? 'is-invalid'
                          : r.validation_status === 'skipped'
                            ? 'is-skipped'
                            : 'is-valid';
                      return (
                        <tr key={`${r.row_number}-${r.product_name}-${r.sku}`} className={statusCls}>
                          <td>{r.row_number}</td>
                          <td>
                            {r.validation_status === 'valid' ? (
                              <span className="adm-badge adm-badge-green">Valid</span>
                            ) : r.validation_status === 'skipped' ? (
                              <span className="adm-badge adm-badge-amber">Skipped</span>
                            ) : (
                              <span className="adm-badge adm-badge-red">Invalid</span>
                            )}
                          </td>
                          <td style={{ fontWeight: 600 }}>{r.product_name || '—'}</td>
                          <td>{r.price === '' ? '—' : r.price}</td>
                          <td>{r.category_name || r.category || 'General'}</td>
                          <td>{r.subtitle || '—'}</td>
                          <td>{r.sku || '—'}</td>
                          <td>{r.brand || '—'}</td>
                          <td><code>{r.track_stock}</code></td>
                          <td>{r.stock_quantity === '' ? '—' : r.stock_quantity}</td>
                          <td><code>{r.status}</code></td>
                          <td><code>{r.availability}</code></td>
                          <td className="prd-xl-img-cell" title={r.image || ''}>
                            {r.image || '—'}
                          </td>
                          <td>
                            {r.sequence === '' || r.sequence == null ? '—' : r.sequence}
                          </td>
                          <td>
                            {r.label_printer_enabled ? (
                              <span className="adm-badge adm-badge-green">enable (1)</span>
                            ) : r.label_printer ? (
                              <code>{r.label_printer}</code>
                            ) : (
                              <span style={{ color: '#94a3b8' }}>— (0)</span>
                            )}
                          </td>
                          <td className="prd-xl-err-cell">
                            {r.error_message || '—'}
                          </td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>

            {filteredPreviewRows.length > PREVIEW_PAGE_SIZE && (
              <AdminPagination
                page={Math.min(previewPage, previewTotalPages)}
                totalPages={previewTotalPages}
                total={filteredPreviewRows.length}
                limit={PREVIEW_PAGE_SIZE}
                label="preview rows"
                onPageChange={setPreviewPage}
              />
            )}

            <div style={{ marginTop: 14 }}>
              <LocationPicker
                mode="multi"
                selectedIds={selectedLocationIds}
                onChange={setSelectedLocationIds}
                label="Import Valid Products into Locations *"
              />
            </div>
          </div>
        )}

        {step === 'summary' && importSummary && (
          <div>
            <div className="prd-xl-stat-row">
              <div className="prd-xl-stat-box">
                <span>Total Records</span>
                <strong>{importSummary.total_records}</strong>
              </div>
              <div className="prd-xl-stat-box valid">
                <span>Successfully Imported</span>
                <strong>{importSummary.imported_count}</strong>
              </div>
              <div className="prd-xl-stat-box invalid">
                <span>Failed Records</span>
                <strong>{importSummary.failed_count}</strong>
              </div>
              <div className="prd-xl-stat-box skipped">
                <span>Skipped Records</span>
                <strong>{importSummary.skipped_count}</strong>
              </div>
            </div>

            {(importSummary.failed_rows?.length || 0) > 0 && (
              <div className="adm-modal-section" style={{ marginBottom: 14 }}>
                <div className="adm-modal-section-title" style={{ color: '#991b1b' }}>
                  <FiAlertTriangle /> Failed Records ({importSummary.failed_rows.length})
                </div>
                <div className="prd-xl-summary-list">
                  {importSummary.failed_rows.map((row, idx) => (
                    <div key={`fail-${row.row_number}-${idx}`} className="prd-xl-summary-item fail">
                      <div>
                        <strong>
                          {row.product_name ? row.product_name : `Row #${row.row_number}`}
                        </strong>{' '}
                        <span style={{ color: '#64748b', fontSize: 12 }}>
                          (Row {row.row_number})
                        </span>
                      </div>
                      <div className="prd-xl-err-text">{row.error_message}</div>
                    </div>
                  ))}
                </div>
              </div>
            )}

            {(importSummary.skipped_rows?.length || 0) > 0 && (
              <div className="adm-modal-section" style={{ marginBottom: 0 }}>
                <div className="adm-modal-section-title" style={{ color: '#92400e' }}>
                  <FiAlertTriangle /> Skipped Duplicate Records ({importSummary.skipped_rows.length})
                </div>
                <div className="prd-xl-summary-list">
                  {importSummary.skipped_rows.map((row, idx) => (
                    <div key={`skip-${row.row_number}-${idx}`} className="prd-xl-summary-item skip">
                      <div>
                        <strong>{row.product_name || `Row #${row.row_number}`}</strong>{' '}
                        <span style={{ color: '#64748b', fontSize: 12 }}>
                          (Row {row.row_number})
                        </span>
                      </div>
                      <div style={{ color: '#92400e', fontSize: 12.5, marginTop: 2 }}>
                        {row.error_message}
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            )}

            {(importSummary.failed_rows?.length || 0) === 0 &&
              (importSummary.skipped_rows?.length || 0) === 0 && (
                <div className="prd-xl-all-ok">
                  <FiCheckCircle size={22} />
                  <span>
                    All {importSummary.imported_count} product(s) were validated and imported into your catalog cleanly.
                  </span>
                </div>
              )}
          </div>
        )}
      </AdminModal>

      {/* Category Validation Error Alert Modal */}
      <AdminModal
        open={categoryAlert.open}
        onClose={() => setCategoryAlert({ open: false, messages: [] })}
        title="Category Validation Errors"
        subtitle="The following product categories were not found in your existing Categories list."
        icon={<FiAlertTriangle />}
        iconColor="red"
        size="md"
        zIndex={2600}
        footer={
          <button
            type="button"
            className="adm-btn adm-btn-primary"
            onClick={() => setCategoryAlert({ open: false, messages: [] })}
          >
            Review Preview Table
          </button>
        }
      >
        <div style={{ maxHeight: '42vh', overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 8 }}>
          {categoryAlert.messages.map((msg, i) => (
            <div key={i} className="prd-xl-cat-err-item">
              <FiAlertTriangle size={15} />
              <span>{msg}</span>
            </div>
          ))}
        </div>
      </AdminModal>
    </>
  );
}
