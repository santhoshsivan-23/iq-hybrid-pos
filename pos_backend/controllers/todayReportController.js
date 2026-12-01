const fs = require('fs');
const path = require('path');
const {
  createOrReuseReportJob,
  listReportJobs,
  getReportJobById,
  getRawReportJobById,
  retryReportJob,
  resolveVerifiedReportFilePath,
} = require('../services/reportGenerationService');

function resolveAuthorizedScope(req) {
  const tokenBiz = req.user?.business_id != null ? String(req.user.business_id).trim() : '';
  const reqBiz = req.businessId != null ? String(req.businessId).trim() : '';
  if (!tokenBiz) {
    return { errorStatus: 401, message: 'Authenticated user business context is required.' };
  }
  if (reqBiz && reqBiz !== tokenBiz) {
    return { errorStatus: 403, message: 'Access denied for the requested business.' };
  }
  return {
    businessId: tokenBiz,
    userId: req.user?.id != null ? Number(req.user.id) : null,
    username: req.user?.username || null,
  };
}

function parsePositiveIntId(rawId) {
  const num = Number(rawId);
  if (!Number.isInteger(num) || num <= 0) return null;
  return num;
}

/**
 * POST /api/reports/today/generate
 * Creates or reuses a Sidequest background report job for date ranges > 10 days.
 */
async function generateBackgroundReport(req, res) {
  try {
    const scope = resolveAuthorizedScope(req);
    if (scope.errorStatus) {
      return res.status(scope.errorStatus).json({ success: false, message: scope.message });
    }

    const body = req.body || {};
    const startDate = body.startDate || body.start_date;
    const endDate = body.endDate || body.end_date;
    const reportType = body.report_type || body.reportType || 'today';
    const filters = body.filters || {};

    if (!startDate || !endDate) {
      return res.status(400).json({
        success: false,
        message: 'startDate and endDate are required (YYYY-MM-DD).',
      });
    }

    const result = await createOrReuseReportJob({
      businessId: scope.businessId,
      userId: scope.userId,
      fallbackUserName: scope.username,
      reportType,
      startDate,
      endDate,
      filters,
    });

    const statusCode = result.deduplicated ? 200 : 202;
    const message =
      result.reason === 'existing_valid_pdf'
        ? 'An up-to-date PDF report already exists for this date range.'
        : result.reason === 'already_in_progress'
          ? 'This report is already being generated in the background.'
          : 'Report generation started in the background.';

    return res.status(statusCode).json({
      success: true,
      deduplicated: result.deduplicated,
      reason: result.reason,
      message,
      job: result.job,
    });
  } catch (error) {
    const code = error.statusCode || 500;
    if (code >= 500) {
      console.error('generateBackgroundReport error:', error);
    }
    return res.status(code).json({
      success: false,
      code: error.code || undefined,
      message: error.message || 'Failed to schedule background report generation.',
    });
  }
}

/**
 * GET /api/reports/today/generated
 * Paginated list of generated report jobs + active Pending/Processing jobs for current business.
 */
async function listGeneratedReports(req, res) {
  try {
    const scope = resolveAuthorizedScope(req);
    if (scope.errorStatus) {
      return res.status(scope.errorStatus).json({ success: false, message: scope.message });
    }

    const reportType = req.query.report_type || req.query.reportType || null;
    const status = req.query.status || null;
    const page = req.query.page || 1;
    const pageSize = req.query.pageSize || req.query.limit || 10;

    const data = await listReportJobs({
      businessId: scope.businessId,
      reportType,
      status,
      page,
      pageSize,
    });

    return res.status(200).json({
      success: true,
      ...data,
    });
  } catch (error) {
    console.error('listGeneratedReports error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to load generated reports.',
      error: error.message,
    });
  }
}

/**
 * GET /api/reports/today/generated/:id
 * Returns single generated report job status scoped strictly to authenticated business_id.
 */
async function getGeneratedReportStatus(req, res) {
  try {
    const scope = resolveAuthorizedScope(req);
    if (scope.errorStatus) {
      return res.status(scope.errorStatus).json({ success: false, message: scope.message });
    }

    const jobId = parsePositiveIntId(req.params.id);
    if (!jobId) {
      return res.status(400).json({ success: false, message: 'Invalid report job ID.' });
    }

    const job = await getReportJobById(jobId, scope.businessId);
    if (!job) {
      return res.status(404).json({ success: false, message: 'Generated report not found.' });
    }

    return res.status(200).json({
      success: true,
      job,
    });
  } catch (error) {
    console.error('getGeneratedReportStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch report job status.',
      error: error.message,
    });
  }
}

async function streamReportFile(req, res, disposition = 'inline') {
  try {
    const scope = resolveAuthorizedScope(req);
    if (scope.errorStatus) {
      return res.status(scope.errorStatus).json({ success: false, message: scope.message });
    }

    const jobId = parsePositiveIntId(req.params.id);
    if (!jobId) {
      return res.status(400).json({ success: false, message: 'Invalid report job ID.' });
    }

    const row = await getRawReportJobById(jobId, scope.businessId);
    if (!row) {
      return res.status(404).json({ success: false, message: 'Generated report not found.' });
    }

    if (row.status !== 'Completed') {
      return res.status(409).json({
        success: false,
        message: `Report is currently '${row.status}' and is not ready yet.`,
      });
    }

    const verified = await resolveVerifiedReportFilePath(row.file_path);
    if (!verified) {
      return res.status(404).json({
        success: false,
        message: 'Generated PDF file is missing on server storage. Please retry generation.',
      });
    }

    const downloadFilename = path.basename(verified.absolutePath).replace(/"/g, '');
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader(
      'Content-Disposition',
      `${disposition}; filename="${downloadFilename}"`
    );
    res.setHeader('Content-Length', String(verified.size));
    res.setHeader('Cache-Control', 'private, no-store');

    const stream = fs.createReadStream(verified.absolutePath);
    stream.on('error', (err) => {
      console.error('PDF stream error:', err);
      if (!res.headersSent) {
        res.status(500).json({ success: false, message: 'Failed to read PDF file.' });
      } else {
        res.destroy(err);
      }
    });
    return stream.pipe(res);
  } catch (error) {
    console.error('streamReportFile error:', error);
    if (!res.headersSent) {
      return res.status(500).json({
        success: false,
        message: 'Failed to serve generated PDF.',
        error: error.message,
      });
    }
  }
}

async function viewGeneratedReport(req, res) {
  return streamReportFile(req, res, 'inline');
}

async function downloadGeneratedReport(req, res) {
  return streamReportFile(req, res, 'attachment');
}

/**
 * POST /api/reports/today/generated/:id/retry
 * Retries a Failed report job via Sidequest.
 */
async function retryGeneratedReport(req, res) {
  try {
    const scope = resolveAuthorizedScope(req);
    if (scope.errorStatus) {
      return res.status(scope.errorStatus).json({ success: false, message: scope.message });
    }

    const jobId = parsePositiveIntId(req.params.id);
    if (!jobId) {
      return res.status(400).json({ success: false, message: 'Invalid report job ID.' });
    }

    const job = await retryReportJob(
      jobId,
      scope.businessId,
      scope.userId,
      scope.username
    );

    return res.status(202).json({
      success: true,
      message: 'Report generation queued for retry.',
      job,
    });
  } catch (error) {
    const code = error.statusCode || 500;
    console.error('retryGeneratedReport error:', error);
    return res.status(code).json({
      success: false,
      message: error.message || 'Failed to retry report generation.',
    });
  }
}

module.exports = {
  generateBackgroundReport,
  listGeneratedReports,
  getGeneratedReportStatus,
  viewGeneratedReport,
  downloadGeneratedReport,
  retryGeneratedReport,
};
