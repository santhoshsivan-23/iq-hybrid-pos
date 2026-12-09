import React, { useState, useEffect, useCallback, useRef } from 'react';
import {
  FiFileText,
  FiDownload,
  FiCheckCircle,
  FiClock,
  FiRotateCcw,
  FiEye,
  FiRefreshCw,
  FiAlertCircle,
  FiLoader,
  FiX,
  FiChevronLeft,
  FiChevronRight,
  FiArrowLeft,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { LocationBadges, useAdminFeedback } from '../adminUi';
import './ReportsPage.css';

function formatInt(val) {
  const n = parseInt(val, 10);
  return Number.isNaN(n) ? '0' : n.toLocaleString('en-IN');
}

function formatCreatedAt(val) {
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

export default function ViewReportsPage({ user, businessId, onNavigate }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion } = useAdminLocation();
  const effectiveBizId = businessId || user?.business_id || '';

  const [generatedJobs, setGeneratedJobs] = useState([]);
  const [activeJobs, setActiveJobs] = useState([]);
  const [jobsLoading, setJobsLoading] = useState(true);
  const [jobsPage, setJobsPage] = useState(1);
  const [jobsPagination, setJobsPagination] = useState({
    page: 1,
    pageSize: 10,
    total: 0,
    totalPages: 1,
  });
  const [jobsTypeFilter, setJobsTypeFilter] = useState('all');
  const [retryingJobId, setRetryingJobId] = useState(null);
  const [downloadingJobId, setDownloadingJobId] = useState(null);
  const [viewingJobId, setViewingJobId] = useState(null);
  const [previewModal, setPreviewModal] = useState(null);

  const prevActiveIdsRef = useRef(new Set());
  const previewBlobUrlRef = useRef(null);

  const fetchGeneratedReports = useCallback(
    async (
      targetPage = jobsPage,
      targetType = jobsTypeFilter,
      { silent = false } = {}
    ) => {
      if (!effectiveBizId) {
        setJobsLoading(false);
        return;
      }
      if (!silent) setJobsLoading(true);
      try {
        const qs = new URLSearchParams({
          page: String(targetPage),
          pageSize: '10',
        });
        if (targetType && targetType !== 'all') {
          qs.set('report_type', targetType);
        }
        const res = await AdminApi.get(`/api/reports/today/generated?${qs.toString()}`);
        const items = res?.items || [];
        const active = res?.activeJobs || [];

        const nextActiveIds = new Set(active.map((a) => a.id));
        const prevActiveIds = prevActiveIdsRef.current;
        if (prevActiveIds.size > 0) {
          for (const prevId of prevActiveIds) {
            if (!nextActiveIds.has(prevId)) {
              const settled = items.find((it) => it.id === prevId);
              if (settled?.status === 'Completed') {
                toast(
                  `${settled.report_name} PDF (${settled.date_range_label}) is ready to view & download.`
                );
              } else if (settled?.status === 'Failed') {
                toast(`${settled.report_name} generation failed.`, 'error');
              }
            }
          }
        }
        prevActiveIdsRef.current = nextActiveIds;

        setGeneratedJobs(items);
        setActiveJobs(active);
        if (res?.pagination) {
          setJobsPagination(res.pagination);
        }
      } catch (err) {
        if (!silent) {
          toast(err.message || 'Failed to load generated reports.', 'error');
        }
      } finally {
        if (!silent) setJobsLoading(false);
      }
    },
    [effectiveBizId, jobsPage, jobsTypeFilter, toast]
  );

  useEffect(() => {
    let active = true;
    const loadInitial = async () => {
      if (!active) return;
      await fetchGeneratedReports(jobsPage, jobsTypeFilter, { silent: true });
      if (active) setJobsLoading(false);
    };
    loadInitial();
    return () => {
      active = false;
    };
  }, [jobsPage, jobsTypeFilter, fetchGeneratedReports, locVersion]);

  const hasPendingOrProcessing =
    activeJobs.length > 0 ||
    generatedJobs.some((j) => j.status === 'Pending' || j.status === 'Processing');

  useEffect(() => {
    if (!hasPendingOrProcessing || !effectiveBizId) return undefined;
    const timer = setInterval(() => {
      fetchGeneratedReports(jobsPage, jobsTypeFilter, { silent: true });
    }, 3000);
    return () => clearInterval(timer);
  }, [hasPendingOrProcessing, effectiveBizId, jobsPage, jobsTypeFilter, fetchGeneratedReports]);

  useEffect(() => {
    return () => {
      if (previewBlobUrlRef.current) {
        URL.revokeObjectURL(previewBlobUrlRef.current);
        previewBlobUrlRef.current = null;
      }
    };
  }, []);

  const handleViewGeneratedJob = async (job) => {
    setViewingJobId(job.id);
    try {
      const { blob, filename } = await AdminApi.fetchBlob(
        `/api/reports/today/generated/${job.id}/view`,
        job.location_id ? { locationId: job.location_id } : undefined
      );
      if (previewBlobUrlRef.current) {
        URL.revokeObjectURL(previewBlobUrlRef.current);
      }
      const blobUrl = URL.createObjectURL(blob);
      previewBlobUrlRef.current = blobUrl;
      setPreviewModal({
        jobId: job.id,
        title: `${job.report_name} (${job.date_range_label})`,
        blobUrl,
        filename,
      });
    } catch (err) {
      toast(err.message || 'Failed to open report PDF.', 'error');
    } finally {
      setViewingJobId(null);
    }
  };

  const handleDownloadGeneratedJob = async (job) => {
    setDownloadingJobId(job.id);
    try {
      const { blob, filename } = await AdminApi.fetchBlob(
        `/api/reports/today/generated/${job.id}/download`,
        job.location_id ? { locationId: job.location_id } : undefined
      );
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download =
        filename ||
        `${job.report_type || 'report'}_${job.start_date || ''}_to_${job.end_date || ''}.pdf`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      toast('Generated PDF downloaded successfully.');
    } catch (err) {
      toast(err.message || 'Failed to download generated PDF.', 'error');
    } finally {
      setDownloadingJobId(null);
    }
  };

  const handleRetryGeneratedJob = async (job) => {
    setRetryingJobId(job.id);
    try {
      const res = await AdminApi.post(`/api/reports/today/generated/${job.id}/retry`, {});
      toast(res?.message || 'Report generation queued for retry.');
      await fetchGeneratedReports(jobsPage, jobsTypeFilter);
    } catch (err) {
      toast(err.message || 'Failed to retry report generation.', 'error');
    } finally {
      setRetryingJobId(null);
    }
  };

  const closePreviewModal = () => {
    if (previewBlobUrlRef.current) {
      URL.revokeObjectURL(previewBlobUrlRef.current);
      previewBlobUrlRef.current = null;
    }
    setPreviewModal(null);
  };

  return (
    <div className="reports-page">
      <header className="rep-header rep-header-between">
        <div className="rep-header-left">
          <div className="rep-header-icon">
            <FiFileText />
          </div>
          <div>
            <h1>View Reports</h1>
            <p>
              Track background PDF report jobs and view or download all previously generated reports.
            </p>
          </div>
        </div>
        {onNavigate && (
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            onClick={() => onNavigate('reports')}
          >
            <FiArrowLeft /> Back to Reports
          </button>
        )}
      </header>

      {activeJobs.length > 0 && (
        <section className="rep-active-banner" aria-live="polite" style={{ marginTop: 0, marginBottom: 18 }}>
          <div className="rep-active-banner-head">
            <div className="rep-active-banner-title">
              <FiLoader className="rep-spin" />
              <span>Currently Generating Reports ({activeJobs.length})</span>
            </div>
            <span style={{ fontSize: 12, fontWeight: 500 }}>Auto-updating every 3s</span>
          </div>
          <div className="rep-active-jobs-list">
            {activeJobs.map((aj) => (
              <div key={aj.id} className="rep-active-job-item">
                <div className="rep-active-job-meta">
                  <strong>{aj.report_name}</strong>
                  <span className="rep-count-badge">{aj.date_range_label}</span>
                  <span
                    className={`rep-status-pill ${
                      aj.status === 'Processing' ? 'is-processing' : 'is-pending'
                    }`}
                  >
                    {aj.status}
                  </span>
                  <span style={{ color: '#64748b', fontSize: 12 }}>
                    by {aj.generated_by}
                  </span>
                </div>
                <div className="rep-active-job-progress">
                  <div className="rep-job-progress-bar">
                    <div
                      className="rep-job-progress-bar-fill"
                      style={{ width: `${Math.max(4, aj.progress || 0)}%` }}
                    />
                  </div>
                  <strong style={{ fontSize: 12.5, minWidth: 34, textAlign: 'right' }}>
                    {aj.progress || 0}%
                  </strong>
                </div>
              </div>
            ))}
          </div>
        </section>
      )}

      <section className="rep-card rep-breakdown-card">
        <div className="rep-section-header">
          <div className="rep-section-title">
            <span className="rep-section-title-icon">
              <FiFileText />
            </span>
            Generated Reports
            <span className="rep-count-badge">{formatInt(jobsPagination.total || 0)} total</span>
            <span className="rep-count-badge">Latest 20 kept</span>
          </div>

          <div className="rep-gen-controls">
            <select
              className="rep-gen-filter-select"
              aria-label="Filter generated reports by type"
              value={jobsTypeFilter}
              onChange={(e) => {
                setJobsTypeFilter(e.target.value);
                setJobsPage(1);
              }}
            >
              <option value="all">All Reports</option>
              <option value="today">Today&apos;s Report</option>
              <option value="products">Product Report</option>
              <option value="category">Category Report</option>
              <option value="hourly">Hourly Report</option>
            </select>

            <button
              type="button"
              className="rep-action-btn"
              onClick={() => fetchGeneratedReports(jobsPage, jobsTypeFilter)}
              disabled={jobsLoading}
            >
              <FiRefreshCw className={jobsLoading ? 'rep-spin' : ''} /> Refresh
            </button>
          </div>
        </div>

        {jobsLoading && generatedJobs.length === 0 ? (
          <div className="rep-empty-state">Loading generated reports...</div>
        ) : generatedJobs.length === 0 ? (
          <div className="rep-empty-state">
            No generated PDF reports found yet. Select a date range of more than 10 days on Today&apos;s, Product, or Category Report and click Apply.
          </div>
        ) : (
          <>
            <div className="rep-table-wrap">
              <table className="rep-table">
                <thead>
                  <tr>
                    <th>Report Name</th>
                    <th>Selected Date Range</th>
                    <th>Generated By</th>
                    <th>Created Date</th>
                    <th>Status</th>
                    <th>Progress</th>
                    <th className="text-right">Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {generatedJobs.map((job) => {
                    const statusLower = String(job.status || '').toLowerCase();
                    const pillClass =
                      statusLower === 'completed'
                        ? 'is-completed'
                        : statusLower === 'processing'
                          ? 'is-processing'
                          : statusLower === 'failed'
                            ? 'is-failed'
                            : 'is-pending';
                    const pct = Math.max(0, Math.min(100, Number(job.progress || 0)));

                    return (
                      <tr key={job.id}>
                        <td>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                            <strong>{job.report_name}</strong>
                            {job.location_name || job.location_id ? (
                              <LocationBadges item={job} maxVisible={1} />
                            ) : (
                              <span className="loc-badge loc-badge-all">All Locations</span>
                            )}
                          </div>
                          <div style={{ fontSize: 11.5, color: '#64748b' }}>
                            #{job.id}
                          </div>
                        </td>
                        <td>{job.date_range_label || '—'}</td>
                        <td>{job.generated_by || 'Admin'}</td>
                        <td>{formatCreatedAt(job.created_at)}</td>
                        <td>
                          <span className={`rep-status-pill ${pillClass}`}>
                            {statusLower === 'completed' && <FiCheckCircle />}
                            {statusLower === 'processing' && <FiLoader className="rep-spin" />}
                            {statusLower === 'pending' && <FiClock />}
                            {statusLower === 'failed' && <FiAlertCircle />}
                            {job.status}
                          </span>
                          {statusLower === 'failed' && job.error_message && (
                            <div className="rep-job-error">{job.error_message}</div>
                          )}
                        </td>
                        <td>
                          <div className="rep-job-progress-wrap">
                            <div className="rep-job-progress-bar">
                              <div
                                className={`rep-job-progress-bar-fill ${
                                  statusLower === 'failed' ? 'is-failed' : ''
                                }`}
                                style={{ width: `${pct}%` }}
                              />
                            </div>
                            <span>{pct}%</span>
                          </div>
                        </td>
                        <td className="text-right">
                          <div className="rep-job-actions">
                            {statusLower === 'completed' && (
                              <>
                                <button
                                  type="button"
                                  className="rep-action-btn"
                                  onClick={() => handleViewGeneratedJob(job)}
                                  disabled={viewingJobId === job.id}
                                >
                                  <FiEye />
                                  {viewingJobId === job.id ? 'Opening...' : 'View'}
                                </button>
                                <button
                                  type="button"
                                  className="rep-action-btn primary"
                                  onClick={() => handleDownloadGeneratedJob(job)}
                                  disabled={downloadingJobId === job.id}
                                >
                                  <FiDownload />
                                  {downloadingJobId === job.id ? 'Saving...' : 'Download'}
                                </button>
                              </>
                            )}
                            {statusLower === 'failed' && (
                              <button
                                type="button"
                                className="rep-action-btn retry"
                                onClick={() => handleRetryGeneratedJob(job)}
                                disabled={retryingJobId === job.id}
                              >
                                <FiRotateCcw />
                                {retryingJobId === job.id ? 'Retrying...' : 'Retry'}
                              </button>
                            )}
                            {(statusLower === 'pending' || statusLower === 'processing') && (
                              <span style={{ fontSize: 12, color: '#64748b' }}>
                                Processing in queue...
                              </span>
                            )}
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>

            <div className="rep-pagination">
              <span>
                Page <strong>{jobsPagination.page}</strong> of{' '}
                <strong>{jobsPagination.totalPages}</strong> ({formatInt(jobsPagination.total)} reports)
              </span>
              <div className="rep-pagination-btns">
                <button
                  type="button"
                  className="rep-action-btn"
                  disabled={jobsPagination.page <= 1 || jobsLoading}
                  onClick={() => setJobsPage((p) => Math.max(1, p - 1))}
                >
                  <FiChevronLeft /> Previous
                </button>
                <button
                  type="button"
                  className="rep-action-btn"
                  disabled={jobsPagination.page >= jobsPagination.totalPages || jobsLoading}
                  onClick={() =>
                    setJobsPage((p) => Math.min(jobsPagination.totalPages, p + 1))
                  }
                >
                  Next <FiChevronRight />
                </button>
              </div>
            </div>
          </>
        )}
      </section>

      {previewModal && (
        <div
          className="rep-pdf-modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label={previewModal.title}
          onClick={(e) => {
            if (e.target === e.currentTarget) closePreviewModal();
          }}
        >
          <div className="rep-pdf-modal">
            <div className="rep-pdf-modal-head">
              <div className="rep-pdf-modal-title">{previewModal.title}</div>
              <div className="rep-job-actions">
                <a
                  href={previewModal.blobUrl}
                  download={previewModal.filename || 'report.pdf'}
                  className="rep-action-btn primary"
                  style={{ textDecoration: 'none' }}
                >
                  <FiDownload /> Download PDF
                </a>
                <button
                  type="button"
                  className="rep-action-btn"
                  onClick={closePreviewModal}
                >
                  <FiX /> Close
                </button>
              </div>
            </div>
            <iframe
              className="rep-pdf-modal-frame"
              src={previewModal.blobUrl}
              title={previewModal.title}
            />
          </div>
        </div>
      )}
    </div>
  );
}
