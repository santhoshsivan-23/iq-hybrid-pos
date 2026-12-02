/**
 * Verification script for Today's Report companion data JSON & /generated/:id/data endpoint:
 *   1. TodayReportGenerationJob writes both PDF and `<pdf>.data.json`
 *   2. GET /api/reports/today/generated/:id/data serves cached `<pdf>.data.json`
 *   3. Fallback recalculates and caches `<pdf>.data.json` if missing
 *   4. Cross-business access is rejected with 404
 *   5. reportRetentionService.deleteStoredPdfFile removes both PDF and `<pdf>.data.json`
 *
 * Uses isolated business_id = '996' and cleans up all test DB rows and storage files.
 */
require('dotenv').config();
const assert = require('assert');
const fs = require('fs');
const db = require('../config/db');
const { TodayReportGenerationJob } = require('../jobs/TodayReportGenerationJob');
const { getGeneratedReportData } = require('../controllers/todayReportController');
const {
  resolveSafeStoragePath,
  deleteStoredPdfFile,
} = require('../services/reportRetentionService');

function mockRes() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

async function main() {
  const BIZ = '996';
  const startDate = '2026-01-01';
  const endDate = '2026-01-15';
  let generatedFilePath = null;
  let reportJobId = null;

  async function cleanup() {
    if (generatedFilePath) {
      await deleteStoredPdfFile(generatedFilePath).catch(() => {});
    }
    await db.execute('DELETE FROM report_generation_jobs WHERE business_id = ?', [BIZ]);
    await db.execute('DELETE FROM orders WHERE business_id = ?', [BIZ]);
  }

  await cleanup();

  try {
    // Seed 2 orders in the 15-day window
    await db.execute(
      `INSERT INTO orders
         (order_number, business_id, subtotal, discount_amount, tax_percentage, tax_amount,
          grand_total, original_amount, round_off_amount, payable_amount,
          payment_method, payment_status, order_status, order_type, created_at)
       VALUES
         ('RPT-DATA-1', ?, 100.00, 0.00, 10.0, 10.00, 110.00, 110.00, 0.00, 110.00, 'Cash', 'Paid', 'Completed', 'Takeaway', '2026-01-02 10:00:00'),
         ('RPT-DATA-2', ?, 200.00, 0.00, 10.0, 20.00, 220.00, 220.00, 0.00, 220.00, 'Card', 'Paid', 'Completed', 'Dine-In', '2026-01-14 15:30:00')`,
      [BIZ, BIZ]
    );

    const [insertJob] = await db.execute(
      `INSERT INTO report_generation_jobs
         (business_id, user_id, generated_by_name, report_type, report_name, filters, filter_hash, status, progress)
       VALUES (?, 1, 'Tester', 'today', 'Today Report (15d)', ?, 'hash_test_996', 'Pending', 0)`,
      [BIZ, JSON.stringify({ reportType: 'today', startDate, endDate })]
    );
    reportJobId = insertJob.insertId;

    // 1. Run TodayReportGenerationJob directly
    const job = new TodayReportGenerationJob();
    await job.run({
      reportJobId,
      businessId: BIZ,
      userId: 1,
      generatedByName: 'Tester',
      reportType: 'today',
      startDate,
      endDate,
    });

    const [rows] = await db.execute(
      'SELECT * FROM report_generation_jobs WHERE id = ?',
      [reportJobId]
    );
    assert.strictEqual(rows.length, 1);
    assert.strictEqual(rows[0].status, 'Completed');
    assert(rows[0].file_path, 'Job should persist file_path');
    generatedFilePath = rows[0].file_path;

    const absPdf = resolveSafeStoragePath(generatedFilePath);
    const absData = `${absPdf}.data.json`;
    assert(fs.existsSync(absPdf), `PDF should exist at ${absPdf}`);
    assert(fs.existsSync(absData), `Companion data JSON should exist at ${absData}`);

    const companionJson = JSON.parse(fs.readFileSync(absData, 'utf8'));
    assert(companionJson && companionJson.summary, 'Companion JSON must contain summary');
    assert.strictEqual(Number(companionJson.summary.gross_sales), 330);

    // 2. Fast path: controller reads cached companion JSON
    const res1 = mockRes();
    await getGeneratedReportData(
      { user: { business_id: BIZ, id: 1, username: 'Tester' }, params: { id: String(reportJobId) } },
      res1
    );
    assert.strictEqual(res1.statusCode, 200);
    assert.strictEqual(res1.body.success, true);
    assert.strictEqual(res1.body.job_id, reportJobId);
    assert.strictEqual(res1.body.report_type, 'today');
    assert.strictEqual(res1.body.start_date, startDate);
    assert.strictEqual(res1.body.end_date, endDate);
    assert.strictEqual(Number(res1.body.data.summary.gross_sales), 330);

    // 3. Fallback path: unlink companion JSON -> controller recomputes and re-caches
    fs.unlinkSync(absData);
    assert(!fs.existsSync(absData));

    const res2 = mockRes();
    await getGeneratedReportData(
      { user: { business_id: BIZ, id: 1, username: 'Tester' }, params: { id: String(reportJobId) } },
      res2
    );
    assert.strictEqual(res2.statusCode, 200);
    assert.strictEqual(res2.body.success, true);
    assert.strictEqual(Number(res2.body.data.summary.gross_sales), 330);
    // Allow brief microtask/async cache write tick
    await new Promise((r) => setTimeout(r, 150));
    assert(fs.existsSync(absData), 'Fallback path should re-cache companion .data.json');

    // 4. Cross-business isolation check
    const resOther = mockRes();
    await getGeneratedReportData(
      { user: { business_id: '995', id: 2, username: 'Other' }, params: { id: String(reportJobId) } },
      resOther
    );
    assert.strictEqual(resOther.statusCode, 404);

    // 5. Retention cleanup removes both PDF and companion .data.json
    const removed = await deleteStoredPdfFile(generatedFilePath);
    assert.strictEqual(removed, true);
    assert(!fs.existsSync(absPdf), 'PDF should be removed by deleteStoredPdfFile');
    assert(!fs.existsSync(absData), 'Companion .data.json should be removed by deleteStoredPdfFile');
    generatedFilePath = null;

    console.log('✅ All TodayReport companion data & retention verification checks passed!');
  } finally {
    await cleanup();
    await db.end();
  }
}

main().catch((err) => {
  console.error('❌ Verification failed:', err);
  process.exit(1);
});
