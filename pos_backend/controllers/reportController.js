const db = require('../config/db');
const { buildProductWithModifierReport } = require('../utils/modifierHelper');
const {
  resolveTargetDateRange,
  calculateTodaysReportData,
  calculateProductReportData,
  calculateHourlyReportData,
} = require('../services/reportCalculationService');

function resolveBusinessId(req) {
  const b =
    (req.user && req.user.business_id) ||
    req.headers['x-business-id'] ||
    req.headers['business-id'] ||
    req.headers['business_id'] ||
    req.query.business_id ||
    req.query.businessId;
  return b ? String(b).trim() : null;
}

/**
 * Shared request validator and dispatcher for report endpoints so query parsing,
 * business scoping, and error formatting stay consistent across reports.
 */
async function executeReportRequest(req, res, calculator, failureMessage) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    const range = resolveTargetDateRange(req.query);
    if (!range) {
      return res.status(400).json({
        success: false,
        message: 'Date parameters must use YYYY-MM-DD format.',
      });
    }

    const payload = await calculator(businessId, range);
    return res.status(200).json(payload);
  } catch (error) {
    console.error(`${failureMessage}:`, error);
    return res.status(500).json({
      success: false,
      message: `${failureMessage}.`,
      error: error.message,
    });
  }
}

/**
 * GET /api/reports/today
 *
 * Returns Today's Report in the exact Shift History Z-Report summary payload format,
 * aggregating all completed sales, completed refunds, and cash float movements
 * for the target date or date range across all terminals and shifts WITHOUT shift-based filtering.
 */
async function getTodaysReport(req, res) {
  return executeReportRequest(
    req,
    res,
    calculateTodaysReportData,
    "Failed to generate Today's Report"
  );
}

/**
 * GET /api/reports/products
 *
 * Returns product-wise sales grouped by category (also consumed by Category Report).
 */
async function getProductReport(req, res) {
  return executeReportRequest(
    req,
    res,
    calculateProductReportData,
    'Failed to generate Product Report'
  );
}

/**
 * GET /api/reports/hourly
 *
 * Returns hourly sales breakdown (only hours with recorded sales activity).
 */
async function getHourlyReport(req, res) {
  return executeReportRequest(
    req,
    res,
    calculateHourlyReportData,
    'Failed to generate Hourly Report'
  );
}

/**
 * GET /api/reports/product-modifiers
 *
 * Returns dedicated Product with Modifier Report breakdown strictly scoped to
 * historical completed order snapshots (`orders`, `order_items`, `order_item_modifiers`)
 * for the selected date (or date range), separated from Today's Report.
 */
async function getProductWithModifierReport(req, res) {
  try {
    const businessId = resolveBusinessId(req);
    if (!businessId) {
      return res.status(400).json({ success: false, message: 'Business ID is required.' });
    }
    const range = resolveTargetDateRange(req.query);
    if (!range) {
      return res.status(400).json({
        success: false,
        message: 'Date parameters must use YYYY-MM-DD format.',
      });
    }

    const { startDate, endDate, startDt, endDt, label } = range;
    const breakdown = await buildProductWithModifierReport(
      db,
      businessId,
      startDt,
      endDt
    );

    return res.status(200).json({
      success: true,
      date: label,
      startDate,
      endDate,
      normal_products: breakdown.normal_products,
      combo_products: breakdown.combo_products,
      summary: {
        product_count: breakdown.totals.product_count,
        total_product_qty: breakdown.totals.total_product_qty,
        total_modifier_qty: breakdown.totals.total_modifier_qty,
        product_sales: breakdown.totals.product_sales,
        modifier_sales: breakdown.totals.modifier_sales,
        grand_total: breakdown.totals.grand_total,
        base_products_total: breakdown.totals.base_products_total,
        modifiers_total: breakdown.totals.modifiers_total,
        gross_items_subtotal: breakdown.totals.gross_items_subtotal,
      },
      breakdown,
    });
  } catch (error) {
    console.error('getProductWithModifierReport error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate Product with Modifier Report.',
      error: error.message,
    });
  }
}

module.exports = {
  getTodaysReport,
  getProductReport,
  getHourlyReport,
  getProductWithModifierReport,
};
