const db = require('../config/db');
const { computeZReportRevenueFromOrders } = require('./cashFloatController');
const { getBusinessRoundOffSettings } = require('../utils/roundOffCalculator');
const { buildProductWithModifierReport } = require('../utils/modifierHelper');

const round2 = (num) =>
  Math.round(((Number(num) || 0) + Number.EPSILON) * 100) / 100;

function formatLocalDate(d = new Date()) {
  const yyyy = d.getFullYear();
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const dd = String(d.getDate()).padStart(2, '0');
  return `${yyyy}-${mm}-${dd}`;
}

function resolveTargetDate(rawDate) {
  const target = rawDate ? String(rawDate).trim() : formatLocalDate(new Date());
  if (!/^\d{4}-\d{2}-\d{2}$/.test(target)) {
    return null;
  }
  return target;
}

function resolveTargetDateRange(query = {}) {
  const now = new Date();
  const today = formatLocalDate(now);
  const rawStart = (query.startDate || query.start_date || query.date || today).toString().trim();
  const rawEnd = (query.endDate || query.end_date || query.date || rawStart || today).toString().trim();

  let startDate = resolveTargetDate(rawStart);
  let endDate = resolveTargetDate(rawEnd);

  if (!startDate || !endDate) {
    return null;
  }

  if (startDate > endDate) {
    const tmp = startDate;
    startDate = endDate;
    endDate = tmp;
  }

  const startDt = `${startDate} 00:00:00`;
  const endDt = `${endDate} 23:59:59`;
  const isRange = startDate !== endDate;
  const label = isRange ? `${startDate} to ${endDate}` : startDate;

  return {
    startDate,
    endDate,
    startDt,
    endDt,
    isRange,
    label,
  };
}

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
 * GET /api/reports/today
 *
 * Returns Today's Report in the exact Shift History Z-Report summary payload format,
 * aggregating all completed sales, completed refunds, and cash float movements
 * for the current system date across all terminals and shifts WITHOUT shift-based filtering.
 */
async function getTodaysReport(req, res) {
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

    const { startDate, endDate, startDt, endDt, isRange, label } = range;

    // Run independent Today's Report aggregation queries concurrently over the connection pool,
    // leveraging covering composite indexes on orders, order_payments, order_refund_payments,
    // and cash_float_transactions.
    const [
      [orderRows],
      [refundRows],
      [totalRefundedOrdersRow],
      [txRows],
      [openShiftRows],
      [revenueRows],
      reportRoundOffSettings,
    ] = await Promise.all([
      // 1. All Completed orders on targetDate across all terminals/shifts
      db.execute(
        `SELECT pm,
                SUM(order_count) AS order_count,
                COALESCE(SUM(total_amount), 0) AS total_amount
           FROM (
             SELECT COALESCE(NULLIF(TRIM(op.payment_method), ''), 'Cash') AS pm,
                    COUNT(DISTINCT o.id) AS order_count,
                    COALESCE(SUM(op.amount), 0) AS total_amount
               FROM (
                 SELECT id
                   FROM orders
                  WHERE business_id = ?
                    AND order_status = 'Completed'
                    AND created_at >= ? AND created_at <= ?
               ) o
               JOIN order_payments op ON op.order_id = o.id
              GROUP BY COALESCE(NULLIF(TRIM(op.payment_method), ''), 'Cash')

             UNION ALL

             SELECT COALESCE(NULLIF(TRIM(o.payment_method), ''), 'Cash') AS pm,
                    COUNT(*) AS order_count,
                    COALESCE(SUM(o.payable_amount), 0) AS total_amount
               FROM (
                 SELECT id, payment_method, COALESCE(NULLIF(payable_amount, 0), grand_total) AS payable_amount
                   FROM orders
                  WHERE business_id = ?
                    AND order_status = 'Completed'
                    AND created_at >= ? AND created_at <= ?
               ) o
               LEFT JOIN order_payments op ON op.order_id = o.id
              WHERE op.id IS NULL
              GROUP BY COALESCE(NULLIF(TRIM(o.payment_method), ''), 'Cash')
           ) combined
          GROUP BY pm
          ORDER BY total_amount DESC`,
        [businessId, startDt, endDt, businessId, startDt, endDt]
      ),
      // 2. All Completed refunds on targetDate grouped by refund destination
      //    (fast covering index scan on order_refund_payments with legacy fallback)
      db.execute(
        `SELECT COALESCE(NULLIF(TRIM(MAX(raw_pm)), ''), 'Cash') AS raw_pm,
                LOWER(TRIM(COALESCE(NULLIF(raw_pm, ''), 'Cash'))) AS pm,
                COUNT(DISTINCT refund_id) AS refund_count,
                COUNT(DISTINCT order_id) AS refunded_order_count,
                COALESCE(SUM(amount), 0) AS total_amount
           FROM (
             SELECT orp.refund_id,
                    orp.order_id,
                    COALESCE(NULLIF(TRIM(orp.refund_method), ''), 'Cash') AS raw_pm,
                    orp.amount
               FROM order_refund_payments orp
              WHERE orp.business_id = ?
                AND orp.refund_status = 'Completed'
                AND orp.created_at >= ? AND orp.created_at <= ?

             UNION ALL

             SELECT r.id AS refund_id,
                    r.order_id,
                    COALESCE(NULLIF(TRIM(r.refund_payment_method), ''), 'Cash') AS raw_pm,
                    r.refund_total_amount AS amount
               FROM order_refunds r
               LEFT JOIN order_refund_payments orp ON orp.refund_id = r.id
              WHERE r.business_id = ?
                AND r.refund_status = 'Completed'
                AND r.created_at >= ? AND r.created_at <= ?
                AND orp.id IS NULL
           ) combined_refunds
          GROUP BY LOWER(TRIM(COALESCE(NULLIF(raw_pm, ''), 'Cash')))
          ORDER BY total_amount DESC`,
        [businessId, startDt, endDt, businessId, startDt, endDt]
      ),
      db.execute(
        `SELECT COUNT(DISTINCT order_id) AS total_refunded_orders
           FROM order_refunds
          WHERE business_id = ?
            AND refund_status = 'Completed'
            AND created_at >= ? AND created_at <= ?`,
        [businessId, startDt, endDt]
      ),
      // 3. Cash float transactions recorded on targetDate
      db.execute(
        `SELECT transaction_type,
                COALESCE(SUM(amount), 0) AS total_amount,
                COUNT(*) AS tx_count
           FROM cash_float_transactions
          WHERE business_id = ?
            AND created_at >= ? AND created_at <= ?
          GROUP BY transaction_type`,
        [businessId, startDt, endDt]
      ),
      db.execute(
        `SELECT COUNT(*) AS cnt FROM cash_shifts WHERE business_id = ? AND status = 'Open'`,
        [businessId]
      ),
      // 4. Discount, Coupon Breakdown & Total Revenue metrics across all completed orders on targetDate
      db.execute(
        `SELECT ord.id,
                ord.payment_method,
                ord.split_payments,
                ord.subtotal,
                ord.discount_amount,
                ord.coupon_discount_amount,
                ord.tax_amount,
                ord.tax_percentage,
                ord.grand_total,
                ord.refund_status,
                ord.refunded_subtotal,
                ord.refunded_discount_amount,
                ord.refunded_coupon_amount,
                ord.refunded_tax_amount,
                ord.applied_coupon_id,
                ord.applied_coupon_code,
                ord.coupon_before_gst_amount,
                ord.coupon_after_gst_amount,
                ord.coupon_deduction_mode,
                ord.original_amount,
                COALESCE(ord.round_off_amount, 0) AS round_off_amount,
                ord.payable_amount,
                ord.round_off_enabled,
                ord.round_off_type,
                ord.round_off_value,
                ord.refunded_round_off_amount,
                ord.tax_breakdown,
                ord.refunded_tax_breakdown,
                scd.coupon_name AS scd_coupon_name,
                scd.coupon_code AS scd_coupon_code,
                scd.coupon_type AS scd_coupon_type,
                scd.actual_discount_amount AS scd_actual_discount_amount,
                c.coupon_name AS c_coupon_name,
                c.coupon_code AS c_coupon_code,
                c.coupon_type AS c_coupon_type
           FROM (
             SELECT id,
                    payment_method,
                    split_payments,
                    subtotal,
                    discount_amount,
                    coupon_discount_amount,
                    tax_amount,
                    tax_percentage,
                    grand_total,
                    refund_status,
                    refunded_subtotal,
                    refunded_discount_amount,
                    refunded_coupon_amount,
                    refunded_tax_amount,
                    applied_coupon_id,
                    applied_coupon_code,
                    coupon_before_gst_amount,
                    coupon_after_gst_amount,
                    coupon_deduction_mode,
                    original_amount,
                    COALESCE(round_off_amount, 0) AS round_off_amount,
                    payable_amount,
                    tax_breakdown,
                    refunded_tax_breakdown,
                    round_off_enabled,
                    round_off_type,
                    round_off_value,
                    COALESCE(refunded_round_off_amount, 0) AS refunded_round_off_amount
               FROM orders
              WHERE business_id = ?
                AND order_status = 'Completed'
                AND created_at >= ? AND created_at <= ?
           ) ord
           LEFT JOIN sales_coupon_details scd ON scd.sale_id = ord.id
           LEFT JOIN coupons c ON c.id = COALESCE(scd.coupon_id, ord.applied_coupon_id)`,
        [businessId, startDt, endDt]
      ),
      getBusinessRoundOffSettings(db, businessId),
    ]);

    let cashSales = 0;
    let cashOrderCount = 0;
    let cardSales = 0;
    let cardOrderCount = 0;
    let upiSales = 0;
    let upiOrderCount = 0;
    let creditsSales = 0;
    let creditsOrderCount = 0;
    let pointsSales = 0;
    let pointsOrderCount = 0;
    let otherSales = 0;
    let otherOrderCount = 0;
    const paymentBreakdown = [];

    for (const row of orderRows) {
      const methodName = String(row.pm || 'Cash').trim();
      const pm = methodName.toLowerCase();
      const amt = round2(row.total_amount);
      const cnt = Number(row.order_count || 0);

      paymentBreakdown.push({
        payment_method: methodName,
        order_count: cnt,
        total_amount: amt,
      });

      if (pm === 'cash') {
        cashSales = round2(cashSales + amt);
        cashOrderCount += cnt;
      } else if (pm.includes('card')) {
        cardSales = round2(cardSales + amt);
        cardOrderCount += cnt;
      } else if (pm.includes('upi') || pm.includes('qr') || pm.includes('pay') || pm.includes('gpay')) {
        upiSales = round2(upiSales + amt);
        upiOrderCount += cnt;
      } else if (pm === 'credits' || pm === 'credit' || pm.includes('credit balance')) {
        creditsSales = round2(creditsSales + amt);
        creditsOrderCount += cnt;
      } else if (pm === 'points' || pm === 'point' || pm.includes('customer point') || pm.includes('loyalty point')) {
        pointsSales = round2(pointsSales + amt);
        pointsOrderCount += cnt;
      } else {
        otherSales = round2(otherSales + amt);
        otherOrderCount += cnt;
      }
    }

    const totalRefundedOrders = Number(totalRefundedOrdersRow[0]?.total_refunded_orders || 0);

    let cashRefunds = 0;
    let cashRefundCount = 0;
    let nonCashRefunds = 0;
    let nonCashRefundCount = 0;
    const refundBreakdown = [];

    for (const row of refundRows) {
      const rawName = String(row.raw_pm || 'Cash').trim();
      const pm = String(row.pm || rawName).toLowerCase();
      let displayName = rawName;
      if (pm === 'cash') displayName = 'Cash';
      else if (pm.includes('card')) displayName = rawName.toLowerCase().includes('credit') ? 'Card' : rawName;
      else if (pm === 'upi' || pm === 'gpay' || pm === 'phonepe' || pm === 'paytm') displayName = 'UPI';
      else if (pm === 'credits' || pm === 'credit' || pm.includes('credit balance')) displayName = 'Credits';
      else if (pm === 'points' || pm === 'point') displayName = 'Points';

      const amt = round2(row.total_amount);
      const cnt = Number(row.refund_count || 0);
      const ordCnt = Number(row.refunded_order_count || cnt);

      refundBreakdown.push({
        payment_method: displayName,
        refunded_order_count: ordCnt,
        refund_count: cnt,
        total_amount: amt,
      });

      if (pm === 'cash') {
        cashRefunds = round2(cashRefunds + amt);
        cashRefundCount += cnt;
      } else {
        nonCashRefunds = round2(nonCashRefunds + amt);
        nonCashRefundCount += cnt;
      }
    }

    const totalRefunds = round2(cashRefunds + nonCashRefunds);
    const totalRefundCount = cashRefundCount + nonCashRefundCount;

    let openingFloat = 0;
    let cashIn = 0;
    let cashOut = 0;
    let closingCountSum = 0;
    let closingCountTx = 0;

    for (const row of txRows) {
      const amt = round2(row.total_amount);
      const cnt = Number(row.tx_count || 0);
      if (row.transaction_type === 'Opening Float') {
        openingFloat = round2(openingFloat + amt);
      } else if (row.transaction_type === 'Cash In') {
        cashIn = round2(cashIn + amt);
      } else if (row.transaction_type === 'Cash Out' || row.transaction_type === 'Safe Drop') {
        cashOut = round2(cashOut + amt);
      } else if (row.transaction_type === 'Closing Count') {
        closingCountSum = round2(closingCountSum + amt);
        closingCountTx += cnt;
      }
    }

    const hasOpenShift = Number(openShiftRows[0]?.cnt || 0) > 0;

    const expectedCash = round2(
      openingFloat + cashIn - cashOut + cashSales - cashRefunds
    );

    const actualCash = !hasOpenShift && closingCountTx > 0 ? closingCountSum : null;
    const discrepancy = actualCash !== null ? round2(actualCash - expectedCash) : null;

    const grossSales = round2(cashSales + cardSales + upiSales + creditsSales + pointsSales + otherSales);
    const netSales = round2(grossSales - totalRefunds);
    const totalOrderCount =
      cashOrderCount + cardOrderCount + upiOrderCount + creditsOrderCount + pointsOrderCount + otherOrderCount;

    const rawRevenue = computeZReportRevenueFromOrders(revenueRows, {
      roundOffSettings: reportRoundOffSettings,
    });
    const todayNetSales = round2(
      rawRevenue.gross_sales - rawRevenue.discount - rawRevenue.coupons
    );
    const todayTotalCollection = round2(
      todayNetSales + rawRevenue.gst + rawRevenue.round_off
    );
    const zReportRevenue = {
      ...rawRevenue,
      net_sales: todayNetSales,
      total_collection: todayTotalCollection,
    };
    delete zReportRevenue.total_shift_revenue;

    return res.status(200).json({
      success: true,
      date: label,
      startDate,
      endDate,
      summary: {
        is_todays_report: true,
        shift_id: null,
        shift_number: isRange ? `SUMMARY (${startDate} to ${endDate})` : `TODAY (${startDate})`,
        terminal_id: null,
        terminal_name: 'All Terminals',
        terminal_type: 'All',
        is_terminal_report: false,
        status: hasOpenShift ? 'Open' : 'Closed',
        opened_at: startDt,
        closed_at: hasOpenShift ? null : endDt,
        opened_by: 'All Staff',
        closed_by: hasOpenShift ? 'Active' : 'All Staff',
        opening_float: openingFloat,
        cash_in: cashIn,
        cash_out: cashOut,
        cash_sales: cashSales,
        cash_order_count: cashOrderCount,
        cash_refunds: cashRefunds,
        cash_refund_count: cashRefundCount,
        non_cash_refunds: nonCashRefunds,
        non_cash_refund_count: nonCashRefundCount,
        total_refunds: totalRefunds,
        total_refund_count: totalRefundCount,
        total_refunded_orders: totalRefundedOrders,
        refund_breakdown: refundBreakdown,
        card_sales: cardSales,
        card_order_count: cardOrderCount,
        upi_sales: upiSales,
        upi_order_count: upiOrderCount,
        credits_sales: creditsSales,
        credits_order_count: creditsOrderCount,
        credits: zReportRevenue.credits !== undefined ? zReportRevenue.credits : creditsSales,
        total_credits_sales: creditsSales,
        points_sales: pointsSales,
        points_order_count: pointsOrderCount,
        points: zReportRevenue.points !== undefined ? zReportRevenue.points : pointsSales,
        total_points_sales: pointsSales,
        other_sales: otherSales,
        other_order_count: otherOrderCount,
        total_order_count: totalOrderCount,
        payment_breakdown: paymentBreakdown,
        gross_sales: grossSales,
        net_sales: netSales,
        gst: zReportRevenue.gst,
        tax_breakdown: zReportRevenue.tax_breakdown || [],
        round_off: zReportRevenue.round_off,
        round_up: zReportRevenue.round_up,
        round_down: zReportRevenue.round_down,
        total_collection: zReportRevenue.total_collection,
        z_report_revenue: zReportRevenue,
        expected_cash: expectedCash,
        actual_cash: actualCash,
        discrepancy,
        denominations: {},
        closing_notes: null,
      },
    });
  } catch (error) {
    console.error('getTodaysReport error:', error);
    return res.status(500).json({
      success: false,
      message: "Failed to generate Today's Report.",
      error: error.message,
    });
  }
}

/**
 * GET /api/reports/products
 *
 * Returns today's product-wise sales grouped by category, including:
 * - Product Name
 * - Quantity Sold
 * - Refunded Quantity
 * - Net Quantity
 * - Total Sales Amount (excluding refunded amount)
 */
async function getProductReport(req, res) {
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

    // Preload product->category dictionary to prevent duplicate rows from OR joins
    const [catalogRows] = await db.execute(
      `SELECT p.id,
            p.name,
            p.category_id,
            COALESCE(NULLIF(TRIM(c.name), ''), 'General') AS category_name
       FROM products p
       LEFT JOIN categories c ON p.category_id = c.id
      WHERE p.business_id = ?`,
      [businessId]
    );

    const productById = new Map();
    const productByName = new Map();
    for (const p of catalogRows) {
      productById.set(Number(p.id), p);
      const nameKey = String(p.name || '').trim().toLowerCase();
      if (nameKey && !productByName.has(nameKey)) {
        productByName.set(nameKey, p);
      }
    }

    // Fetch completed order item rows for targetDate
    const [itemRows] = await db.execute(
      `SELECT oi.id,
              oi.order_id,
              oi.product_id,
              oi.product_name,
              oi.quantity,
              COALESCE(oi.refunded_quantity, 0) AS refunded_quantity,
              oi.price,
              oi.total
         FROM order_items oi
         JOIN orders o ON o.id = oi.order_id
        WHERE o.business_id = ?
          AND o.order_status = 'Completed'
          AND o.created_at >= ? AND o.created_at <= ?
        ORDER BY oi.id ASC`,
      [businessId, startDt, endDt]
    );

    const categoryMap = new Map();
    let totalQtySold = 0;
    let totalRefundQty = 0;
    let totalNetQty = 0;
    let totalProductSales = 0;
    let totalProducts = 0;

    for (const row of itemRows) {
      const pid = row.product_id != null ? Number(row.product_id) : null;
      const rawName = String(row.product_name || 'Product');
      const baseName = rawName.split('\n')[0].trim() || 'Product';
      const baseNameLower = baseName.toLowerCase();

      const matchedProd =
        (pid && productById.get(pid)) || productByName.get(baseNameLower) || null;

      const catId = matchedProd?.category_id != null ? Number(matchedProd.category_id) : 0;
      const catName = matchedProd?.category_name
        ? String(matchedProd.category_name).trim()
        : 'General';
      const displayName = matchedProd?.name
        ? String(matchedProd.name).trim()
        : baseName;

      const qty = Math.max(0, parseInt(row.quantity, 10) || 0);
      const refQty = Math.min(qty, Math.max(0, parseInt(row.refunded_quantity, 10) || 0));
      const netQty = Math.max(0, qty - refQty);
      const price = Number(row.price) || 0;
      const lineGross = row.total != null ? Number(row.total) : qty * price;
      const lineNet = round2(Math.max(0, lineGross - refQty * price));

      if (!categoryMap.has(catName)) {
        categoryMap.set(catName, {
          category_id: catId,
          category_name: catName,
          total_qty: 0,
          total_refund_qty: 0,
          total_net_qty: 0,
          total_amount: 0,
          productsMap: new Map(),
        });
      }
      const catEntry = categoryMap.get(catName);
      const prodKey = pid && pid > 0 ? `id:${pid}` : `name:${displayName.toLowerCase()}`;

      if (!catEntry.productsMap.has(prodKey)) {
        catEntry.productsMap.set(prodKey, {
          product_id: pid,
          product_name: displayName,
          qty_sold: 0,
          refund_qty: 0,
          net_qty: 0,
          net_amount: 0,
        });
        totalProducts += 1;
      }

      const prodEntry = catEntry.productsMap.get(prodKey);
      prodEntry.qty_sold += qty;
      prodEntry.refund_qty += refQty;
      prodEntry.net_qty += netQty;
      prodEntry.net_amount = round2(prodEntry.net_amount + lineNet);

      catEntry.total_qty += qty;
      catEntry.total_refund_qty += refQty;
      catEntry.total_net_qty += netQty;
      catEntry.total_amount = round2(catEntry.total_amount + lineNet);

      totalQtySold += qty;
      totalRefundQty += refQty;
      totalNetQty += netQty;
      totalProductSales = round2(totalProductSales + lineNet);
    }

    const categories = Array.from(categoryMap.values())
      .map((c) => {
        const products = Array.from(c.productsMap.values()).sort((a, b) =>
          a.product_name.localeCompare(b.product_name)
        );
        const catTotal = round2(c.total_amount);
        const share = totalProductSales > 0 ? round2((catTotal / totalProductSales) * 100) : 0;
        return {
          category_id: c.category_id,
          category_name: c.category_name,
          product_count: products.length,
          total_qty: c.total_qty,
          total_refund_qty: c.total_refund_qty,
          total_net_qty: c.total_net_qty,
          total_amount: catTotal,
          percentage_share: share,
          products,
        };
      })
      .sort((a, b) => {
        if (a.category_name === 'General' && b.category_name !== 'General') return 1;
        if (b.category_name === 'General' && a.category_name !== 'General') return -1;
        return a.category_name.localeCompare(b.category_name);
      });

    return res.status(200).json({
      success: true,
      date: label,
      startDate,
      endDate,
      categories,
      summary: {
        total_categories: categories.length,
        total_products: totalProducts,
        total_qty: totalQtySold,
        total_refund_qty: totalRefundQty,
        total_net_qty: totalNetQty,
        total_product_sales: round2(totalProductSales),
      },
    });
  } catch (error) {
    console.error('getProductReport error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate Product Report.',
      error: error.message,
    });
  }
}

/**
 * GET /api/reports/hourly
 *
 * Returns hourly sales breakdown for the current system date:
 * - Gross Sales
 * - GST
 * - Discount
 * - Coupon
 * - Net Sales
 * Only hours with recorded sales activity are returned.
 */
async function getHourlyReport(req, res) {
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

    const [rows] = await db.execute(
      `SELECT
         HOUR(created_at) AS hour_num,
         COUNT(*) AS order_count,
         COALESCE(SUM(GREATEST(0, subtotal - COALESCE(refunded_subtotal, 0))), 0) AS gross_sales,
         COALESCE(SUM(
           GREATEST(0,
             (CASE
               WHEN tax_amount IS NOT NULL AND tax_amount > 0 THEN tax_amount
               WHEN applied_coupon_id IS NOT NULL OR COALESCE(coupon_discount_amount, 0) > 0 THEN COALESCE(tax_amount, 0)
               WHEN tax_percentage IS NOT NULL AND tax_percentage > 0 THEN ROUND(GREATEST(0, subtotal - COALESCE(discount_amount, 0)) * (tax_percentage / 100.0), 2)
               WHEN grand_total > GREATEST(0, subtotal - COALESCE(discount_amount, 0)) THEN ROUND(grand_total - GREATEST(0, subtotal - COALESCE(discount_amount, 0)), 2)
               ELSE 0
             END) - COALESCE(refunded_tax_amount, 0)
           )
         ), 0) AS gst,
         COALESCE(SUM(GREATEST(0, COALESCE(discount_amount, 0) - COALESCE(refunded_discount_amount, 0))), 0) AS discount,
         COALESCE(SUM(GREATEST(0, COALESCE(coupon_discount_amount, 0) - COALESCE(refunded_coupon_amount, 0))), 0) AS coupon,
         COALESCE(SUM(
           CASE
             WHEN EXISTS (SELECT 1 FROM order_payments op WHERE op.order_id = orders.id)
             THEN (SELECT COALESCE(SUM(op.amount), 0) FROM order_payments op WHERE op.order_id = orders.id AND LOWER(TRIM(op.payment_method)) IN ('credits', 'credit', 'credit balance'))
             WHEN LOWER(TRIM(COALESCE(payment_method, ''))) IN ('credits', 'credit', 'credit balance')
             THEN GREATEST(0, grand_total - COALESCE(total_refunded_amount, 0))
             ELSE 0
           END
         ), 0) AS credits,
         COALESCE(SUM(
           CASE
             WHEN EXISTS (SELECT 1 FROM order_payments op WHERE op.order_id = orders.id)
             THEN (SELECT COALESCE(SUM(op.amount), 0) FROM order_payments op WHERE op.order_id = orders.id AND LOWER(TRIM(op.payment_method)) IN ('points', 'point', 'customer points', 'loyalty points'))
             WHEN LOWER(TRIM(COALESCE(payment_method, ''))) IN ('points', 'point', 'customer points', 'loyalty points')
             THEN GREATEST(0, grand_total - COALESCE(total_refunded_amount, 0))
             ELSE 0
           END
         ), 0) AS points,
         COALESCE(SUM(GREATEST(0, grand_total - COALESCE(total_refunded_amount, 0))), 0) AS net_sales
       FROM orders
      WHERE business_id = ?
        AND order_status = 'Completed'
        AND created_at >= ? AND created_at <= ?
      GROUP BY HOUR(created_at)
     HAVING COUNT(*) > 0
      ORDER BY hour_num ASC`,
      [businessId, startDt, endDt]
    );

    let totalOrders = 0;
    let totalGross = 0;
    let totalGst = 0;
    let totalDiscount = 0;
    let totalCoupon = 0;
    let totalCredits = 0;
    let totalPoints = 0;
    let totalNet = 0;

    const hours = rows.map((r) => {
      const hour = Number(r.hour_num);
      const nextHour = (hour + 1) % 24;
      const startLabel = `${String(hour).padStart(2, '0')}:00`;
      const endLabel = `${String(nextHour).padStart(2, '0')}:00`;
      const orderCount = Number(r.order_count || 0);
      const grossSales = round2(r.gross_sales);
      const gst = round2(r.gst);
      const discount = round2(r.discount);
      const coupon = round2(r.coupon);
      const credits = round2(r.credits);
      const points = round2(r.points);
      const netSales = round2(r.net_sales);

      totalOrders += orderCount;
      totalGross = round2(totalGross + grossSales);
      totalGst = round2(totalGst + gst);
      totalDiscount = round2(totalDiscount + discount);
      totalCoupon = round2(totalCoupon + coupon);
      totalCredits = round2(totalCredits + credits);
      totalPoints = round2(totalPoints + points);
      totalNet = round2(totalNet + netSales);

      return {
        hour,
        label: `${startLabel} - ${endLabel}`,
        order_count: orderCount,
        gross_sales: grossSales,
        gst,
        discount,
        coupon,
        credits,
        points,
        net_sales: netSales,
      };
    });

    return res.status(200).json({
      success: true,
      date: label,
      startDate,
      endDate,
      hours,
      summary: {
        active_hours: hours.length,
        total_orders: totalOrders,
        gross_sales: totalGross,
        gst: totalGst,
        discount: totalDiscount,
        coupon: totalCoupon,
        credits: totalCredits,
        total_credits: totalCredits,
        points: totalPoints,
        total_points: totalPoints,
        net_sales: totalNet,
      },
    });
  } catch (error) {
    console.error('getHourlyReport error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to generate Hourly Report.',
      error: error.message,
    });
  }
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

