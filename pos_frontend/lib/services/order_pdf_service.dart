import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../constants/app_constants.dart';
import 'report_storage_service.dart';

// ══════════════════════════════════════════════════════
//  ORDER PDF SERVICE
//
//  Generates a clean, professional IQ POS order invoice PDF
//  with a signature green-accented theme, structured item table,
//  and full money breakdown.
// ══════════════════════════════════════════════════════

class OrderPdfService {
  OrderPdfService._();
  static final OrderPdfService instance = OrderPdfService._();

  // Color Palette matching IQ POS Green Theme
  static const PdfColor brandGreen = PdfColor.fromInt(0xFF10B981);
  static const PdfColor darkGreen = PdfColor.fromInt(0xFF047857);
  static const PdfColor lightGreen = PdfColor.fromInt(0xFFECFDF5);
  static const PdfColor borderGreen = PdfColor.fromInt(0xFF10B981);
  static const PdfColor textBlack = PdfColor.fromInt(0xFF111827);
  static const PdfColor textDark = PdfColor.fromInt(0xFF374151);
  static const PdfColor textMuted = PdfColor.fromInt(0xFF6B7280);
  static const PdfColor bgMuted = PdfColor.fromInt(0xFFF9FAFB);

  /// Generates a PDF file for the given [order] data and saves it to a temporary file
  /// or directly into `Downloads/IQPOS/Reports/` if [saveToReportsFolder] is true.
  Future<File> generateOrderPdf(
    Map<String, dynamic> order, {
    bool saveToReportsFolder = false,
  }) async {
    final pdf = pw.Document();

    final orderNum = order['order_number'] as String? ?? 'ORD-0000';
    final items = order['items'] as List<dynamic>? ?? [];
    final subtotal = AppConstants.parseDouble(order['subtotal']);
    final discount = AppConstants.parseDouble(order['discount_amount']);
    final taxAmount = AppConstants.parseDouble(order['tax_amount']);
    final taxPct = AppConstants.parseDouble(order['tax_percentage']);
    final grandTotal = AppConstants.parseDouble(order['grand_total']);
    final status = order['order_status'] as String? ?? 'Completed';
    final createdAt = order['created_at'] as String? ?? '';
    final orderType = order['order_type'] as String? ?? 'QuickSale';
    final floorName = order['floor_name'] as String?;
    final tableName = order['table_name'] as String?;
    final customerName = order['customer_name'] as String?;
    final customerPhone = order['customer_phone'] as String?;
    final paymentMethod = order['payment_method'] as String? ?? order['payment_type'] as String?;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // ── 1. Header: Brand & Order Summary ──
              _buildHeader(orderNum, createdAt, status),
              pw.SizedBox(height: 14),

              // ── 2. Order & Customer Info Card ──
              _buildOrderInfoCard(
                orderType: orderType,
                floorName: floorName,
                tableName: tableName,
                customerName: customerName,
                customerPhone: customerPhone,
                paymentMethod: paymentMethod,
              ),
              pw.SizedBox(height: 18),

              // ── 3. Items Table ──
              _buildItemsTable(items),
              pw.SizedBox(height: 14),

              // ── 4. Totals Breakdown ──
              _buildTotalsSection(
                subtotal: subtotal,
                discount: discount,
                taxAmount: taxAmount,
                taxPct: taxPct,
                grandTotal: grandTotal,
              ),

              pw.Spacer(),

              // ── 5. Footer ──
              _buildFooter(),
            ],
          );
        },
      ),
    );

    final safeOrderNum = orderNum.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final filename = 'IQ_POS_Order_$safeOrderNum.pdf';
    final bytes = await pdf.save();

    if (saveToReportsFolder) {
      final savedItem = await ReportStorageService.instance.saveReportBytes(
        bytes: bytes,
        fileName: filename,
      );
      return File(savedItem.path);
    } else {
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }
  }

  /// Generates a standardized IQ POS executive sales & analytics report PDF
  /// and saves it directly to local downloads (`Downloads/IQPOS/Reports/`).
  Future<File> generateAnalyticsReportPdf({
    required Map<String, dynamic> stats,
    dynamic paymentBreakdown = const [],
    dynamic orderTypeBreakdown = const [],
    dynamic productAnalysis = const [],
    dynamic categoryAnalysis = const [],
    required String startDate,
    required String endDate,
    String? businessName,
    String? businessId,
    bool saveToReportsFolder = true,
  }) async {
    final pdf = pw.Document();

    final totalSales = AppConstants.parseDouble(stats['total_sales']);
    final netSales = AppConstants.parseDouble(stats['net_sales']);
    final totalRevenue = AppConstants.parseDouble(stats['total_revenue'] ?? stats['total_sales']);
    final totalOrders = AppConstants.parseInt(stats['total_orders'], 0);
    final completedOrders = AppConstants.parseInt(stats['completed_orders'], 0);
    final cancelledOrders = AppConstants.parseInt(stats['cancelled_orders'], 0);
    final totalDiscount = AppConstants.parseDouble(stats['total_discount']);
    final totalTax = AppConstants.parseDouble(stats['total_tax']);
    final avgOrderValue = AppConstants.parseDouble(stats['avg_order_value']);

    // Defensive normalization for breakdowns (handles both List<dynamic> and Map<String, dynamic>)
    final List<dynamic> safePaymentBreakdown = [];
    if (paymentBreakdown is List) {
      safePaymentBreakdown.addAll(paymentBreakdown);
    } else if (paymentBreakdown is Map) {
      paymentBreakdown.forEach((method, val) {
        if (val is Map) {
          final count = val['order_count'] ?? val['count'] ?? val['transaction_count'] ?? 0;
          final amount = AppConstants.parseDouble(val['total_amount'] ?? val['amount'] ?? val['total']);
          final pct = AppConstants.parseDouble(val['percentage']);
          safePaymentBreakdown.add({
            'payment_method': method.toString(),
            'order_count': AppConstants.parseInt(count),
            'total_amount': amount,
            'percentage': pct,
          });
        } else {
          safePaymentBreakdown.add({
            'payment_method': method.toString(),
            'order_count': 1,
            'total_amount': AppConstants.parseDouble(val),
            'percentage': 0.0,
          });
        }
      });
    }

    final List<dynamic> safeOrderTypeBreakdown = [];
    if (orderTypeBreakdown is List) {
      safeOrderTypeBreakdown.addAll(orderTypeBreakdown);
    } else if (orderTypeBreakdown is Map) {
      orderTypeBreakdown.forEach((type, val) {
        if (val is Map) {
          final count = val['order_count'] ?? val['count'] ?? 0;
          final amount = AppConstants.parseDouble(val['total_amount'] ?? val['amount'] ?? val['revenue'] ?? val['total']);
          final pct = AppConstants.parseDouble(val['percentage']);
          safeOrderTypeBreakdown.add({
            'order_type': type.toString(),
            'order_count': AppConstants.parseInt(count),
            'total_amount': amount,
            'percentage': pct,
          });
        } else {
          safeOrderTypeBreakdown.add({
            'order_type': type.toString(),
            'order_count': 1,
            'total_amount': AppConstants.parseDouble(val),
            'percentage': 0.0,
          });
        }
      });
    }

    final List<dynamic> safeProductAnalysis = [];
    if (productAnalysis is List) {
      safeProductAnalysis.addAll(productAnalysis);
    } else if (productAnalysis is Map) {
      safeProductAnalysis.addAll(productAnalysis.values);
    }

    final List<dynamic> safeCategoryAnalysis = [];
    if (categoryAnalysis is List) {
      safeCategoryAnalysis.addAll(categoryAnalysis);
    } else if (categoryAnalysis is Map) {
      safeCategoryAnalysis.addAll(categoryAnalysis.values);
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context context) => _buildAnalyticsReportHeader(
          businessName: businessName ?? 'IQ Restaurant POS',
          businessId: businessId ?? '100',
          startDate: startDate,
          endDate: endDate,
        ),
        footer: (pw.Context context) => _buildAnalyticsReportFooter(context),
        build: (pw.Context context) {
          return [
            pw.SizedBox(height: 10),
            // Executive KPI summary cards
            _buildExecutiveKpiCards(
              totalRevenue: totalRevenue,
              netSales: netSales,
              grossSales: totalSales,
              totalOrders: totalOrders,
              completedOrders: completedOrders,
              cancelledOrders: cancelledOrders,
              totalTax: totalTax,
              totalDiscount: totalDiscount,
              avgOrderValue: avgOrderValue,
            ),
            pw.SizedBox(height: 16),

            // Payment Methods Breakdown
            if (safePaymentBreakdown.isNotEmpty) ...[
              _buildSectionTitle('Payment Methods Breakdown'),
              pw.SizedBox(height: 6),
              _buildPaymentBreakdownTable(safePaymentBreakdown),
              pw.SizedBox(height: 14),
            ],

            // Order Types Breakdown
            if (safeOrderTypeBreakdown.isNotEmpty) ...[
              _buildSectionTitle('Order Types & Service Distribution'),
              pw.SizedBox(height: 6),
              _buildOrderTypeBreakdownTable(safeOrderTypeBreakdown),
              pw.SizedBox(height: 14),
            ],

            // Top Products Table
            if (safeProductAnalysis.isNotEmpty) ...[
              _buildSectionTitle('Top Selling Menu Items'),
              pw.SizedBox(height: 6),
              _buildProductAnalysisTable(safeProductAnalysis),
              pw.SizedBox(height: 14),
            ],

            // Category Breakdown Table
            if (safeCategoryAnalysis.isNotEmpty) ...[
              _buildSectionTitle('Category Sales Performance'),
              pw.SizedBox(height: 6),
              _buildCategoryAnalysisTable(safeCategoryAnalysis),
              pw.SizedBox(height: 14),
            ],
          ];
        },
      ),
    );

    final bytes = await pdf.save();

    if (saveToReportsFolder) {
      DateTime sDt;
      DateTime eDt;
      try {
        sDt = DateTime.parse(startDate);
      } catch (_) {
        sDt = DateTime.now();
      }
      try {
        eDt = DateTime.parse(endDate);
      } catch (_) {
        eDt = DateTime.now();
      }

      final fileName = ReportStorageService.instance.generateAnalyticsReportFileName(
        startDate: sDt,
        endDate: eDt,
      );

      final savedItem = await ReportStorageService.instance.saveReportBytes(
        bytes: bytes,
        fileName: fileName,
      );
      return File(savedItem.path);
    } else {
      final safeStart = startDate.replaceAll(':', '-');
      final safeEnd = endDate.replaceAll(':', '-');
      final filename = 'IQ_POS_Analytics_${safeStart}_to_$safeEnd.pdf';
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }
  }

  // ── Header Widget ──
  pw.Widget _buildHeader(String orderNum, String createdAt, String status) {
    final statusColor = status.toLowerCase() == 'cancelled' || status.toLowerCase() == 'canceled'
        ? const PdfColor.fromInt(0xFFEF4444)
        : darkGreen;
    final statusBg = status.toLowerCase() == 'cancelled' || status.toLowerCase() == 'canceled'
        ? const PdfColor.fromInt(0xFFFEE2E2)
        : lightGreen;

    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: brandGreen, width: 2)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                children: [
                  pw.Container(
                    width: 24,
                    height: 24,
                    decoration: pw.BoxDecoration(
                      color: brandGreen,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    alignment: pw.Alignment.center,
                    child: pw.Text(
                      'IQ',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Text(
                    'IQ POS',
                    style: pw.TextStyle(
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                      color: textBlack,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Order Invoice & Customer Receipt',
                style: const pw.TextStyle(fontSize: 11, color: textMuted),
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Order #$orderNum',
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                  color: darkGreen,
                ),
              ),
              pw.SizedBox(height: 4),
              if (createdAt.isNotEmpty)
                pw.Text(
                  'Date: ${_formatDate(createdAt)}',
                  style: const pw.TextStyle(fontSize: 10, color: textDark),
                ),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: pw.BoxDecoration(
                  color: statusBg,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: statusColor, width: 0.8),
                ),
                child: pw.Text(
                  status.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Order Info Card ──
  pw.Widget _buildOrderInfoCard({
    required String orderType,
    String? floorName,
    String? tableName,
    String? customerName,
    String? customerPhone,
    String? paymentMethod,
  }) {
    final typeLabel = orderType == 'DineIn'
        ? 'Dine-In | ${floorName ?? 'Floor'} | ${tableName ?? 'Table'}'
        : 'Quick Sale / Takeaway';

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: pw.BoxDecoration(
        color: bgMuted,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: const PdfColor.fromInt(0xFFD1FAE5), width: 1),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                children: [
                  pw.Text('Service Type: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: textDark)),
                  pw.Text(typeLabel, style: const pw.TextStyle(fontSize: 10, color: textBlack)),
                ],
              ),
              if (customerName != null && customerName.isNotEmpty) ...[
                pw.SizedBox(height: 4),
                pw.Row(
                  children: [
                    pw.Text('Customer: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: textDark)),
                    pw.Text(
                      '$customerName${customerPhone != null && customerPhone.isNotEmpty ? ' ($customerPhone)' : ''}',
                      style: const pw.TextStyle(fontSize: 10, color: textBlack),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (paymentMethod != null && paymentMethod.isNotEmpty)
            pw.Row(
              children: [
                pw.Text('Payment: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: textDark)),
                pw.Text(paymentMethod.toUpperCase(), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: darkGreen)),
              ],
            ),
        ],
      ),
    );
  }

  // ── Items Table ──
  pw.Widget _buildItemsTable(List<dynamic> items) {
    final headerStyle = pw.TextStyle(
      color: textBlack,
      fontSize: 10,
      fontWeight: pw.FontWeight.bold,
    );

    return pw.Table(
      border: pw.TableBorder.all(color: borderGreen, width: 0.8),
      columnWidths: {
        0: const pw.FlexColumnWidth(5),
        1: const pw.FlexColumnWidth(1.5),
        2: const pw.FlexColumnWidth(2),
        3: const pw.FlexColumnWidth(2),
      },
      children: [
        // Table Header
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: lightGreen),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: pw.Text('Product Description', style: headerStyle),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: pw.Text('Qty', style: headerStyle, textAlign: pw.TextAlign.right),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: pw.Text('Unit Price', style: headerStyle, textAlign: pw.TextAlign.right),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: pw.Text('Total', style: headerStyle, textAlign: pw.TextAlign.right),
            ),
          ],
        ),
        // Item Rows
        ...items.asMap().entries.map((entry) {
          final i = entry.key;
          final it = entry.value as Map<String, dynamic>;
          final rawName = it['product_name'] as String? ?? 'Product';
          final qty = AppConstants.parseInt(it['quantity'], 1);
          final price = AppConstants.parseDouble(it['price']);
          final total = price * qty;

          final nameLines = rawName.split('\n');
          final mainName = nameLines.first;
          final subLines = nameLines.skip(1).toList();

          final rowColor = i.isEven ? PdfColors.white : bgMuted;

          return pw.TableRow(
            decoration: pw.BoxDecoration(color: rowColor),
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      mainName,
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: textBlack,
                      ),
                    ),
                    if (subLines.isNotEmpty)
                      ...subLines.map(
                        (sub) => pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 2, left: 6),
                          child: pw.Text(
                            '- $sub',
                            style: const pw.TextStyle(fontSize: 8.5, color: textMuted),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: pw.Text(
                  'x$qty',
                  style: const pw.TextStyle(fontSize: 10, color: textDark),
                  textAlign: pw.TextAlign.right,
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: pw.Text(
                  'Rs. ${price.toStringAsFixed(2)}',
                  style: const pw.TextStyle(fontSize: 10, color: textDark),
                  textAlign: pw.TextAlign.right,
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: pw.Text(
                  'Rs. ${total.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: textBlack,
                  ),
                  textAlign: pw.TextAlign.right,
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  // ── Totals Section ──
  pw.Widget _buildTotalsSection({
    required double subtotal,
    required double discount,
    required double taxAmount,
    required double taxPct,
    required double grandTotal,
  }) {
    return pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Container(
        width: 240,
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: bgMuted,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: borderGreen, width: 0.8),
        ),
        child: pw.Column(
          children: [
            _buildSummaryLine('Subtotal', 'Rs. ${subtotal.toStringAsFixed(2)}'),
            if (discount > 0) ...[
              pw.SizedBox(height: 4),
              _buildSummaryLine('Discount', '- Rs. ${discount.toStringAsFixed(2)}', isDiscount: true),
            ],
            if (taxAmount > 0) ...[
              pw.SizedBox(height: 4),
              _buildSummaryLine(
                taxPct > 0 ? 'Tax (${taxPct.toStringAsFixed(1)}%)' : 'Tax',
                '+ Rs. ${taxAmount.toStringAsFixed(2)}',
              ),
            ],
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6),
              child: pw.Divider(color: borderGreen, thickness: 1),
            ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Grand Total:',
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: textBlack,
                  ),
                ),
                pw.Text(
                  'Rs. ${grandTotal.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: darkGreen,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  pw.Widget _buildSummaryLine(String label, String value, {bool isDiscount = false}) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 10, color: textDark),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            color: isDiscount ? const PdfColor.fromInt(0xFFEF4444) : textBlack,
          ),
        ),
      ],
    );
  }

  // ── Footer ──
  pw.Widget _buildFooter() {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: borderGreen, width: 1)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Thank you for your business! | Generated by IQ POS',
            style: const pw.TextStyle(fontSize: 9, color: textMuted),
          ),
          pw.Text(
            'www.iqpos.com',
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: darkGreen),
          ),
        ],
      ),
    );
  }

  // ── Analytics Report Helpers ──

  pw.Widget _buildAnalyticsReportHeader({
    required String businessName,
    required String businessId,
    required String startDate,
    required String endDate,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: brandGreen, width: 2)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                children: [
                  pw.Container(
                    width: 24,
                    height: 24,
                    decoration: pw.BoxDecoration(
                      color: brandGreen,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    alignment: pw.Alignment.center,
                    child: pw.Text(
                      'IQ',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Text(
                    businessName,
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: textBlack,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Executive Sales & Analytics Report',
                style: const pw.TextStyle(fontSize: 11, color: textMuted),
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: pw.BoxDecoration(
                  color: lightGreen,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: borderGreen, width: 0.8),
                ),
                child: pw.Text(
                  'PERIOD: $startDate to $endDate',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: darkGreen,
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Business ID: $businessId',
                style: const pw.TextStyle(fontSize: 9, color: textDark),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildExecutiveKpiCards({
    required double totalRevenue,
    required double netSales,
    required double grossSales,
    required int totalOrders,
    required int completedOrders,
    required int cancelledOrders,
    required double totalTax,
    required double totalDiscount,
    required double avgOrderValue,
  }) {
    return pw.Column(
      children: [
        pw.Row(
          children: [
            pw.Expanded(
              child: _buildKpiCard('Total Revenue', 'Rs. ${totalRevenue.toStringAsFixed(2)}', isPrimary: true),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiCard('Net Sales', 'Rs. ${netSales.toStringAsFixed(2)}'),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiCard('Gross Sales', 'Rs. ${grossSales.toStringAsFixed(2)}'),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Row(
          children: [
            pw.Expanded(
              child: _buildKpiCard('Total Orders', '$totalOrders ($completedOrders Completed)'),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiCard('Tax Collected', 'Rs. ${totalTax.toStringAsFixed(2)}'),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiCard('Avg Order Value', 'Rs. ${avgOrderValue.toStringAsFixed(2)}'),
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _buildKpiCard(String label, String value, {bool isPrimary = false}) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: pw.BoxDecoration(
        color: isPrimary ? lightGreen : bgMuted,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(
          color: isPrimary ? darkGreen : borderGreen,
          width: isPrimary ? 1.2 : 0.8,
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label.toUpperCase(),
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: isPrimary ? darkGreen : textMuted,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: isPrimary ? darkGreen : textBlack,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSectionTitle(String title) {
    return pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 12,
        fontWeight: pw.FontWeight.bold,
        color: darkGreen,
      ),
    );
  }

  pw.Widget _buildPaymentBreakdownTable(List<dynamic> paymentBreakdown) {
    final headerStyle = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: textBlack);
    return pw.Table(
      border: pw.TableBorder.all(color: borderGreen, width: 0.8),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: lightGreen),
          children: [
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Payment Method', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Orders', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Total Amount', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Share %', style: headerStyle, textAlign: pw.TextAlign.right)),
          ],
        ),
        ...paymentBreakdown.asMap().entries.map((e) {
          final it = e.value is Map<String, dynamic>
              ? e.value as Map<String, dynamic>
              : (e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{});
          final method = it['payment_method'] as String? ?? 'Other';
          final count = it['order_count'] ?? it['count'] ?? 0;
          final total = AppConstants.parseDouble(it['total_amount'] ?? it['total'] ?? it['amount']);
          final pct = AppConstants.parseDouble(it['percentage']);
          return pw.TableRow(
            decoration: pw.BoxDecoration(color: e.key.isEven ? PdfColors.white : bgMuted),
            children: [
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(method, style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('$count', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('Rs. ${total.toStringAsFixed(2)}', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('${pct.toStringAsFixed(1)}%', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
            ],
          );
        }),
      ],
    );
  }

  pw.Widget _buildOrderTypeBreakdownTable(List<dynamic> orderTypeBreakdown) {
    final headerStyle = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: textBlack);
    return pw.Table(
      border: pw.TableBorder.all(color: borderGreen, width: 0.8),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: lightGreen),
          children: [
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Service Type', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Orders', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Total Sales', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Share %', style: headerStyle, textAlign: pw.TextAlign.right)),
          ],
        ),
        ...orderTypeBreakdown.asMap().entries.map((e) {
          final it = e.value is Map<String, dynamic>
              ? e.value as Map<String, dynamic>
              : (e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{});
          final type = it['order_type'] as String? ?? 'QuickSale';
          final count = it['order_count'] ?? it['count'] ?? 0;
          final total = AppConstants.parseDouble(it['total_amount'] ?? it['total'] ?? it['amount'] ?? it['revenue']);
          final pct = AppConstants.parseDouble(it['percentage']);
          return pw.TableRow(
            decoration: pw.BoxDecoration(color: e.key.isEven ? PdfColors.white : bgMuted),
            children: [
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(type, style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('$count', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('Rs. ${total.toStringAsFixed(2)}', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('${pct.toStringAsFixed(1)}%', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
            ],
          );
        }),
      ],
    );
  }

  pw.Widget _buildProductAnalysisTable(List<dynamic> productAnalysis) {
    final headerStyle = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: textBlack);
    final displayItems = productAnalysis.take(15).toList();
    return pw.Table(
      border: pw.TableBorder.all(color: borderGreen, width: 0.8),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: lightGreen),
          children: [
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('#', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Product Description', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Category', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Qty', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Revenue', style: headerStyle, textAlign: pw.TextAlign.right)),
          ],
        ),
        ...displayItems.asMap().entries.map((e) {
          final it = e.value is Map<String, dynamic>
              ? e.value as Map<String, dynamic>
              : (e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{});
          final name = it['product_name'] as String? ?? it['name'] as String? ?? 'Item';
          final cat = it['category_name'] as String? ?? '-';
          final qty = it['quantity_sold'] ?? it['quantity'] ?? it['units_sold'] ?? 0;
          final total = AppConstants.parseDouble(it['total_revenue'] ?? it['total'] ?? it['revenue'] ?? it['total_sales']);
          return pw.TableRow(
            decoration: pw.BoxDecoration(color: e.key.isEven ? PdfColors.white : bgMuted),
            children: [
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('${e.key + 1}', style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(name, style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(cat, style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('$qty', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('Rs. ${total.toStringAsFixed(2)}', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
            ],
          );
        }),
      ],
    );
  }

  pw.Widget _buildCategoryAnalysisTable(List<dynamic> categoryAnalysis) {
    final headerStyle = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: textBlack);
    return pw.Table(
      border: pw.TableBorder.all(color: borderGreen, width: 0.8),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: lightGreen),
          children: [
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Category Name', style: headerStyle)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Items Sold', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Total Sales', style: headerStyle, textAlign: pw.TextAlign.right)),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Share %', style: headerStyle, textAlign: pw.TextAlign.right)),
          ],
        ),
        ...categoryAnalysis.asMap().entries.map((e) {
          final it = e.value is Map<String, dynamic>
              ? e.value as Map<String, dynamic>
              : (e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{});
          final name = it['category_name'] as String? ?? 'Category';
          final qty = it['items_sold'] ?? it['quantity_sold'] ?? it['units_sold'] ?? it['order_count'] ?? 0;
          final total = AppConstants.parseDouble(it['total_revenue'] ?? it['total'] ?? it['revenue'] ?? it['total_sales']);
          final pct = AppConstants.parseDouble(it['percentage']);
          return pw.TableRow(
            decoration: pw.BoxDecoration(color: e.key.isEven ? PdfColors.white : bgMuted),
            children: [
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(name, style: const pw.TextStyle(fontSize: 8.5))),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('$qty', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('Rs. ${total.toStringAsFixed(2)}', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('${pct.toStringAsFixed(1)}%', style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
            ],
          );
        }),
      ],
    );
  }

  pw.Widget _buildAnalyticsReportFooter(pw.Context context) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: borderGreen, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'IQ POS Executive Report | Confidential',
            style: const pw.TextStyle(fontSize: 8.5, color: textMuted),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: darkGreen),
          ),
        ],
      ),
    );
  }

  static String _formatDate(String isoString) {
    try {
      final dt = DateTime.parse(isoString).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return isoString;
    }
  }
}
