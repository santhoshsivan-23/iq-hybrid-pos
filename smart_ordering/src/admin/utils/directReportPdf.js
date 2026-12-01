function fmtMoneyPdf(amount) {
  const val = parseFloat(amount) || 0;
  return `Rs. ${val.toLocaleString('en-IN', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;
}

function fmtIntPdf(val) {
  const n = parseInt(val, 10);
  return Number.isNaN(n) ? '0' : n.toLocaleString('en-IN');
}

export function getInclusiveDaysCount(startDateStr, endDateStr) {
  if (!startDateStr || !endDateStr) return 0;
  const [sy, sm, sd] = String(startDateStr).split('-').map(Number);
  const [ey, em, ed] = String(endDateStr).split('-').map(Number);
  if (!sy || !sm || !sd || !ey || !em || !ed) return 0;
  let startUtc = Date.UTC(sy, sm - 1, sd);
  let endUtc = Date.UTC(ey, em - 1, ed);
  if (startUtc > endUtc) {
    const tmp = startUtc;
    startUtc = endUtc;
    endUtc = tmp;
  }
  return Math.floor((endUtc - startUtc) / 86400000) + 1;
}

function addSectionTitle(doc, title, startY) {
  let y = startY;
  const pageH = doc.internal.pageSize.getHeight();
  if (y + 55 > pageH - 40) {
    doc.addPage();
    y = 42;
  }
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(11);
  doc.setTextColor(15, 23, 42);
  doc.text(title, 40, y);
  return y + 10;
}

function nextTableY(doc, fallback = 80) {
  return (doc.lastAutoTable?.finalY || fallback) + 16;
}

function renderTodayPdfSections(doc, reportData) {
  const sum = reportData?.summary || {};
  const z = sum.z_report_revenue || {};
  const pBreakdown = sum.payment_breakdown || [];
  const rBreakdown = sum.refund_breakdown || [];
  const couponBk = z.coupon_breakdown || {};
  const taxBk = z.tax_breakdown || sum.tax_breakdown || [];

  let y = addSectionTitle(doc, 'Executive KPI Summary', 78);
  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Gross Sales', 'Net Sales', 'Total Refunds', 'GST / Tax', 'Total Collection', 'Orders', 'Status']],
    body: [
      [
        fmtMoneyPdf(sum.gross_sales),
        fmtMoneyPdf(sum.net_sales),
        fmtMoneyPdf(sum.total_refunds),
        fmtMoneyPdf(z.gst ?? sum.gst),
        fmtMoneyPdf(z.total_collection ?? sum.total_collection),
        fmtIntPdf(sum.total_order_count),
        sum.status || 'Closed',
      ],
    ],
  });

  // Payment Breakdown
  y = addSectionTitle(doc, 'Payment Methods Breakdown', nextTableY(doc));
  const payRows = pBreakdown.map((pm) => [
    pm.payment_method,
    fmtIntPdf(pm.order_count),
    fmtMoneyPdf(pm.total_amount),
  ]);
  if (payRows.length > 0) {
    payRows.push([
      'Total Sales Collected',
      fmtIntPdf(sum.total_order_count || 0),
      fmtMoneyPdf(sum.gross_sales),
    ]);
  }
  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Payment Method', 'Orders', 'Amount']],
    body: payRows.length ? payRows : [['No completed payments recorded', '-', fmtMoneyPdf(0)]],
  });

  // Refunds Breakdown
  y = addSectionTitle(doc, 'Refunds Breakdown', nextTableY(doc));
  const refRows = rBreakdown.map((rm) => [
    rm.payment_method,
    fmtIntPdf(rm.refunded_order_count || 0),
    fmtIntPdf(rm.refund_count || 0),
    `- ${fmtMoneyPdf(rm.total_amount)}`,
  ]);
  if (refRows.length > 0) {
    if (Number(sum.cash_refunds || 0) > 0) {
      refRows.push([
        'Total Cash Refunds',
        '-',
        fmtIntPdf(sum.cash_refund_count || 0),
        `- ${fmtMoneyPdf(sum.cash_refunds)}`,
      ]);
    }
    if (Number(sum.non_cash_refunds || 0) > 0) {
      refRows.push([
        'Total Non-Cash Refunds',
        '-',
        fmtIntPdf(sum.non_cash_refund_count || 0),
        `- ${fmtMoneyPdf(sum.non_cash_refunds)}`,
      ]);
    }
    refRows.push([
      'Total Refunds',
      fmtIntPdf(sum.total_refunded_orders || 0),
      fmtIntPdf(sum.total_refund_count || 0),
      `- ${fmtMoneyPdf(sum.total_refunds)}`,
    ]);
  }
  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [190, 18, 60] },
    head: [['Refund Method', 'Orders', 'Refund Count', 'Amount']],
    body: refRows.length ? refRows : [['No refunds recorded for this period', '-', '0', fmtMoneyPdf(0)]],
  });

  // Revenue & Deductions (Z-Report)
  y = addSectionTitle(doc, 'Revenue & Deductions Breakdown (Z-Report)', nextTableY(doc));
  const zRows = [
    ['Gross Sales (Items Total)', fmtMoneyPdf(z.gross_sales ?? sum.gross_sales)],
    ['Discounts (Item & Cart)', `- ${fmtMoneyPdf(z.discount)}`],
    ['Coupons & Vouchers', `- ${fmtMoneyPdf(z.coupons)}`],
  ];

  const appendCouponGroup = (label, items, totalAmt) => {
    if ((!items || items.length === 0) && !(Number(totalAmt) > 0)) return;
    zRows.push([`  ${label}`, fmtMoneyPdf(totalAmt)]);
    for (const ci of items || []) {
      zRows.push([`    - ${ci.title}`, `- ${fmtMoneyPdf(ci.amount)}`]);
    }
  };
  appendCouponGroup('1. Coupon Discount', couponBk.discount_items, couponBk.total_coupon_discount);
  appendCouponGroup('2. Coupon Promo Code', couponBk.promo_code_items, couponBk.total_coupon_promo_code);
  appendCouponGroup('3. Coupon Voucher', couponBk.voucher_items, couponBk.total_coupon_voucher);

  const creditsAmt = Number(z.credits ?? sum.credits_sales ?? 0);
  const pointsAmt = Number(z.points ?? sum.points_sales ?? 0);
  if (creditsAmt > 0 || Number(sum.credits_order_count || 0) > 0) {
    zRows.push([`Credits (${fmtIntPdf(sum.credits_order_count || 0)} orders)`, fmtMoneyPdf(creditsAmt)]);
  }
  if (pointsAmt > 0 || Number(sum.points_order_count || 0) > 0) {
    zRows.push([`Points (${fmtIntPdf(sum.points_order_count || 0)} orders)`, fmtMoneyPdf(pointsAmt)]);
  }

  zRows.push(['Tax / GST Collection', `+ ${fmtMoneyPdf(z.gst)}`]);
  for (const t of taxBk) {
    const tAmt = parseFloat(t?.tax_amount) || 0;
    if (tAmt <= 0) continue;
    const tPct = parseFloat(t?.percentage);
    const pctStr = Number.isFinite(tPct) && tPct > 0 ? ` (${parseFloat(tPct.toFixed(4))}%)` : '';
    zRows.push([`  -> ${t.name || 'Tax'}${pctStr}`, `+ ${fmtMoneyPdf(tAmt)}`]);
  }

  zRows.push(['Round Off Adjustment', fmtMoneyPdf(z.round_off)]);
  if (Number(z.round_up || 0) > 0) {
    zRows.push(['  -> Round Up', `+ ${fmtMoneyPdf(z.round_up)}`]);
  }
  if (Math.abs(Number(z.round_down || 0)) > 0) {
    zRows.push(['  -> Round Down', fmtMoneyPdf(z.round_down)]);
  }
  zRows.push(['Net Sales (Excl. GST)', fmtMoneyPdf(z.net_sales ?? sum.net_sales)]);
  zRows.push(['Total Net Collection', fmtMoneyPdf(z.total_collection ?? sum.total_collection)]);

  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Revenue / Deduction Item', 'Amount']],
    body: zRows,
  });

  // Cash Drawer Reconciliation
  y = addSectionTitle(doc, 'Cash Drawer Reconciliation', nextTableY(doc));
  const actualCash = sum.actual_cash != null ? fmtMoneyPdf(sum.actual_cash) : 'Shift Active (Uncounted)';
  const discrepancy = sum.discrepancy != null ? fmtMoneyPdf(sum.discrepancy) : '-';
  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Cash Drawer Item', 'Amount']],
    body: [
      ['Opening Float', fmtMoneyPdf(sum.opening_float)],
      ['Cash In (Additions)', `+ ${fmtMoneyPdf(sum.cash_in)}`],
      ['Cash Out (Payouts & Drops)', `- ${fmtMoneyPdf(sum.cash_out)}`],
      [`Cash Sales (${fmtIntPdf(sum.cash_order_count || 0)} orders)`, `+ ${fmtMoneyPdf(sum.cash_sales)}`],
      [`Cash Refunds (${fmtIntPdf(sum.cash_refund_count || 0)} refunds)`, `- ${fmtMoneyPdf(sum.cash_refunds)}`],
      ['Expected Cash in Drawer', fmtMoneyPdf(sum.expected_cash)],
      ['Actual Counted Cash', actualCash],
      ['Variance / Discrepancy', discrepancy],
    ],
  });
}

function renderProductsPdfSections(doc, reportData) {
  const cats = reportData?.categories || [];
  const sum = reportData?.summary || {};
  let y = addSectionTitle(doc, 'Product Sales Summary', 78);
  doc.autoTable({
    startY: y,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Net Product Sales', 'Sold Qty', 'Refund Qty', 'Net Qty', 'Products', 'Categories']],
    body: [
      [
        fmtMoneyPdf(sum.total_product_sales),
        fmtIntPdf(sum.total_qty),
        fmtIntPdf(sum.total_refund_qty),
        fmtIntPdf(sum.total_net_qty),
        fmtIntPdf(sum.total_products),
        fmtIntPdf(cats.length),
      ],
    ],
  });

  if (cats.length === 0) {
    y = addSectionTitle(doc, 'Category & Product Details', nextTableY(doc));
    doc.autoTable({
      startY: y,
      margin: { left: 40, right: 40 },
      head: [['Status']],
      body: [['No product sales recorded for this date range.']],
    });
    return;
  }

  for (const cat of cats) {
    y = addSectionTitle(
      doc,
      `${cat.category_name} (Net Sales: ${fmtMoneyPdf(cat.total_amount)} | Share: ${cat.percentage_share}%)`,
      nextTableY(doc)
    );
    const body = (cat.products || []).map((p) => [
      p.product_name,
      fmtIntPdf(p.qty_sold),
      fmtIntPdf(p.refund_qty),
      fmtIntPdf(p.net_qty),
      fmtMoneyPdf(p.net_amount),
    ]);
    body.push([
      `${cat.category_name} Subtotal`,
      fmtIntPdf(cat.total_qty),
      fmtIntPdf(cat.total_refund_qty),
      fmtIntPdf(cat.total_net_qty),
      fmtMoneyPdf(cat.total_amount),
    ]);
    doc.autoTable({
      startY: y,
      margin: { left: 40, right: 40 },
      headStyles: { fillColor: [15, 118, 110] },
      head: [['Product Name', 'Qty Sold', 'Refund Qty', 'Net Qty', 'Net Sales']],
      body,
    });
  }
}

function renderCategoryPdfSections(doc, reportData) {
  const cats = reportData?.categories || [];
  const sum = reportData?.summary || {};
  const body = cats.map((c) => [
    c.category_name,
    fmtIntPdf(c.product_count),
    fmtIntPdf(c.total_qty),
    fmtIntPdf(c.total_refund_qty),
    fmtIntPdf(c.total_net_qty),
    fmtMoneyPdf(c.total_amount),
    `${c.percentage_share}%`,
  ]);
  if (body.length > 0) {
    body.push([
      'Total',
      fmtIntPdf(sum.total_products),
      fmtIntPdf(sum.total_qty),
      fmtIntPdf(sum.total_refund_qty),
      fmtIntPdf(sum.total_net_qty),
      fmtMoneyPdf(sum.total_product_sales),
      '100%',
    ]);
  }
  doc.autoTable({
    startY: 78,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    head: [['Category', 'Products', 'Sold Qty', 'Refund Qty', 'Net Qty', 'Net Sales', '% Share']],
    body: body.length ? body : [['No category sales recorded', '0', '0', '0', '0', fmtMoneyPdf(0), '0%']],
  });
}

function renderHourlyPdfSections(doc, reportData) {
  const hours = reportData?.hours || [];
  const sum = reportData?.summary || {};
  const body = hours.map((h) => [
    h.label,
    fmtIntPdf(h.order_count),
    fmtMoneyPdf(h.gross_sales),
    fmtMoneyPdf(h.gst),
    fmtMoneyPdf(h.discount),
    fmtMoneyPdf(h.coupon),
    fmtMoneyPdf(h.credits),
    fmtMoneyPdf(h.points),
    fmtMoneyPdf(h.net_sales),
  ]);
  if (body.length > 0) {
    body.push([
      `Total (${hours.length} hrs)`,
      fmtIntPdf(sum.total_orders),
      fmtMoneyPdf(sum.gross_sales),
      fmtMoneyPdf(sum.gst),
      fmtMoneyPdf(sum.discount),
      fmtMoneyPdf(sum.coupon),
      fmtMoneyPdf(sum.total_credits ?? sum.credits),
      fmtMoneyPdf(sum.total_points ?? sum.points),
      fmtMoneyPdf(sum.net_sales),
    ]);
  }
  doc.autoTable({
    startY: 78,
    margin: { left: 40, right: 40 },
    headStyles: { fillColor: [15, 118, 110] },
    styles: { fontSize: 8 },
    head: [['Time Window', 'Orders', 'Gross Sales', 'GST', 'Discount', 'Coupon', 'Credits', 'Points', 'Net Sales']],
    body: body.length ? body : [['No hourly sales recorded', '0', fmtMoneyPdf(0), fmtMoneyPdf(0), fmtMoneyPdf(0), fmtMoneyPdf(0), fmtMoneyPdf(0), fmtMoneyPdf(0), fmtMoneyPdf(0)]],
  });
}

function renderProductModifiersPdfSections(doc, reportData) {
  const normalProds = reportData.normal_products || [];
  const comboProds = reportData.combo_products || [];
  const sum = reportData.summary || {};
  const productSales = parseFloat(sum.product_sales ?? sum.base_products_total) || 0;
  const modifierSales = parseFloat(sum.modifier_sales ?? sum.modifiers_total) || 0;
  const grandTotal = parseFloat(sum.grand_total ?? productSales + modifierSales) || 0;

  const rows = [];
  for (const p of normalProds) {
    rows.push([p.product_name, fmtIntPdf(p.net_qty), fmtMoneyPdf(p.base_net_total)]);
    for (const m of p.modifiers || []) {
      rows.push([`  -> ${m.modifier_name}`, fmtIntPdf(m.qty), fmtMoneyPdf(m.total)]);
    }
  }
  for (const c of comboProds) {
    rows.push([`[Combo] ${c.combo_name}`, fmtIntPdf(c.net_qty), fmtMoneyPdf(c.base_net_total)]);
    for (const inc of c.included_items || []) {
      for (const m of inc.modifiers || []) {
        const title = `${inc.included_product_name ? `${inc.included_product_name} - ` : ''}${m.modifier_name}`;
        rows.push([`  -> ${title}`, fmtIntPdf(m.qty), fmtMoneyPdf(m.total)]);
      }
    }
  }
  doc.autoTable({
    startY: 78,
    margin: { left: 40, right: 40 },
    head: [['Product / Modifier', 'Qty', 'Amount']],
    body: rows.length ? rows : [['No sales recorded for selected date', '-', fmtMoneyPdf(0)]],
  });
  doc.autoTable({
    startY: nextTableY(doc, 120),
    margin: { left: 40, right: 40 },
    head: [['Summary', 'Amount']],
    body: [
      ['Product Total (Product Sales)', fmtMoneyPdf(productSales)],
      ['Modifier Total (Modifier Sales)', fmtMoneyPdf(modifierSales)],
      ['Grand Total', fmtMoneyPdf(grandTotal)],
    ],
  });
}

export function buildAndDownloadDirectPdf({
  reportType,
  reportData,
  bizDisplayName,
  startDate,
  endDate,
  selectedDate,
  activeRangeLabel,
  generatedByName,
}) {
  const jsPDF = window.jspdf?.jsPDF;
  if (!jsPDF) throw new Error('jsPDF unavailable');

  const doc = new jsPDF({ orientation: 'portrait', unit: 'pt', format: 'a4' });
  const titleMap = {
    today: "TODAY'S REPORT",
    products: 'PRODUCT REPORT',
    category: 'CATEGORY REPORT',
    hourly: 'HOURLY REPORT',
    'product-modifiers': 'PRODUCT WITH MODIFIER REPORT',
  };
  const reportTitleText = titleMap[reportType] || `${reportType.toUpperCase()} REPORT`;

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(16);
  doc.setTextColor(15, 23, 42);
  doc.text(bizDisplayName || 'IQ Restaurant POS', 40, 38);

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(9.5);
  doc.setTextColor(71, 85, 105);
  doc.text(
    `${reportTitleText} | ${reportType === 'product-modifiers' ? 'Report Date' : 'Date'}: ${activeRangeLabel} | By: ${generatedByName || 'Admin'}`,
    40,
    55
  );

  if (reportType === 'today') {
    renderTodayPdfSections(doc, reportData);
  } else if (reportType === 'products') {
    renderProductsPdfSections(doc, reportData);
  } else if (reportType === 'category') {
    renderCategoryPdfSections(doc, reportData);
  } else if (reportType === 'hourly') {
    renderHourlyPdfSections(doc, reportData);
  } else if (reportType === 'product-modifiers') {
    renderProductModifiersPdfSections(doc, reportData);
  }

  const filename =
    reportType === 'product-modifiers'
      ? `Report_product_with_modifier_${selectedDate}.pdf`
      : startDate === endDate
        ? `Report_${reportType}_${startDate}.pdf`
        : `Report_${reportType}_${startDate}_to_${endDate}.pdf`;

  doc.save(filename);
}
