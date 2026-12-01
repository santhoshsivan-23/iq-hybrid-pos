import React, { useState, useEffect, useCallback } from 'react';
import {
  FiFileText,
  FiDownload,
  FiCheckCircle,
  FiClock,
  FiDollarSign,
  FiRotateCcw,
  FiTrendingUp,
  FiShoppingBag,
  FiCreditCard,
  FiBarChart2,
  FiFolder,
  FiBox,
  FiSliders,
  FiPrinter,
  FiEye,
  FiLoader,
  FiFilter,
} from 'react-icons/fi';
import { AdminApi, ADMIN_API_BASE } from '../adminApi';
import { AdminDatePicker, formatMoneyIN, useAdminFeedback } from '../adminUi';
import {
  buildAndDownloadDirectPdf,
  getInclusiveDaysCount,
} from '../utils/directReportPdf';
import './ReportsPage.css';

function formatLocalDate(d) {
  const yyyy = d.getFullYear();
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const dd = String(d.getDate()).padStart(2, '0');
  return `${yyyy}-${mm}-${dd}`;
}

function formatDisplayDate(dateStr) {
  if (!dateStr) return '—';
  const parts = String(dateStr).split('-');
  return parts.length === 3 ? `${parts[2]}-${parts[1]}-${parts[0]}` : dateStr;
}

function formatRangeDisplay(s, e) {
  if (!s) return '—';
  if (!e || s === e) return formatDisplayDate(s);
  return `${formatDisplayDate(s)} → ${formatDisplayDate(e)}`;
}

function formatTimestamp() {
  return new Date().toLocaleString('en-IN', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: true,
  });
}

function formatInt(val) {
  const n = parseInt(val, 10);
  return Number.isNaN(n) ? '0' : n.toLocaleString('en-IN');
}

function loadScript(src) {
  return new Promise((resolve, reject) => {
    const existing = document.querySelector(`script[src="${src}"]`);
    if (existing) {
      resolve();
      return;
    }
    const script = document.createElement('script');
    script.src = src;
    script.onload = () => resolve();
    script.onerror = () => reject(new Error(`Failed to load ${src}`));
    document.head.appendChild(script);
  });
}

const REPORT_TYPE_LABELS = {
  today: "Today's Report",
  products: 'Product Report',
  category: 'Category Report',
  hourly: 'Hourly Report',
  'product-modifiers': 'Product with Modifier Report',
};

const OVER_TEN_DAYS_POPUP_MESSAGE =
  'The selected date range is more than 10 days. The report will be generated as a PDF and can be viewed or downloaded from the View Reports page.';

export default function ReportsPage({ user, businessId, onNavigate }) {
  const { toast } = useAdminFeedback();
  const effectiveBizId = businessId || user?.business_id || '';

  const [reportType, setReportType] = useState('today');
  const [preset, setPreset] = useState('today');
  const [startDate, setStartDate] = useState(() => formatLocalDate(new Date()));
  const [endDate, setEndDate] = useState(() => formatLocalDate(new Date()));
  const [hourlyDate, setHourlyDate] = useState(() => formatLocalDate(new Date()));
  const [selectedDate, setSelectedDate] = useState(() => formatLocalDate(new Date()));
  const [appliedRange, setAppliedRange] = useState(null);
  const [businessInfo, setBusinessInfo] = useState(null);
  const [reportData, setReportData] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  const [submittingJob, setSubmittingJob] = useState(false);
  const [rangeNoticeModal, setRangeNoticeModal] = useState(null);
  const [lastAsyncNotice, setLastAsyncNotice] = useState(null);

  useEffect(() => {
    AdminApi.get('/api/account/modules')
      .then((res) => {
        if (res?.business) setBusinessInfo(res.business);
      })
      .catch(() => {});
  }, []);

  const fetchReport = useCallback(
    async (type = reportType, sDate = startDate, eDate = endDate, singleDt = selectedDate) => {
      if (!effectiveBizId) {
        setError('Business ID is missing from session.');
        setLoading(false);
        return;
      }
      setLoading(true);
      setError('');
      try {
        const qs =
          type === 'product-modifiers'
            ? `?date=${encodeURIComponent(singleDt)}&business_id=${encodeURIComponent(effectiveBizId)}`
            : `?startDate=${encodeURIComponent(sDate)}&endDate=${encodeURIComponent(
                eDate
              )}&business_id=${encodeURIComponent(effectiveBizId)}`;
        const res = await AdminApi.get(`/api/reports/${encodeURIComponent(type)}${qs}`);
        setReportData(res);
      } catch (err) {
        setReportData(null);
        setError(err.message || 'Failed to retrieve report data.');
      } finally {
        setLoading(false);
      }
    },
    [effectiveBizId, reportType, startDate, endDate, selectedDate]
  );

  const handlePresetChange = (key) => {
    setPreset(key);
    const now = new Date();
    const s = new Date();
    const e = new Date();
    if (key === 'yesterday') {
      s.setDate(now.getDate() - 1);
      e.setDate(now.getDate() - 1);
    } else if (key === 'last7') {
      s.setDate(now.getDate() - 6);
    } else if (key === 'thisMonth') {
      s.setDate(1);
    } else if (key === 'custom') {
      return;
    }
    setStartDate(formatLocalDate(s));
    setEndDate(formatLocalDate(e));
  };

  const bizDisplayName =
    businessInfo?.company_name || user?.company_name || 'IQ Restaurant POS';

  const generatedByDisplay =
    user?.username || user?.owner_name || 'Admin';

  const isRangeReport =
    reportType === 'today' || reportType === 'products' || reportType === 'category';
  const isHourlyReport = reportType === 'hourly';
  const isModifierReport = reportType === 'product-modifiers';

  const inclusiveDays = getInclusiveDaysCount(startDate, endDate);
  const isAsyncBackgroundRange = isRangeReport && inclusiveDays > 10;

  const triggerBackgroundPdfGeneration = async (targetType, targetStart, targetEnd, totalDays) => {
    setRangeNoticeModal({
      reportType: targetType,
      reportName: REPORT_TYPE_LABELS[targetType] || 'Report',
      startDate: targetStart,
      endDate: targetEnd,
      days: totalDays,
    });
    setLastAsyncNotice({
      reportName: REPORT_TYPE_LABELS[targetType] || 'Report',
      rangeLabel: formatRangeDisplay(targetStart, targetEnd),
      days: totalDays,
    });

    if (submittingJob) return;
    setSubmittingJob(true);
    try {
      const res = await AdminApi.post('/api/reports/today/generate', {
        startDate: targetStart,
        endDate: targetEnd,
        report_type: targetType,
        filters: {},
      });
      toast(
        res?.message ||
          'Report generation started in the background. View progress on View Reports.'
      );
    } catch (err) {
      toast(err.message || 'Failed to schedule background PDF report.', 'error');
    } finally {
      setSubmittingJob(false);
    }
  };

  const handleApplyDateRange = async () => {
    if (!isRangeReport) return;
    if (!startDate || !endDate) {
      toast('Please select both Start Date and End Date.', 'error');
      return;
    }
    if (startDate > endDate) {
      toast('Start Date cannot be later than End Date.', 'error');
      return;
    }

    const totalDays = getInclusiveDaysCount(startDate, endDate);
    if (totalDays > 10) {
      // > 10 days: do NOT execute normal Business Reports query or display report data
      setReportData(null);
      setAppliedRange(null);
      setError('');
      setLoading(false);
      await triggerBackgroundPdfGeneration(reportType, startDate, endDate, totalDays);
      return;
    }

    // <= 10 days: validate and load Business Reports data directly on screen
    setLastAsyncNotice(null);
    setRangeNoticeModal(null);
    setAppliedRange({ type: reportType, startDate, endDate });
    await fetchReport(reportType, startDate, endDate, selectedDate);
  };

  const handleGenerateReport = async () => {
    if (isHourlyReport) return;

    if (isRangeReport) {
      if (!startDate || !endDate) {
        toast('Please select both Start Date and End Date.', 'error');
        return;
      }
      if (startDate > endDate) {
        toast('Start Date cannot be later than End Date.', 'error');
        return;
      }

      if (inclusiveDays > 10) {
        setReportData(null);
        setAppliedRange(null);
        setError('');
        setLoading(false);
        await triggerBackgroundPdfGeneration(reportType, startDate, endDate, inclusiveDays);
        return;
      }

      const matchesApplied =
        appliedRange &&
        appliedRange.type === reportType &&
        appliedRange.startDate === startDate &&
        appliedRange.endDate === endDate &&
        Boolean(reportData);

      if (!matchesApplied) {
        toast('Please click Apply to load report data for the selected date range first.', 'error');
        return;
      }
    } else if (!reportData) {
      toast('Please wait for report data to load before generating the PDF.', 'error');
      return;
    }

    try {
      await loadScript(`${ADMIN_API_BASE}/portal/js/vendor/jspdf.umd.min.js`);
      await loadScript(`${ADMIN_API_BASE}/portal/js/vendor/jspdf.plugin.autotable.min.js`);
      if (!window.jspdf?.jsPDF) throw new Error('jsPDF unavailable');

      const activeRangeLabel = isModifierReport
        ? formatDisplayDate(selectedDate)
        : formatRangeDisplay(startDate, endDate);

      buildAndDownloadDirectPdf({
        reportType,
        reportData,
        bizDisplayName,
        startDate,
        endDate,
        selectedDate,
        activeRangeLabel,
        generatedByName: generatedByDisplay,
      });
      toast('Report PDF downloaded successfully.');
    } catch (err) {
      toast(err.message || 'Failed to generate PDF.', 'error');
    }
  };

  const handlePrintProductModifierReceipt = () => {
    document.body.classList.add('printing-pm-receipt');
    try {
      window.print();
    } finally {
      setTimeout(() => {
        document.body.classList.remove('printing-pm-receipt');
      }, 300);
    }
  };

  const selectReportTab = (nextType) => {
    setReportType(nextType);
    setError('');
    setReportData(null);
    setAppliedRange(null);
    setLastAsyncNotice(null);
    setRangeNoticeModal(null);

    if (nextType === 'hourly') {
      const todayStr = formatLocalDate(new Date());
      setHourlyDate(todayStr);
      fetchReport('hourly', todayStr, todayStr, selectedDate);
    } else if (nextType === 'product-modifiers') {
      fetchReport('product-modifiers', startDate, endDate, selectedDate);
    } else {
      // Today's Report, Product Report, Category Report load only after clicking Apply
      setLoading(false);
    }
  };

  return (
    <div className="reports-page">
      <header className="rep-header">
        <div className="rep-header-left">
          <div className="rep-header-icon">
            <FiBarChart2 />
          </div>
          <div>
            <h1>Business Reports</h1>
            <p>
              Generate, analyze, and export sales, product, category, hourly, and product with modifier reports.
            </p>
          </div>
        </div>
      </header>

      <div className="rep-nav-strip" role="tablist" aria-label="Reports">
        {[
          { key: 'today', label: "Today's Report" },
          { key: 'products', label: 'Product Report' },
          { key: 'category', label: 'Category Report' },
          { key: 'hourly', label: 'Hourly Report' },
          { key: 'product-modifiers', label: 'Product with Modifier Report' },
        ].map((tab) => (
          <button
            key={tab.key}
            type="button"
            className={`rep-nav-pill ${reportType === tab.key ? 'active' : ''}`}
            onClick={() => selectReportTab(tab.key)}
          >
            {tab.label}
          </button>
        ))}
      </div>

      <section className="rep-card rep-filter-card">
        <div className="rep-filter-heading">
          <span className="rep-filter-heading-icon">
            <FiFileText />
          </span>
          {isHourlyReport || isModifierReport
            ? 'SELECT REPORT & REPORT DATE'
            : 'SELECT REPORT & DATE RANGE'}
        </div>

        <div className="rep-filter-layout">
          <div className="rep-form-group" style={{ minWidth: 235 }}>
            <label>Report Type</label>
            <select
              value={reportType}
              onChange={(e) => selectReportTab(e.target.value)}
            >
              <option value="today">Today&apos;s Report</option>
              <option value="products">Product Report</option>
              <option value="category">Category Report</option>
              <option value="hourly">Hourly Report</option>
              <option value="product-modifiers">Product with Modifier Report</option>
            </select>
          </div>

          {isRangeReport ? (
            <>
              <div className="rep-form-group quick-range">
                <label>Quick Range</label>
                <select value={preset} onChange={(e) => handlePresetChange(e.target.value)}>
                  <option value="today">Today</option>
                  <option value="yesterday">Yesterday</option>
                  <option value="last7">This Week</option>
                  <option value="thisMonth">This Month</option>
                  <option value="custom">Custom Range</option>
                </select>
              </div>

              <div className="rep-form-group" style={{ minWidth: 165 }}>
                <label htmlFor="rep-start-date">Start Date</label>
                <AdminDatePicker
                  id="rep-start-date"
                  size="sm"
                  value={startDate}
                  selectsStart
                  startDate={startDate}
                  endDate={endDate}
                  maxDate={endDate || undefined}
                  placeholder="Start date"
                  onChange={(val) => {
                    setPreset('custom');
                    setStartDate(val);
                  }}
                />
              </div>

              <div className="rep-form-group" style={{ minWidth: 165 }}>
                <label htmlFor="rep-end-date">End Date</label>
                <AdminDatePicker
                  id="rep-end-date"
                  size="sm"
                  value={endDate}
                  selectsEnd
                  startDate={startDate}
                  endDate={endDate}
                  minDate={startDate || undefined}
                  placeholder="End date"
                  onChange={(val) => {
                    setPreset('custom');
                    setEndDate(val);
                  }}
                />
              </div>

              <button
                type="button"
                className="rep-btn rep-btn-primary"
                onClick={handleApplyDateRange}
                disabled={loading || submittingJob}
              >
                <FiFilter /> Apply
              </button>
            </>
          ) : isHourlyReport ? (
            <div className="rep-form-group" style={{ minWidth: 185 }}>
              <label htmlFor="rep-hourly-date">Report Date</label>
              <AdminDatePicker
                id="rep-hourly-date"
                size="sm"
                value={hourlyDate}
                placeholder="Select date"
                onChange={(val) => {
                  const next = val || formatLocalDate(new Date());
                  setHourlyDate(next);
                  fetchReport('hourly', next, next, selectedDate);
                }}
              />
            </div>
          ) : (
            <div className="rep-form-group" style={{ minWidth: 185 }}>
              <label htmlFor="rep-single-date">Report Date</label>
              <AdminDatePicker
                id="rep-single-date"
                size="sm"
                value={selectedDate}
                placeholder="Select date"
                onChange={(val) => {
                  const next = val || formatLocalDate(new Date());
                  setSelectedDate(next);
                  fetchReport('product-modifiers', startDate, endDate, next);
                }}
              />
            </div>
          )}

          <div className="rep-download-wrap">
            {isModifierReport && (
              <button
                type="button"
                className="adm-btn adm-btn-secondary"
                onClick={handlePrintProductModifierReceipt}
              >
                <FiPrinter /> Print Receipt
              </button>
            )}
            {!isHourlyReport && (
              <button
                type="button"
                className="rep-btn rep-btn-download"
                onClick={handleGenerateReport}
                disabled={submittingJob}
              >
                {submittingJob ? <FiLoader className="rep-spin" /> : <FiDownload />}
                {submittingJob ? 'Starting...' : 'Generate Report'}
              </button>
            )}
            {!isModifierReport && onNavigate && (
              <button
                type="button"
                className="rep-btn rep-btn-view-reports"
                onClick={() => onNavigate('view-reports')}
              >
                <FiEye /> View Report
              </button>
            )}
          </div>
        </div>

        {isRangeReport && inclusiveDays > 0 && (
          <div className={`rep-range-mode-note ${isAsyncBackgroundRange ? 'is-async' : ''}`}>
            <FiClock />
            {isAsyncBackgroundRange ? (
              <span>
                Selected range: <strong>{inclusiveDays} days</strong> (&gt; 10 days) — click{' '}
                <strong>Apply</strong> to generate the PDF in the background and view/download it on{' '}
                <strong>View Reports</strong>.
              </span>
            ) : (
              <span>
                Selected range: <strong>{inclusiveDays} {inclusiveDays === 1 ? 'day' : 'days'}</strong> (1–10 days) — click{' '}
                <strong>Apply</strong> to view the report on screen.
              </span>
            )}
          </div>
        )}
      </section>

      {loading ? (
        <div className="rep-card rep-empty-state">Fetching report data…</div>
      ) : error ? (
        <div className="rep-card rep-empty-state" style={{ color: '#dc2626', flexDirection: 'column', gap: 10 }}>
          <span>{error}</span>
          <button
            type="button"
            className="adm-btn adm-btn-secondary adm-btn-sm"
            onClick={() =>
              fetchReport(
                reportType,
                isHourlyReport ? hourlyDate : startDate,
                isHourlyReport ? hourlyDate : endDate,
                selectedDate
              )
            }
          >
            <FiRotateCcw /> Retry
          </button>
        </div>
      ) : reportData ? (
        <>
          {reportType === 'today' && (
            <TodayReportView
              res={reportData}
              bizName={bizDisplayName}
              rangeLabel={formatRangeDisplay(
                appliedRange?.startDate || startDate,
                appliedRange?.endDate || endDate
              )}
            />
          )}
          {reportType === 'products' && (
            <ProductReportView
              res={reportData}
              bizName={bizDisplayName}
              rangeLabel={formatRangeDisplay(
                appliedRange?.startDate || startDate,
                appliedRange?.endDate || endDate
              )}
            />
          )}
          {reportType === 'category' && (
            <CategoryReportView
              res={reportData}
              bizName={bizDisplayName}
              rangeLabel={formatRangeDisplay(
                appliedRange?.startDate || startDate,
                appliedRange?.endDate || endDate
              )}
            />
          )}
          {reportType === 'hourly' && (
            <HourlyReportView
              res={reportData}
              bizName={bizDisplayName}
              rangeLabel={formatDisplayDate(hourlyDate)}
            />
          )}
          {reportType === 'product-modifiers' && (
            <ProductWithModifierReportView
              res={reportData}
              bizName={bizDisplayName}
              bizInfo={businessInfo}
              selectedDateLabel={formatDisplayDate(selectedDate)}
              onPrintReceipt={handlePrintProductModifierReceipt}
            />
          )}
        </>
      ) : isRangeReport ? (
        <div className="rep-card rep-prompt-card">
          {lastAsyncNotice ? (
            <>
              <h3>Background PDF Generation Initiated</h3>
              <p>
                <strong>{lastAsyncNotice.reportName}</strong> for{' '}
                <strong>{lastAsyncNotice.rangeLabel}</strong> ({lastAsyncNotice.days} days) is
                generating in the background. Open the <strong>View Reports</strong> page to view or
                download your generated PDF.
              </p>
              {onNavigate && (
                <button
                  type="button"
                  className="rep-btn rep-btn-view-reports"
                  onClick={() => onNavigate('view-reports')}
                >
                  <FiEye /> Go to View Reports
                </button>
              )}
            </>
          ) : (
            <>
              <h3>Select Date Range &amp; Click Apply</h3>
              <p>
                Choose your Start Date and End Date above, then click <strong>Apply</strong>. Ranges
                up to 10 days display directly on this screen; ranges longer than 10 days generate a
                PDF in the background for the <strong>View Reports</strong> page.
              </p>
            </>
          )}
        </div>
      ) : null}

      {rangeNoticeModal && (
        <div
          className="rep-notice-modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-labelledby="rep-range-notice-title"
          onClick={(e) => {
            if (e.target === e.currentTarget) setRangeNoticeModal(null);
          }}
        >
          <div className="rep-notice-modal">
            <div className="rep-notice-modal-head">
              <div className="rep-notice-modal-icon">
                <FiClock />
              </div>
              <div>
                <h3 id="rep-range-notice-title">Background PDF Generation</h3>
              </div>
            </div>
            <p className="rep-notice-modal-body">{OVER_TEN_DAYS_POPUP_MESSAGE}</p>
            <div className="rep-notice-modal-actions">
              {onNavigate && (
                <button
                  type="button"
                  className="rep-btn rep-btn-view-reports"
                  onClick={() => {
                    setRangeNoticeModal(null);
                    onNavigate('view-reports');
                  }}
                >
                  <FiEye /> View Reports
                </button>
              )}
              <button
                type="button"
                className="rep-btn rep-btn-primary"
                onClick={() => setRangeNoticeModal(null)}
              >
                OK
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

function TodayReportView({ res, bizName, rangeLabel }) {
  const sum = res?.summary || {};
  const zRev = sum.z_report_revenue || {};
  const pBreakdown = sum.payment_breakdown || [];
  const rBreakdown = sum.refund_breakdown || [];

  const grossSales = parseFloat(sum.gross_sales) || 0;
  const totalRefunds = parseFloat(sum.total_refunds) || 0;
  const netSales = parseFloat(sum.net_sales) || 0;
  const totalOrders = parseInt(sum.total_order_count, 10) || 0;
  const expectedCash = parseFloat(sum.expected_cash) || 0;
  const actualCash = sum.actual_cash != null ? parseFloat(sum.actual_cash) : null;
  const discrepancy = sum.discrepancy != null ? parseFloat(sum.discrepancy) : null;
  const status = sum.status || 'Closed';

  const zGross = zRev.gross_sales !== undefined ? parseFloat(zRev.gross_sales) || 0 : grossSales;
  const zDiscount = parseFloat(zRev.discount) || 0;
  const zCoupons = parseFloat(zRev.coupons) || 0;
  const zGst = parseFloat(zRev.gst) || 0;
  const zRoundOff = parseFloat(zRev.round_off !== undefined ? zRev.round_off : sum.round_off || 0) || 0;
  const zNetSales = zGross - zDiscount - zCoupons;
  const zTotalCollection = zNetSales + zGst + zRoundOff;
  const zTaxBk =
    Array.isArray(zRev.tax_breakdown) && zRev.tax_breakdown.length > 0
      ? zRev.tax_breakdown
      : Array.isArray(sum.tax_breakdown)
        ? sum.tax_breakdown
        : [];
  const hasDetailedTaxes = zTaxBk.some((t) => !t.is_default || zTaxBk.length > 1);

  return (
    <>
      <section className="rep-banner">
        <div className="rep-banner-left">
          <div className="rep-banner-icon">
            <FiBarChart2 />
          </div>
          <div className="rep-banner-content">
            <h2>Today&apos;s Sales &amp; Cash Reconciliation</h2>
            <p>
              {bizName} • {sum.shift_number || `Period: ${rangeLabel}`}
            </p>
          </div>
        </div>
        <div className="rep-banner-right">
          <div className="rep-banner-badge open-badge">
            <FiCheckCircle /> Status: {status}
          </div>
          <div className="rep-banner-badge">
            <FiClock /> Generated: {formatTimestamp()}
          </div>
        </div>
      </section>

      <section className="rep-stats-grid">
        <div className="rep-card rep-stat-card">
          <div className="rep-stat-content">
            <p>Gross Sales</p>
            <h2>{formatMoneyIN(grossSales)}</h2>
            <small>Total revenue before refunds</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#18bd83' }}>
            <FiDollarSign />
          </div>
        </div>

        <div className="rep-card rep-stat-card refunds">
          <div className="rep-stat-content">
            <p>Total Refunds</p>
            <h2>{formatMoneyIN(totalRefunds)}</h2>
            <small>{formatInt(sum.total_refund_count || 0)} refund transaction(s)</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#ff526d' }}>
            <FiRotateCcw />
          </div>
        </div>

        <div className="rep-card rep-stat-card net-sales">
          <div className="rep-stat-content">
            <p>Net Sales</p>
            <h2>{formatMoneyIN(netSales)}</h2>
            <small>Gross sales minus total refunds</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#8b5cf6' }}>
            <FiTrendingUp />
          </div>
        </div>

        <div className="rep-card rep-stat-card orders">
          <div className="rep-stat-content">
            <p>Completed Orders</p>
            <h2>{formatInt(totalOrders)}</h2>
            <small>{formatInt(sum.total_refunded_orders || 0)} order(s) refunded</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#f59e0b' }}>
            <FiShoppingBag />
          </div>
        </div>
      </section>

      <section className="rep-two-column">
        <div className="rep-card rep-breakdown-card">
          <div className="rep-section-header">
            <div className="rep-section-title">
              <span className="rep-section-title-icon">
                <FiCreditCard />
              </span>
              Payment Method Breakdown
            </div>
            <span className="rep-count-badge">{pBreakdown.length} methods</span>
          </div>
          {pBreakdown.length === 0 ? (
            <div className="rep-empty-state">No payment records for this period.</div>
          ) : (
            <div className="rep-table-wrap">
              <table className="rep-table">
                <thead>
                  <tr>
                    <th>Method</th>
                    <th className="text-center">Orders</th>
                    <th className="text-right">Total Amount</th>
                    <th className="text-right">% Share</th>
                  </tr>
                </thead>
                <tbody>
                  {pBreakdown.map((pm, idx) => {
                    const amt = parseFloat(pm.total_amount) || 0;
                    const pct = grossSales > 0 ? ((amt / grossSales) * 100).toFixed(1) : '0.0';
                    return (
                      <tr key={idx}>
                        <td>
                          <strong>{pm.payment_method}</strong>
                        </td>
                        <td className="text-center">{formatInt(pm.order_count)}</td>
                        <td className="text-right">{formatMoneyIN(amt)}</td>
                        <td className="text-right rep-amount-green">{pct}%</td>
                      </tr>
                    );
                  })}
                  <tr className="rep-total-row">
                    <td>Total</td>
                    <td className="text-center">{formatInt(totalOrders)}</td>
                    <td className="text-right">{formatMoneyIN(grossSales)}</td>
                    <td className="text-right">100%</td>
                  </tr>
                </tbody>
              </table>
            </div>
          )}
        </div>

        <div className="rep-card rep-breakdown-card">
          <div className="rep-section-header">
            <div className="rep-section-title">
              <span className="rep-section-title-icon" style={{ color: '#e11d48' }}>
                <FiRotateCcw />
              </span>
              Refunds Breakdown
            </div>
            <span className="rep-count-badge">{rBreakdown.length} methods</span>
          </div>
          {rBreakdown.length === 0 ? (
            <div className="rep-empty-state">No refunds recorded for this period.</div>
          ) : (
            <div className="rep-table-wrap">
              <table className="rep-table">
                <thead>
                  <tr>
                    <th>Method</th>
                    <th className="text-center">Orders</th>
                    <th className="text-center">Count</th>
                    <th className="text-right">Amount</th>
                  </tr>
                </thead>
                <tbody>
                  {rBreakdown.map((rm, idx) => (
                    <tr key={idx}>
                      <td>
                        <strong style={{ color: '#e11d48' }}>{rm.payment_method}</strong>
                      </td>
                      <td className="text-center">{formatInt(rm.refunded_order_count || 1)}</td>
                      <td className="text-center">{formatInt(rm.refund_count || 1)}</td>
                      <td className="text-right rep-amount-red">{formatMoneyIN(rm.total_amount)}</td>
                    </tr>
                  ))}
                  <tr className="rep-total-row">
                    <td>Total Refunds</td>
                    <td className="text-center">{formatInt(sum.total_refunded_orders || 0)}</td>
                    <td className="text-center">{formatInt(sum.total_refund_count || 0)}</td>
                    <td className="text-right rep-amount-red">{formatMoneyIN(totalRefunds)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>

      <section className="rep-two-column" style={{ marginTop: 20 }}>
        <div className="rep-card rep-breakdown-card">
          <div className="rep-section-header">
            <div className="rep-section-title">
              <span className="rep-section-title-icon">
                <FiBarChart2 />
              </span>
              Revenue &amp; Deductions Breakdown
            </div>
            <span className="rep-count-badge">Z-Report</span>
          </div>
          <div className="rep-table-wrap">
            <table className="rep-table">
              <tbody>
                <tr>
                  <td>Gross Sales (Items Total)</td>
                  <td className="text-right">{formatMoneyIN(zGross)}</td>
                </tr>
                <tr>
                  <td>Discounts (Item &amp; Cart)</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(zDiscount)}</td>
                </tr>
                <tr>
                  <td>Coupons &amp; Vouchers</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(zCoupons)}</td>
                </tr>
                <tr>
                  <td>Tax / GST Collection</td>
                  <td className="text-right rep-amount-green">+ {formatMoneyIN(zGst)}</td>
                </tr>
                {hasDetailedTaxes &&
                  zTaxBk.map((t, i) => {
                    const tAmt = parseFloat(t.tax_amount) || 0;
                    if (tAmt <= 0) return null;
                    const tPct = parseFloat(t.percentage);
                    return (
                      <tr key={i}>
                        <td style={{ paddingLeft: 26, color: '#64748b' }}>
                          ↳ {t.name || 'Tax'}
                          {Number.isFinite(tPct) && tPct > 0 ? ` (${parseFloat(tPct.toFixed(4))}%)` : ''}
                        </td>
                        <td className="text-right" style={{ color: '#0284c7' }}>
                          + {formatMoneyIN(tAmt)}
                        </td>
                      </tr>
                    );
                  })}
                <tr>
                  <td>Round Off Adjustment</td>
                  <td className="text-right">{formatMoneyIN(zRoundOff)}</td>
                </tr>
                <tr className="rep-total-row">
                  <td>Net Sales (Excl. GST)</td>
                  <td className="text-right">{formatMoneyIN(zNetSales)}</td>
                </tr>
                <tr className="rep-net-row">
                  <td>Total Net Collection</td>
                  <td className="text-right">{formatMoneyIN(zTotalCollection)}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div className="rep-card rep-breakdown-card">
          <div className="rep-section-header">
            <div className="rep-section-title">
              <span className="rep-section-title-icon">
                <FiDollarSign />
              </span>
              Cash Drawer Reconciliation
            </div>
            <span className="rep-count-badge">Drawer Float</span>
          </div>
          <div className="rep-table-wrap">
            <table className="rep-table">
              <tbody>
                <tr>
                  <td>Opening Float</td>
                  <td className="text-right">{formatMoneyIN(sum.opening_float)}</td>
                </tr>
                <tr>
                  <td>Cash In (Additions)</td>
                  <td className="text-right rep-amount-green">+ {formatMoneyIN(sum.cash_in)}</td>
                </tr>
                <tr>
                  <td>Cash Out (Payouts &amp; Drops)</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(sum.cash_out)}</td>
                </tr>
                <tr>
                  <td>Cash Sales ({formatInt(sum.cash_order_count || 0)} orders)</td>
                  <td className="text-right rep-amount-green">+ {formatMoneyIN(sum.cash_sales)}</td>
                </tr>
                <tr>
                  <td>Cash Refunds ({formatInt(sum.cash_refund_count || 0)} refunds)</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(sum.cash_refunds)}</td>
                </tr>
                <tr className="rep-total-row">
                  <td>Expected Cash in Drawer</td>
                  <td className="text-right">{formatMoneyIN(expectedCash)}</td>
                </tr>
                <tr>
                  <td>Actual Counted Cash</td>
                  <td className="text-right" style={{ color: actualCash == null ? '#94a3b8' : undefined }}>
                    {actualCash != null ? formatMoneyIN(actualCash) : 'Shift Active (Uncounted)'}
                  </td>
                </tr>
                <tr className="rep-net-row">
                  <td>Variance / Discrepancy</td>
                  <td className="text-right">{discrepancy != null ? formatMoneyIN(discrepancy) : '—'}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>
    </>
  );
}

function ProductWithModifierReportView({
  res,
  bizName,
  bizInfo,
  selectedDateLabel,
  onPrintReceipt,
}) {
  const normalProds = res?.normal_products || [];
  const comboProds = res?.combo_products || [];
  const sum = res?.summary || {};
  const productSales = parseFloat(sum.product_sales ?? sum.base_products_total) || 0;
  const modifierSales = parseFloat(sum.modifier_sales ?? sum.modifiers_total) || 0;
  const grandTotal = parseFloat(sum.grand_total ?? productSales + modifierSales) || 0;
  const totalProdQty = parseInt(sum.total_product_qty, 10) || 0;
  const totalModQty = parseInt(sum.total_modifier_qty, 10) || 0;
  const hasRows = normalProds.length > 0 || comboProds.length > 0;

  const bizAddr = bizInfo?.address || bizInfo?.addr_line1 || '';
  const bizPhone = bizInfo?.phone || '';

  return (
    <>
      <section className="rep-banner">
        <div className="rep-banner-left">
          <div className="rep-banner-icon">
            <FiSliders />
          </div>
          <div className="rep-banner-content">
            <h2>Product with Modifier Report</h2>
            <p>
              {bizName} • Report Date: {selectedDateLabel}
            </p>
          </div>
        </div>
        <div className="rep-banner-right">
          <div className="rep-banner-badge open-badge">
            Report Date: {selectedDateLabel}
          </div>
          <div className="rep-banner-badge">
            <FiClock /> Generated: {formatTimestamp()}
          </div>
        </div>
      </section>

      <section className="rep-stats-grid">
        <div className="rep-card rep-stat-card">
          <div className="rep-stat-content">
            <p>Product Sales</p>
            <h2>{formatMoneyIN(productSales)}</h2>
            <small>{formatInt(totalProdQty)} product units sold</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#18bd83' }}>
            <FiBox />
          </div>
        </div>

        <div className="rep-card rep-stat-card net-sales">
          <div className="rep-stat-content">
            <p>Modifier Sales</p>
            <h2>{formatMoneyIN(modifierSales)}</h2>
            <small>{formatInt(totalModQty)} modifier selections</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#8b5cf6' }}>
            <FiSliders />
          </div>
        </div>

        <div className="rep-card rep-stat-card orders">
          <div className="rep-stat-content">
            <p>Grand Total</p>
            <h2>{formatMoneyIN(grandTotal)}</h2>
            <small>Overall product &amp; modifier sales</small>
          </div>
          <div className="rep-stat-icon" style={{ color: '#f59e0b' }}>
            <FiDollarSign />
          </div>
        </div>
      </section>

      <div className="pm-report-layout">
        <div className="rep-card rep-breakdown-card pm-main-table-card" style={{ marginBottom: 0 }}>
          <div className="rep-section-header">
            <div className="rep-section-title">
              <span className="rep-section-title-icon">
                <FiBarChart2 />
              </span>
              Product and Modifier Breakdown
            </div>
            <span className="rep-count-badge">{selectedDateLabel}</span>
          </div>

          {!hasRows ? (
            <div className="rep-empty-state">
              No product or modifier sales recorded for {selectedDateLabel}.
            </div>
          ) : (
            <div className="rep-table-wrap">
              <table className="rep-table">
                <thead>
                  <tr>
                    <th>Product / Modifier</th>
                    <th className="text-center">Qty</th>
                    <th className="text-right">Amount</th>
                  </tr>
                </thead>
                <tbody>
                  {normalProds.map((p, idx) => (
                    <React.Fragment key={`pm-np-${idx}`}>
                      <tr>
                        <td><strong>{p.product_name}</strong></td>
                        <td className="text-center"><strong>{formatInt(p.net_qty)}</strong></td>
                        <td className="text-right"><strong>{formatMoneyIN(p.base_net_total)}</strong></td>
                      </tr>
                      {(p.modifiers || []).map((m, mIdx) => (
                        <tr key={`pm-np-${idx}-m-${mIdx}`} style={{ background: '#f8fafc' }}>
                          <td style={{ paddingLeft: 28, color: '#475569', fontSize: 12.5 }}>
                            ↳ {m.modifier_name}
                          </td>
                          <td className="text-center" style={{ color: '#475569', fontSize: 12.5 }}>
                            {formatInt(m.qty)}
                          </td>
                          <td className="text-right" style={{ color: '#475569', fontSize: 12.5 }}>
                            {formatMoneyIN(m.total)}
                          </td>
                        </tr>
                      ))}
                    </React.Fragment>
                  ))}

                  {comboProds.map((c, idx) => (
                    <React.Fragment key={`pm-cp-${idx}`}>
                      <tr>
                        <td><strong>[Combo] {c.combo_name}</strong></td>
                        <td className="text-center"><strong>{formatInt(c.net_qty)}</strong></td>
                        <td className="text-right"><strong>{formatMoneyIN(c.base_net_total)}</strong></td>
                      </tr>
                      {(c.included_items || []).map((inc, iIdx) =>
                        (inc.modifiers || []).map((m, mIdx) => (
                          <tr key={`pm-cp-${idx}-inc-${iIdx}-m-${mIdx}`} style={{ background: '#f8fafc' }}>
                            <td style={{ paddingLeft: 28, color: '#475569', fontSize: 12.5 }}>
                              ↳ {inc.included_product_name ? `${inc.included_product_name} · ` : ''}{m.modifier_name}
                            </td>
                            <td className="text-center" style={{ color: '#475569', fontSize: 12.5 }}>
                              {formatInt(m.qty)}
                            </td>
                            <td className="text-right" style={{ color: '#475569', fontSize: 12.5 }}>
                              {formatMoneyIN(m.total)}
                            </td>
                          </tr>
                        ))
                      )}
                    </React.Fragment>
                  ))}

                  <tr className="rep-total-row">
                    <td>Product Sales</td>
                    <td className="text-center">{formatInt(totalProdQty)}</td>
                    <td className="text-right">{formatMoneyIN(productSales)}</td>
                  </tr>
                  <tr className="rep-total-row">
                    <td>Modifier Sales</td>
                    <td className="text-center">{formatInt(totalModQty)}</td>
                    <td className="text-right">{formatMoneyIN(modifierSales)}</td>
                  </tr>
                  <tr className="rep-net-row">
                    <td>Grand Total</td>
                    <td className="text-center" />
                    <td className="text-right">{formatMoneyIN(grandTotal)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          )}
        </div>

        <div className="rep-card rep-breakdown-card pm-receipt-card" style={{ marginBottom: 0 }}>
          <div className="rep-section-header pm-receipt-actions">
            <div className="rep-section-title">Report Receipt</div>
            <button
              type="button"
              className="adm-btn adm-btn-secondary adm-btn-sm"
              onClick={onPrintReceipt}
            >
              <FiPrinter /> Print Receipt
            </button>
          </div>
          <div style={{ padding: 16, background: '#f8fafc' }}>
            <div className="pm-receipt-paper">
              <div className="pm-receipt-center">
                <div style={{ fontSize: 14, fontWeight: 800 }}>{bizName}</div>
                {bizAddr ? <div style={{ fontSize: 11, color: '#475569' }}>{bizAddr}</div> : null}
                {bizPhone ? <div style={{ fontSize: 11, color: '#475569' }}>Tel: {bizPhone}</div> : null}
              </div>
              <div className="pm-receipt-divider-double" />
              <div className="pm-receipt-center" style={{ fontWeight: 800, fontSize: 12.5 }}>
                PRODUCT WITH MODIFIER REPORT
              </div>
              <div className="pm-receipt-divider" />
              <div className="pm-receipt-meta-row">
                <span>Report Date:</span>
                <strong>{selectedDateLabel}</strong>
              </div>
              <div className="pm-receipt-meta-row">
                <span>Generated:</span>
                <span>{formatTimestamp()}</span>
              </div>
              <div className="pm-receipt-divider" />

              <table className="pm-receipt-table">
                <thead>
                  <tr>
                    <th>Product / Modifier</th>
                    <th className="num">Qty</th>
                    <th className="num">Amount</th>
                  </tr>
                </thead>
                <tbody>
                  {!hasRows ? (
                    <tr>
                      <td colSpan={3} style={{ textAlign: 'center', padding: '18px 4px', color: '#64748b' }}>
                        No sales for {selectedDateLabel}
                      </td>
                    </tr>
                  ) : (
                    <>
                      {normalProds.map((p, idx) => (
                        <React.Fragment key={`rc-np-${idx}`}>
                          <tr>
                            <td><strong>{p.product_name}</strong></td>
                            <td className="num"><strong>{formatInt(p.net_qty)}</strong></td>
                            <td className="num"><strong>{formatMoneyPdf(p.base_net_total)}</strong></td>
                          </tr>
                          {(p.modifiers || []).map((m, mIdx) => (
                            <tr key={`rc-np-${idx}-m-${mIdx}`} className="mod-sub-row">
                              <td style={{ paddingLeft: 14 }}>↳ {m.modifier_name}</td>
                              <td className="num">{formatInt(m.qty)}</td>
                              <td className="num">{formatMoneyPdf(m.total)}</td>
                            </tr>
                          ))}
                        </React.Fragment>
                      ))}
                      {comboProds.map((c, idx) => (
                        <React.Fragment key={`rc-cp-${idx}`}>
                          <tr>
                            <td><strong>[Combo] {c.combo_name}</strong></td>
                            <td className="num"><strong>{formatInt(c.net_qty)}</strong></td>
                            <td className="num"><strong>{formatMoneyPdf(c.base_net_total)}</strong></td>
                          </tr>
                          {(c.included_items || []).map((inc, iIdx) =>
                            (inc.modifiers || []).map((m, mIdx) => (
                              <tr key={`rc-cp-${idx}-inc-${iIdx}-m-${mIdx}`} className="mod-sub-row">
                                <td style={{ paddingLeft: 14 }}>
                                  ↳ {inc.included_product_name ? `${inc.included_product_name} · ` : ''}{m.modifier_name}
                                </td>
                                <td className="num">{formatInt(m.qty)}</td>
                                <td className="num">{formatMoneyPdf(m.total)}</td>
                              </tr>
                            ))
                          )}
                        </React.Fragment>
                      ))}
                    </>
                  )}
                </tbody>
              </table>

              <div className="pm-receipt-divider" />
              <div className="pm-receipt-summary-row">
                <span>Product Total</span>
                <span>{formatMoneyPdf(productSales)}</span>
              </div>
              <div className="pm-receipt-summary-row">
                <span>Modifier Total</span>
                <span>{formatMoneyPdf(modifierSales)}</span>
              </div>
              <div className="pm-receipt-summary-row grand">
                <span>GRAND TOTAL</span>
                <span>{formatMoneyPdf(grandTotal)}</span>
              </div>
              <div className="pm-receipt-divider-double" />
            </div>
          </div>
        </div>
      </div>
    </>
  );
}

function ProductReportView({ res, bizName, rangeLabel }) {
  const cats = res?.categories || [];
  const sum = res?.summary || {};
  const totalSales = parseFloat(sum.total_product_sales) || 0;
  const totalNetQty = parseInt(sum.total_net_qty, 10) || 0;
  const totalQty = parseInt(sum.total_qty, 10) || 0;
  const totalRefundQty = parseInt(sum.total_refund_qty, 10) || 0;
  const totalProducts = parseInt(sum.total_products, 10) || 0;

  return (
    <>
      <section className="rep-banner">
        <div className="rep-banner-left">
          <div className="rep-banner-icon">
            <FiBox />
          </div>
          <div className="rep-banner-content">
            <h2>Product Sales &amp; Quantity Performance</h2>
            <p>
              {bizName} • Period: {rangeLabel}
            </p>
          </div>
        </div>
        <div className="rep-banner-right">
          <div className="rep-banner-badge open-badge">{totalProducts} Unique Products Sold</div>
          <div className="rep-banner-badge">
            <FiClock /> Generated: {formatTimestamp()}
          </div>
        </div>
      </section>

      <section className="rep-stats-grid">
        <div className="rep-card rep-stat-card">
          <div className="rep-stat-content">
            <p>Net Product Sales</p>
            <h2>{formatMoneyIN(totalSales)}</h2>
            <small>Total excluding refunds</small>
          </div>
        </div>
        <div className="rep-card rep-stat-card net-sales">
          <div className="rep-stat-content">
            <p>Net Quantity Sold</p>
            <h2>{formatInt(totalNetQty)}</h2>
            <small>
              {formatInt(totalQty)} gross - {formatInt(totalRefundQty)} refunded
            </small>
          </div>
        </div>
        <div className="rep-card rep-stat-card orders">
          <div className="rep-stat-content">
            <p>Products Active</p>
            <h2>{formatInt(totalProducts)}</h2>
            <small>Across {cats.length} categories</small>
          </div>
        </div>
        <div className="rep-card rep-stat-card refunds">
          <div className="rep-stat-content">
            <p>Refunded Items</p>
            <h2>{formatInt(totalRefundQty)}</h2>
            <small>{totalQty > 0 ? ((totalRefundQty / totalQty) * 100).toFixed(1) : 0}% refund rate</small>
          </div>
        </div>
      </section>

      {cats.length === 0 ? (
        <div className="rep-card rep-empty-state">No product sales recorded for this date range.</div>
      ) : (
        cats.map((cat, idx) => (
          <div key={idx} className="rep-card rep-breakdown-card">
            <div className="rep-section-header">
              <div className="rep-section-title">
                <span className="rep-section-title-icon">
                  <FiFolder />
                </span>
                {cat.category_name}
                <span className="rep-count-badge">{(cat.products || []).length} items</span>
              </div>
              <div style={{ display: 'flex', gap: 12, alignItems: 'center', fontSize: 13 }}>
                <span>
                  Net Qty: <strong>{formatInt(cat.total_net_qty)}</strong>
                </span>
                <strong>{formatMoneyIN(cat.total_amount)}</strong>
                <span className="rep-count-badge">{cat.percentage_share}% share</span>
              </div>
            </div>
            <div className="rep-table-wrap">
              <table className="rep-table">
                <thead>
                  <tr>
                    <th>Product Name</th>
                    <th className="text-center">Qty Sold</th>
                    <th className="text-center">Refund Qty</th>
                    <th className="text-center">Net Qty</th>
                    <th className="text-right">Net Sales</th>
                  </tr>
                </thead>
                <tbody>
                  {(cat.products || []).map((p, i) => (
                    <tr key={i}>
                      <td>
                        <strong>{p.product_name}</strong>
                      </td>
                      <td className="text-center">{formatInt(p.qty_sold)}</td>
                      <td className={`text-center ${p.refund_qty > 0 ? 'rep-amount-red' : ''}`}>
                        {formatInt(p.refund_qty)}
                      </td>
                      <td className="text-center">
                        <strong>{formatInt(p.net_qty)}</strong>
                      </td>
                      <td className="text-right">
                        <strong>{formatMoneyIN(p.net_amount)}</strong>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        ))
      )}
    </>
  );
}

function CategoryReportView({ res, bizName, rangeLabel }) {
  const cats = res?.categories || [];
  const sum = res?.summary || {};
  const totalSales = parseFloat(sum.total_product_sales) || 0;

  return (
    <>
      <section className="rep-banner">
        <div className="rep-banner-left">
          <div className="rep-banner-icon">
            <FiFolder />
          </div>
          <div className="rep-banner-content">
            <h2>Category Performance &amp; Revenue Breakdown</h2>
            <p>
              {bizName} • Period: {rangeLabel}
            </p>
          </div>
        </div>
        <div className="rep-banner-right">
          <div className="rep-banner-badge open-badge">{cats.length} Categories Active</div>
          <div className="rep-banner-badge">
            <FiClock /> Generated: {formatTimestamp()}
          </div>
        </div>
      </section>

      <div className="rep-card rep-breakdown-card">
        <div className="rep-section-header">
          <div className="rep-section-title">Category Performance Summary</div>
          <span className="rep-count-badge">{cats.length} categories</span>
        </div>
        {cats.length === 0 ? (
          <div className="rep-empty-state">No category sales recorded for this date range.</div>
        ) : (
          <div className="rep-table-wrap">
            <table className="rep-table">
              <thead>
                <tr>
                  <th>Category</th>
                  <th className="text-center">Products</th>
                  <th className="text-center">Sold Qty</th>
                  <th className="text-center">Refund Qty</th>
                  <th className="text-center">Net Qty</th>
                  <th className="text-right">Net Sales</th>
                  <th className="text-right">% Share</th>
                </tr>
              </thead>
              <tbody>
                {cats.map((c, idx) => {
                  const share = parseFloat(c.percentage_share) || 0;
                  return (
                    <tr key={idx}>
                      <td>
                        <strong>{c.category_name}</strong>
                      </td>
                      <td className="text-center">{formatInt(c.product_count)}</td>
                      <td className="text-center">{formatInt(c.total_qty)}</td>
                      <td className="text-center">{formatInt(c.total_refund_qty)}</td>
                      <td className="text-center">
                        <strong>{formatInt(c.total_net_qty)}</strong>
                      </td>
                      <td className="text-right">
                        <strong>{formatMoneyIN(c.total_amount)}</strong>
                      </td>
                      <td className="text-right">
                        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
                          <div className="rep-progress-track">
                            <div
                              className="rep-progress-fill"
                              style={{ width: `${Math.min(100, share)}%` }}
                            />
                          </div>
                          <strong>{share}%</strong>
                        </div>
                      </td>
                    </tr>
                  );
                })}
                <tr className="rep-total-row">
                  <td>Total</td>
                  <td className="text-center">{formatInt(sum.total_products)}</td>
                  <td className="text-center">{formatInt(sum.total_qty)}</td>
                  <td className="text-center">{formatInt(sum.total_refund_qty)}</td>
                  <td className="text-center">{formatInt(sum.total_net_qty)}</td>
                  <td className="text-right rep-amount-green">{formatMoneyIN(totalSales)}</td>
                  <td className="text-right">100%</td>
                </tr>
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}

function HourlyReportView({ res, bizName, rangeLabel }) {
  const hours = res?.hours || [];
  const sum = res?.summary || {};
  let peakHour = null;
  let peakSales = -1;
  hours.forEach((h) => {
    const s = parseFloat(h.net_sales) || 0;
    if (s > peakSales) {
      peakSales = s;
      peakHour = h;
    }
  });

  return (
    <>
      <section className="rep-banner">
        <div className="rep-banner-left">
          <div className="rep-banner-icon">
            <FiClock />
          </div>
          <div className="rep-banner-content">
            <h2>Hourly Sales &amp; Peak Performance Breakdown</h2>
            <p>
              {bizName} • Period: {rangeLabel}
            </p>
          </div>
        </div>
        <div className="rep-banner-right">
          {peakHour && (
            <div className="rep-banner-badge open-badge">
              Peak: {peakHour.label} ({formatMoneyIN(peakSales)})
            </div>
          )}
          <div className="rep-banner-badge">
            <FiClock /> Generated: {formatTimestamp()}
          </div>
        </div>
      </section>

      <div className="rep-card rep-breakdown-card">
        <div className="rep-section-header">
          <div className="rep-section-title">Hour-by-Hour Sales Breakdown</div>
          <span className="rep-count-badge">{hours.length} Active Hours</span>
        </div>
        {hours.length === 0 ? (
          <div className="rep-empty-state">No hourly sales recorded for this date range.</div>
        ) : (
          <div className="rep-table-wrap">
            <table className="rep-table">
              <thead>
                <tr>
                  <th>Time Window</th>
                  <th className="text-center">Orders</th>
                  <th className="text-right">Gross Sales</th>
                  <th className="text-right">GST / Tax</th>
                  <th className="text-right">Discount</th>
                  <th className="text-right">Coupon</th>
                  <th className="text-right">Credits</th>
                  <th className="text-right">Net Sales</th>
                </tr>
              </thead>
              <tbody>
                {hours.map((h, i) => {
                  const isPeak = peakHour && peakHour.hour === h.hour;
                  return (
                    <tr key={i} style={isPeak ? { background: '#fefce8' } : undefined}>
                      <td>
                        <strong>{h.label}</strong>
                        {isPeak && <span className="rep-peak-badge">Peak</span>}
                      </td>
                      <td className="text-center">{formatInt(h.order_count)}</td>
                      <td className="text-right">{formatMoneyIN(h.gross_sales)}</td>
                      <td className="text-right">{formatMoneyIN(h.gst)}</td>
                      <td className="text-right rep-amount-red">
                        {parseFloat(h.discount) > 0 ? `- ${formatMoneyIN(h.discount)}` : '₹0.00'}
                      </td>
                      <td className="text-right rep-amount-red">
                        {parseFloat(h.coupon) > 0 ? `- ${formatMoneyIN(h.coupon)}` : '₹0.00'}
                      </td>
                      <td className="text-right">{formatMoneyIN(h.credits)}</td>
                      <td className="text-right">
                        <strong>{formatMoneyIN(h.net_sales)}</strong>
                      </td>
                    </tr>
                  );
                })}
                <tr className="rep-total-row">
                  <td>Total ({hours.length} Hours)</td>
                  <td className="text-center">{formatInt(sum.total_orders)}</td>
                  <td className="text-right">{formatMoneyIN(sum.gross_sales)}</td>
                  <td className="text-right">{formatMoneyIN(sum.gst)}</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(sum.discount)}</td>
                  <td className="text-right rep-amount-red">- {formatMoneyIN(sum.coupon)}</td>
                  <td className="text-right">{formatMoneyIN(sum.credits)}</td>
                  <td className="text-right rep-amount-green">{formatMoneyIN(sum.net_sales)}</td>
                </tr>
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}
