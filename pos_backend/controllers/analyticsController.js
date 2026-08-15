const db = require('../config/db');

// Helper to format date as YYYY-MM-DD
function formatDate(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

// Helper to get day name abbreviation
function getDayAbbr(dateStr) {
  const days = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
  const date = new Date(dateStr + 'T00:00:00');
  return days[date.getDay()];
}

// Helper to format date string for display (e.g., "Jul 24")
function getFormattedDisplayDate(dateStr) {
  const date = new Date(dateStr + 'T00:00:00');
  return date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
}

// GET /api/analytics - Analytics Dashboard Data
async function getAnalyticsData(req, res) {
  try {
    let { start_date, end_date } = req.query;

    const today = new Date();
    
    // Default to last 7 days if no dates provided
    if (!end_date) {
      end_date = formatDate(today);
    }
    
    if (!start_date) {
      const startDateObj = new Date(end_date + 'T00:00:00');
      startDateObj.setDate(startDateObj.getDate() - 6);
      start_date = formatDate(startDateObj);
    }

    const startDateTime = `${start_date} 00:00:00`;
    const endDateTime   = `${end_date} 23:59:59`;

    // 1. Fetch Summary Statistics for current date range
    const [statsResult] = await db.execute(
      `SELECT
        COUNT(*) as total_orders,
        COUNT(CASE WHEN order_status = 'Completed' THEN 1 END) as completed_orders,
        COUNT(CASE WHEN order_status IN ('Pending', 'KitchenIn') THEN 1 END) as pending_orders,
        COUNT(CASE WHEN order_status IN ('Cancelled', 'Canceled') THEN 1 END) as cancelled_orders,
        COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN grand_total ELSE 0 END), 0) as total_revenue,
        COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN subtotal ELSE 0 END), 0) as total_sales,
        COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN discount_amount ELSE 0 END), 0) as total_discount,
        COALESCE(SUM(
          CASE 
            WHEN order_status = 'Completed' THEN 
              CASE 
                WHEN tax_amount IS NOT NULL AND tax_amount > 0 THEN tax_amount
                WHEN tax_percentage IS NOT NULL AND tax_percentage > 0 THEN ROUND((subtotal - COALESCE(discount_amount, 0)) * (tax_percentage / 100.0), 2)
                WHEN grand_total > (subtotal - COALESCE(discount_amount, 0)) THEN ROUND(grand_total - (subtotal - COALESCE(discount_amount, 0)), 2)
                ELSE 0
              END
            ELSE 0 
          END
        ), 0) as total_tax
      FROM orders
      WHERE created_at >= ? AND created_at <= ?`,
      [startDateTime, endDateTime]
    );

    const summary = statsResult[0] || {
      total_orders: 0,
      completed_orders: 0,
      pending_orders: 0,
      cancelled_orders: 0,
      total_revenue: 0,
      total_sales: 0,
      total_discount: 0,
      total_tax: 0,
    };

    const totalOrders = parseInt(summary.total_orders, 10) || 0;
    const completedOrders = parseInt(summary.completed_orders, 10) || 0;
    const pendingOrders = parseInt(summary.pending_orders, 10) || 0;
    const cancelledOrders = parseInt(summary.cancelled_orders, 10) || 0;
    const totalSales = parseFloat(summary.total_sales) || 0;
    const totalDiscount = parseFloat(summary.total_discount) || 0;
    const totalTax = parseFloat(summary.total_tax) || 0;
    const netSales = parseFloat((totalSales - totalDiscount).toFixed(2));
    const totalRevenue = netSales; // Net Sales is the true net revenue after discount

    const completionRate = totalOrders > 0 ? parseFloat(((completedOrders / totalOrders) * 100).toFixed(1)) : 0;
    const cancellationRate = totalOrders > 0 ? parseFloat(((cancelledOrders / totalOrders) * 100).toFixed(1)) : 0;

    // 2. Fetch Summary Statistics for PREVIOUS equivalent period (for growth % comparison)
    const startDateObj = new Date(start_date + 'T00:00:00');
    const endDateObj = new Date(end_date + 'T00:00:00');
    const diffTime = Math.abs(endDateObj - startDateObj);
    const diffDays = Math.ceil(diffTime / (1000 * 60 * 60 * 24)) + 1; // inclusive days count

    const prevEndDateObj = new Date(startDateObj);
    prevEndDateObj.setDate(prevEndDateObj.getDate() - 1);
    const prevStartDateObj = new Date(prevEndDateObj);
    prevStartDateObj.setDate(prevStartDateObj.getDate() - diffDays + 1);

    const prevStartDate = formatDate(prevStartDateObj);
    const prevEndDate = formatDate(prevEndDateObj);

    const [prevStatsResult] = await db.execute(
      `SELECT
        COUNT(*) as prev_total_orders,
        COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN (subtotal - discount_amount) ELSE 0 END), 0) as prev_total_revenue
      FROM orders
      WHERE created_at >= ? AND created_at <= ?`,
      [`${prevStartDate} 00:00:00`, `${prevEndDate} 23:59:59`]
    );

    const prevSummary = prevStatsResult[0] || { prev_total_orders: 0, prev_total_revenue: 0 };
    const prevTotalOrders = parseInt(prevSummary.prev_total_orders, 10) || 0;
    const prevTotalRevenue = parseFloat(prevSummary.prev_total_revenue) || 0;

    const ordersGrowth = prevTotalOrders > 0
      ? parseFloat((((totalOrders - prevTotalOrders) / prevTotalOrders) * 100).toFixed(1))
      : (totalOrders > 0 ? 100.0 : 0.0);

    const revenueGrowth = prevTotalRevenue > 0
      ? parseFloat((((totalRevenue - prevTotalRevenue) / prevTotalRevenue) * 100).toFixed(1))
      : (totalRevenue > 0 ? 100.0 : 0.0);

    // 3. Fetch Daily Breakdown for every day in [start_date, end_date]
    const [dailyRows] = await db.execute(
      `SELECT
        DATE(created_at) as order_date,
        COUNT(*) as total_orders,
        COUNT(CASE WHEN order_status = 'Completed' THEN 1 END) as completed_orders,
        COUNT(CASE WHEN order_status IN ('Pending', 'KitchenIn') THEN 1 END) as pending_orders,
        COUNT(CASE WHEN order_status IN ('Cancelled', 'Canceled') THEN 1 END) as cancelled_orders,
        COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN (subtotal - discount_amount) ELSE 0 END), 0) as revenue,
        COALESCE(SUM(
          CASE 
            WHEN order_status = 'Completed' THEN 
              CASE 
                WHEN tax_amount IS NOT NULL AND tax_amount > 0 THEN tax_amount
                WHEN tax_percentage IS NOT NULL AND tax_percentage > 0 THEN ROUND((subtotal - COALESCE(discount_amount, 0)) * (tax_percentage / 100.0), 2)
                WHEN grand_total > (subtotal - COALESCE(discount_amount, 0)) THEN ROUND(grand_total - (subtotal - COALESCE(discount_amount, 0)), 2)
                ELSE 0
              END
            ELSE 0 
          END
        ), 0) as tax
      FROM orders
      WHERE created_at >= ? AND created_at <= ?
      GROUP BY DATE(created_at)
      ORDER BY order_date ASC`,
      [startDateTime, endDateTime]
    );

    // Map daily database rows by date key
    const dailyMap = {};
    dailyRows.forEach((row) => {
      // row.order_date can be a Date object or string depending on mysql driver
      const dateStr = row.order_date instanceof Date
        ? formatDate(row.order_date)
        : String(row.order_date).substring(0, 10);
      dailyMap[dateStr] = {
        total_orders: parseInt(row.total_orders, 10) || 0,
        completed_orders: parseInt(row.completed_orders, 10) || 0,
        pending_orders: parseInt(row.pending_orders, 10) || 0,
        cancelled_orders: parseInt(row.cancelled_orders, 10) || 0,
        revenue: parseFloat(row.revenue) || 0,
        tax: parseFloat(row.tax) || 0,
      };
    });

    // Generate continuous list of dates from start_date to end_date
    const dailyData = [];
    let currentIterDate = new Date(startDateObj);
    while (currentIterDate <= endDateObj) {
      const dStr = formatDate(currentIterDate);
      const dayData = dailyMap[dStr] || {
        total_orders: 0,
        completed_orders: 0,
        pending_orders: 0,
        cancelled_orders: 0,
        revenue: 0,
        tax: 0,
      };

      dailyData.push({
        date: dStr,
        day: getDayAbbr(dStr),
        formatted_date: getFormattedDisplayDate(dStr),
        revenue: dayData.revenue,
        tax: dayData.tax || 0,
        total_orders: dayData.total_orders,
        completed_orders: dayData.completed_orders,
        pending_orders: dayData.pending_orders,
        cancelled_orders: dayData.cancelled_orders,
      });

      currentIterDate.setDate(currentIterDate.getDate() + 1);
    }

    // 4. Fetch Product Analysis (Top products in date range)
    const [topProducts] = await db.execute(
      `SELECT
        oi.product_name,
        SUM(oi.quantity) as total_quantity,
        COALESCE(SUM(oi.total), 0) as total_sales
      FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      WHERE o.created_at >= ? AND o.created_at <= ?
        AND o.order_status = 'Completed'
      GROUP BY oi.product_name
      ORDER BY total_sales DESC
      LIMIT 5`,
      [startDateTime, endDateTime]
    );

    // 5. Fetch Category Breakdown (Sales by category)
    const [topCategories] = await db.execute(
      `SELECT
        COALESCE(c.name, 'General') as category_name,
        COUNT(DISTINCT o.id) as order_count,
        COALESCE(SUM(oi.total), 0) as total_sales
      FROM orders o
      JOIN order_items oi ON o.id = oi.order_id
      LEFT JOIN products p ON oi.product_id = p.id
      LEFT JOIN categories c ON p.category_id = c.id
      WHERE o.created_at >= ? AND o.created_at <= ?
        AND o.order_status = 'Completed'
      GROUP BY COALESCE(c.name, 'General')
      ORDER BY total_sales DESC
      LIMIT 5`,
      [startDateTime, endDateTime]
    );

    return res.status(200).json({
      success: true,
      range: {
        start_date,
        end_date,
        total_days: dailyData.length,
      },
      stats: {
        total_orders: totalOrders,
        completed_orders: completedOrders,
        pending_orders: pendingOrders,
        cancelled_orders: cancelledOrders,
        completion_rate: completionRate,
        cancellation_rate: cancellationRate,
        total_revenue: totalRevenue,
        orders_growth: ordersGrowth,
        revenue_growth: revenueGrowth,
        total_sales: totalSales,
        total_discount: totalDiscount,
        total_tax: totalTax,
        net_sales: netSales,
      },
      daily_data: dailyData,
      product_analysis: topProducts.map((p) => ({
        product_name: p.product_name,
        quantity: parseInt(p.total_quantity, 10) || 0,
        total_sales: parseFloat(p.total_sales) || 0,
      })),
      category_analysis: topCategories.map((c) => ({
        category_name: c.category_name,
        order_count: parseInt(c.order_count, 10) || 0,
        total_sales: parseFloat(c.total_sales) || 0,
      })),
    });
  } catch (error) {
    console.error('getAnalyticsData error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error while fetching analytics data.',
    });
  }
}

// POST /api/analytics/seed - Seed sample analytics data for testing/demo
async function seedSampleData(req, res) {
  try {
    const today = new Date();
    const daysToSeed = 30;

    const sampleProducts = [
      { name: 'Burger Classic', price: 12.50 },
      { name: 'Cheese Pizza', price: 18.00 },
      { name: 'Caesar Salad', price: 9.50 },
      { name: 'Pasta Carbonara', price: 15.00 },
      { name: 'Iced Coffee', price: 4.50 },
      { name: 'Chocolate Cake', price: 7.00 },
      { name: 'Grilled Chicken', price: 16.50 },
    ];

    let totalOrdersCreated = 0;

    for (let i = daysToSeed; i >= 0; i--) {
      const d = new Date(today);
      d.setDate(d.getDate() - i);
      const dateStr = formatDate(d);

      // Create random number of orders for this day (10 to 30)
      const numOrders = Math.floor(Math.random() * 15) + 10;
      
      for (let j = 0; j < numOrders; j++) {
        const orderNum = 'ORD-SEED-' + Math.floor(100000 + Math.random() * 900000);
        
        // Status distribution: 80% Completed, 12% Pending, 8% Cancelled
        const rand = Math.random();
        let status = 'Completed';
        if (rand > 0.92) status = 'Cancelled';
        else if (rand > 0.80) status = 'Pending';

        const randHour = Math.floor(Math.random() * 12) + 10; // 10:00 to 22:00
        const randMin = Math.floor(Math.random() * 60);
        const createdAt = `${dateStr} ${String(randHour).padStart(2,'0')}:${String(randMin).padStart(2,'0')}:00`;

        // Pick 1 to 4 items
        const itemCount = Math.floor(Math.random() * 3) + 1;
        let subtotal = 0;
        const itemsToInsert = [];

        for (let k = 0; k < itemCount; k++) {
          const prod = sampleProducts[Math.floor(Math.random() * sampleProducts.length)];
          const qty = Math.floor(Math.random() * 2) + 1;
          const lineTotal = prod.price * qty;
          subtotal += lineTotal;
          itemsToInsert.push({ name: prod.name, price: prod.price, qty, lineTotal });
        }

        const taxRatePct = [0.0, 5.0, 7.0, 9.0, 12.0, 18.0][Math.floor(Math.random() * 6)];
        const taxAmt = parseFloat(((subtotal) * (taxRatePct / 100.0)).toFixed(2));
        const grandTotal = parseFloat((subtotal + taxAmt).toFixed(2));

        const [insertRes] = await db.execute(
          `INSERT INTO orders 
            (order_number, business_id, subtotal, discount_type, discount_value, discount_amount,
             tax_percentage, tax_amount, grand_total, payment_status, order_status, order_type, created_at)
           VALUES (?, '100', ?, 'none', 0, 0, ?, ?, ?, 'Paid', ?, 'QuickSale', ?)`,
          [orderNum, subtotal, taxRatePct, taxAmt, grandTotal, status, createdAt]
        );

        const orderId = insertRes.insertId;

        for (const item of itemsToInsert) {
          await db.execute(
            `INSERT INTO order_items (order_id, product_name, quantity, price, total)
             VALUES (?, ?, ?, ?, ?)`,
            [orderId, item.name, item.qty, item.price, item.lineTotal]
          );
        }

        totalOrdersCreated++;
      }
    }

    return res.status(200).json({
      success: true,
      message: `Successfully seeded ${totalOrdersCreated} sample orders across 30 days!`,
    });
  } catch (error) {
    console.error('seedSampleData error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to seed sample analytics data.',
    });
  }
}

module.exports = {
  getAnalyticsData,
  seedSampleData,
};
