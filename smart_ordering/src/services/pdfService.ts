import jsPDF from 'jspdf';
import autoTable from 'jspdf-autotable';
import { Product, Order } from '@/types';
import { formatCurrency, formatDateTime } from '@/shared/utils/formatters';
import { reportEmailService } from './reportEmailService';
import { DEFAULT_BUSINESS_ID } from '@/config/firebase';

export interface AnalyticsReportData {
  businessName?: string;
  businessId?: string;
  startDate: string;
  endDate: string;
  totalRevenue: number;
  netSales: number;
  totalOrders: number;
  completedOrders: number;
  cancelledOrders: number;
  totalTax: number;
  totalDiscount: number;
  avgOrderValue: number;
  paymentBreakdown?: Array<{ method: string; count: number; amount: number }>;
  categoryBreakdown?: Array<{ name: string; quantity: number; revenue: number; sharePct: number }>;
  topProducts?: Array<{ rank: number; name: string; category: string; unitsSold: number; price: number; revenue: number }>;
}

export const pdfService = {
  /**
   * Generates a Sales & Analytics Executive Report PDF
   */
  generateAnalyticsReportPdf(data: AnalyticsReportData): jsPDF {
    const doc = new jsPDF({
      orientation: 'portrait',
      unit: 'pt',
      format: 'a4',
    });

    const pageWidth = doc.internal.pageSize.getWidth();
    const pageHeight = doc.internal.pageSize.getHeight();
    const margin = 40;
    const contentWidth = pageWidth - margin * 2;

    // Palette
    const emeraldGreen = [16, 185, 129] as [number, number, number];
    const darkEmerald = [4, 120, 87] as [number, number, number];
    const lightBg = [248, 250, 252] as [number, number, number];
    const textDark = [17, 24, 39] as [number, number, number];
    const textMuted = [107, 114, 128] as [number, number, number];

    let currentY = margin;

    // ── 1. Header Banner ────────────────────────────────
    doc.setFillColor(...emeraldGreen);
    doc.roundedRect(margin, currentY, contentWidth, 75, 8, 8, 'F');

    // Brand Name & Tagline
    doc.setTextColor(255, 255, 255);
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(22);
    doc.text(data.businessName || 'IQ Restaurant POS', margin + 20, currentY + 34);

    doc.setFont('helvetica', 'normal');
    doc.setFontSize(10.5);
    doc.text('Sales, Revenue & Operations Executive Report', margin + 20, currentY + 54);

    // Right-aligned report dates
    doc.setFontSize(9);
    doc.text(`Period: ${data.startDate} to ${data.endDate}`, pageWidth - margin - 20, currentY + 32, { align: 'right' });
    doc.text(`Generated: ${new Date().toLocaleString()}`, pageWidth - margin - 20, currentY + 48, { align: 'right' });
    doc.text(`Business ID: ${data.businessId || '100'}`, pageWidth - margin - 20, currentY + 62, { align: 'right' });

    currentY += 92;

    // ── 2. KPI Summary Cards (2x3 Grid) ─────────────────
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(13);
    doc.setTextColor(...textDark);
    doc.text('Executive Summary', margin, currentY);
    currentY += 12;

    const kpiCards = [
      { label: 'Total Gross Revenue', val: formatCurrency(data.totalRevenue), color: emeraldGreen },
      { label: 'Net Sales (excl. Tax)', val: formatCurrency(data.netSales), color: [59, 130, 246] as [number, number, number] },
      { label: 'Average Order Value', val: formatCurrency(data.avgOrderValue), color: [139, 92, 246] as [number, number, number] },
      { label: 'Total Orders', val: `${data.totalOrders} (${data.completedOrders} completed)`, color: [16, 185, 129] as [number, number, number] },
      { label: 'Total GST / Tax', val: formatCurrency(data.totalTax), color: [245, 158, 11] as [number, number, number] },
      { label: 'Discounts Granted', val: formatCurrency(data.totalDiscount), color: [239, 68, 68] as [number, number, number] },
    ];

    const cardGap = 10;
    const cardWidth = (contentWidth - cardGap * 2) / 3;
    const cardHeight = 44;

    kpiCards.forEach((card, idx) => {
      const col = idx % 3;
      const row = Math.floor(idx / 3);
      const cardX = margin + col * (cardWidth + cardGap);
      const cardY = currentY + row * (cardHeight + cardGap);

      doc.setFillColor(...lightBg);
      doc.setDrawColor(229, 231, 235);
      doc.roundedRect(cardX, cardY, cardWidth, cardHeight, 6, 6, 'FD');

      // Top colored indicator line
      doc.setFillColor(...card.color);
      doc.rect(cardX, cardY, cardWidth, 3, 'F');

      doc.setFont('helvetica', 'normal');
      doc.setFontSize(8.5);
      doc.setTextColor(...textMuted);
      doc.text(card.label, cardX + 10, cardY + 18);

      doc.setFont('helvetica', 'bold');
      doc.setFontSize(12);
      doc.setTextColor(...textDark);
      doc.text(card.val, cardX + 10, cardY + 34);
    });

    currentY += (cardHeight + cardGap) * 2 + 16;

    // ── 3. Revenue & Payment Method Analysis ───────────────
    if (data.paymentBreakdown && data.paymentBreakdown.length > 0) {
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(12);
      doc.setTextColor(...textDark);
      doc.text('Payment Gateway Breakdown', margin, currentY);

      const paymentRows = data.paymentBreakdown.map((p) => [
        p.method,
        String(p.count),
        formatCurrency(p.amount),
        `${data.totalRevenue > 0 ? ((p.amount / data.totalRevenue) * 100).toFixed(1) : 0}%`,
      ]);

      autoTable(doc, {
        startY: currentY + 6,
        margin: { left: margin, right: margin },
        head: [['Payment Gateway', 'Orders Handled', 'Total Amount', 'Revenue Share']],
        body: paymentRows,
        theme: 'striped',
        headStyles: { fillColor: emeraldGreen, textColor: 255, fontSize: 9, fontStyle: 'bold' },
        bodyStyles: { fontSize: 8.5, textColor: textDark },
        alternateRowStyles: { fillColor: lightBg },
      });

      currentY = (doc as any).lastAutoTable.finalY + 18;
    }

    // ── 4. Category Performance Breakdown ────────────────
    if (data.categoryBreakdown && data.categoryBreakdown.length > 0) {
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(12);
      doc.setTextColor(...textDark);
      doc.text('Category Sales Analysis', margin, currentY);

      const categoryRows = data.categoryBreakdown.map((c) => [
        c.name,
        String(c.quantity),
        formatCurrency(c.revenue),
        `${c.sharePct.toFixed(1)}%`,
      ]);

      autoTable(doc, {
        startY: currentY + 6,
        margin: { left: margin, right: margin },
        head: [['Category Name', 'Items Sold', 'Total Revenue', 'Share of Sales']],
        body: categoryRows,
        theme: 'striped',
        headStyles: { fillColor: [59, 130, 246], textColor: 255, fontSize: 9, fontStyle: 'bold' },
        bodyStyles: { fontSize: 8.5, textColor: textDark },
        alternateRowStyles: { fillColor: lightBg },
      });

      currentY = (doc as any).lastAutoTable.finalY + 18;
    }

    // ── 5. Top-Selling Products Table ────────────────────
    if (data.topProducts && data.topProducts.length > 0) {
      // If table crosses page bottom, add new page
      if (currentY > pageHeight - 160) {
        doc.addPage();
        currentY = margin;
      }

      doc.setFont('helvetica', 'bold');
      doc.setFontSize(12);
      doc.setTextColor(...textDark);
      doc.text('Top-Selling Menu Items', margin, currentY);

      const productRows = data.topProducts.map((p) => [
        `#${p.rank}`,
        p.name,
        p.category || 'Dishes',
        String(p.unitsSold),
        formatCurrency(p.price),
        formatCurrency(p.revenue),
      ]);

      autoTable(doc, {
        startY: currentY + 6,
        margin: { left: margin, right: margin },
        head: [['Rank', 'Dish / Product Name', 'Category', 'Units Sold', 'Unit Price', 'Gross Sales']],
        body: productRows,
        theme: 'striped',
        headStyles: { fillColor: darkEmerald, textColor: 255, fontSize: 9, fontStyle: 'bold' },
        bodyStyles: { fontSize: 8.5, textColor: textDark },
        alternateRowStyles: { fillColor: lightBg },
      });

      currentY = (doc as any).lastAutoTable.finalY + 24;
    }

    // ── 6. Page Footer ──────────────────────────────────
    const pageCount = (doc.internal as any).getNumberOfPages();
    for (let i = 1; i <= pageCount; i++) {
      doc.setPage(i);
      doc.setDrawColor(229, 231, 235);
      doc.line(margin, pageHeight - 32, pageWidth - margin, pageHeight - 32);

      doc.setFont('helvetica', 'normal');
      doc.setFontSize(8);
      doc.setTextColor(...textMuted);
      doc.text('IQ Restaurant POS — Confidential Business Analytics', margin, pageHeight - 18);
      doc.text(`Page ${i} of ${pageCount}`, pageWidth - margin, pageHeight - 18, { align: 'right' });
    }

    return doc;
  },

  /**
   * Generates a printable Barcode Sheet PDF with product labels formatted in a grid
   */
  generateBarcodeSheetPdf(products: Product[], businessName = 'IQ Restaurant'): jsPDF {
    const doc = new jsPDF({
      orientation: 'portrait',
      unit: 'pt',
      format: 'a4',
    });

    const pageWidth = doc.internal.pageSize.getWidth();
    const pageHeight = doc.internal.pageSize.getHeight();
    const margin = 30;

    // 3-column sticker layout
    const cols = 3;
    const colGap = 12;
    const rowGap = 12;
    const stickerWidth = (pageWidth - margin * 2 - colGap * (cols - 1)) / cols;
    const stickerHeight = 72; // Standard retail barcode sticker height

    let currentX = margin;
    let currentY = margin;
    let colIdx = 0;

    // Sheet Header
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(14);
    doc.setTextColor(17, 24, 39);
    doc.text(`${businessName} — Product Barcode Sticker Sheet`, margin, currentY + 12);

    doc.setFont('helvetica', 'normal');
    doc.setFontSize(9);
    doc.setTextColor(107, 114, 128);
    doc.text(`Total Items: ${products.length} · Formatted for 3-column label sheets · ${new Date().toLocaleDateString()}`, margin, currentY + 26);

    currentY += 38;

    products.forEach((prod) => {
      // Check if need new page
      if (currentY + stickerHeight > pageHeight - margin) {
        doc.addPage();
        currentY = margin;
        colIdx = 0;
      }

      currentX = margin + colIdx * (stickerWidth + colGap);

      // Sticker Border Box
      doc.setDrawColor(209, 213, 219);
      doc.setFillColor(255, 255, 255);
      doc.roundedRect(currentX, currentY, stickerWidth, stickerHeight, 4, 4, 'FD');

      // Top Header: Business name & Price
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(7.5);
      doc.setTextColor(107, 114, 128);
      doc.text(businessName.slice(0, 18).toUpperCase(), currentX + 8, currentY + 12);

      doc.setFontSize(9.5);
      doc.setTextColor(16, 185, 129);
      doc.text(`₹${parseFloat(String(prod.price || 0)).toFixed(2)}`, currentX + stickerWidth - 8, currentY + 12, { align: 'right' });

      // Product Title
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(9);
      doc.setTextColor(17, 24, 39);
      const title = prod.name.length > 24 ? `${prod.name.slice(0, 22)}…` : prod.name;
      doc.text(title, currentX + 8, currentY + 24);

      // Barcode Representation (Simulated high-density vertical bars)
      const barcodeX = currentX + 8;
      const barcodeY = currentY + 30;
      const barcodeWidth = stickerWidth - 16;
      const barcodeHeight = 22;

      // Draw barcode bars based on SKU or Barcode string
      const code = prod.barcode || prod.sku || `IQ${String(prod.id).slice(-6)}`;
      doc.setFillColor(0, 0, 0);

      const numBars = 32;
      const barStep = barcodeWidth / numBars;
      for (let b = 0; b < numBars; b++) {
        // Pseudo-random deterministic width based on character code
        const charVal = code.charCodeAt(b % code.length) || 65;
        const barW = (charVal % 3 === 0) ? barStep * 0.75 : barStep * 0.45;
        if (b % 4 !== 0) {
          doc.rect(barcodeX + b * barStep, barcodeY, barW, barcodeHeight, 'F');
        }
      }

      // Human-readable code underneath
      doc.setFont('courier', 'normal');
      doc.setFontSize(7.5);
      doc.setTextColor(75, 85, 99);
      doc.text(code, currentX + stickerWidth / 2, currentY + stickerHeight - 6, { align: 'center' });

      colIdx++;
      if (colIdx >= cols) {
        colIdx = 0;
        currentY += stickerHeight + rowGap;
      }
    });

    return doc;
  },

  /**
   * Generates Order Bill Invoice PDF
   */
  generateOrderInvoicePdf(order: Order, businessName = 'IQ Restaurant POS'): jsPDF {
    const doc = new jsPDF({
      orientation: 'portrait',
      unit: 'pt',
      format: 'a4',
    });

    const pageWidth = doc.internal.pageSize.getWidth();
    const margin = 40;
    const contentWidth = pageWidth - margin * 2;
    let currentY = margin;

    // Header
    doc.setFillColor(16, 185, 129);
    doc.roundedRect(margin, currentY, contentWidth, 65, 6, 6, 'F');

    doc.setTextColor(255, 255, 255);
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(20);
    doc.text(businessName, margin + 18, currentY + 32);

    doc.setFont('helvetica', 'normal');
    doc.setFontSize(10);
    doc.text(`Table ${order.table_number || order.table_id} · Order Invoice`, margin + 18, currentY + 50);

    doc.setFontSize(9);
    doc.text(`Order #${order.order_number}`, pageWidth - margin - 18, currentY + 30, { align: 'right' });
    doc.text(`Date: ${formatDateTime(order.created_at)}`, pageWidth - margin - 18, currentY + 48, { align: 'right' });

    currentY += 80;

    // Customer & Info Card
    doc.setFillColor(248, 250, 252);
    doc.setDrawColor(229, 231, 235);
    doc.roundedRect(margin, currentY, contentWidth, 38, 4, 4, 'FD');

    doc.setFont('helvetica', 'bold');
    doc.setFontSize(9);
    doc.setTextColor(17, 24, 39);
    doc.text(`Customer: ${order.customer_name || 'Guest'}`, margin + 12, currentY + 22);

    doc.setFont('helvetica', 'normal');
    doc.setTextColor(107, 114, 128);
    doc.text(`Phone: ${order.customer_phone || '—'}  |  Payment: ${order.payment_method || 'Pending'}  |  Status: ${order.order_status}`, margin + 140, currentY + 22);

    currentY += 50;

    // Items Table
    const itemRows = (order.items || []).map((it) => [
      it.product_name,
      String(it.quantity),
      formatCurrency(it.price),
      formatCurrency(it.total || it.price * it.quantity),
    ]);

    autoTable(doc, {
      startY: currentY,
      margin: { left: margin, right: margin },
      head: [['Dish / Item Description', 'Qty', 'Unit Price', 'Total']],
      body: itemRows,
      theme: 'striped',
      headStyles: { fillColor: [16, 185, 129], textColor: 255, fontSize: 9, fontStyle: 'bold' },
      bodyStyles: { fontSize: 9, textColor: [17, 24, 39] },
    });

    currentY = (doc as any).lastAutoTable.finalY + 16;

    // Totals Box
    const totalsWidth = 200;
    const totalsX = pageWidth - margin - totalsWidth;

    doc.setFillColor(248, 250, 252);
    doc.setDrawColor(229, 231, 235);
    doc.roundedRect(totalsX, currentY, totalsWidth, 75, 4, 4, 'FD');

    doc.setFont('helvetica', 'normal');
    doc.setFontSize(9);
    doc.setTextColor(107, 114, 128);
    doc.text('Subtotal:', totalsX + 12, currentY + 20);
    doc.text(formatCurrency(order.subtotal), totalsX + totalsWidth - 12, currentY + 20, { align: 'right' });

    doc.text(`GST / Tax (${order.tax_percentage || 5}%):`, totalsX + 12, currentY + 38);
    doc.text(formatCurrency(order.tax_amount), totalsX + totalsWidth - 12, currentY + 38, { align: 'right' });

    doc.setFont('helvetica', 'bold');
    doc.setFontSize(11);
    doc.setTextColor(16, 185, 129);
    doc.text('Grand Total:', totalsX + 12, currentY + 60);
    doc.text(formatCurrency(order.grand_total), totalsX + totalsWidth - 12, currentY + 60, { align: 'right' });

    return doc;
  },

  /**
   * Direct PDF preview: opens PDF in a new browser tab as a blob
   */
  previewPdf(doc: jsPDF): void {
    const blob = doc.output('blob');
    const blobUrl = URL.createObjectURL(blob);
    window.open(blobUrl, '_blank');
  },

  /**
   * Client-side direct download: triggers browser save dialog
   */
  downloadPdf(doc: jsPDF, filename = 'IQ_POS_Document.pdf'): void {
    doc.save(filename);
  },

  /**
   * Converts jsPDF to base64 string
   */
  getBase64(doc: jsPDF): string {
    const output = doc.output('datauristring');
    // Extract raw base64 data after comma
    const parts = output.split(',');
    return parts[1] || output;
  },

  /**
   * "Email to Owner / Recipient": Dispatches PDF directly or queues via reportEmailService
   */
  async emailPdf(
    doc: jsPDF,
    options: {
      recipientEmail: string;
      subject: string;
      message?: string;
      filename: string;
      businessId?: string;
    }
  ): Promise<{ success: boolean; message: string }> {
    const base64 = this.getBase64(doc);
    return await reportEmailService.sendReportEmail({
      recipient_email: options.recipientEmail,
      subject: options.subject,
      message: options.message,
      filename: options.filename,
      pdf_base64: base64,
      business_id: options.businessId || DEFAULT_BUSINESS_ID,
    });
  },
};

export default pdfService;
