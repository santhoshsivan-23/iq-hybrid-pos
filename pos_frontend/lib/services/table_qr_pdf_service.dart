import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/floor_table_model.dart';
import 'export_storage.dart';

class TableQrExportResult {
  final String? path;
  final int tablesCount;
  final int pages;
  final String? error;

  const TableQrExportResult({
    this.path,
    this.tablesCount = 0,
    this.pages = 0,
    this.error,
  });

  bool get success => path != null && error == null;
}

class TableQrPdfService {
  TableQrPdfService._();
  static final TableQrPdfService instance = TableQrPdfService._();

  /// Builds a multi-page PDF where each page contains one Table QR code.
  Future<Uint8List> buildPdf({
    required List<TableModel> tables,
    String restaurantName = 'IQ Restaurant POS',
    String baseUrl = 'http://localhost:5173',
  }) async {
    final doc = pw.Document();

    for (final table in tables) {
      final qrUrl = (table.qrUrl != null && table.qrUrl!.isNotEmpty)
          ? table.qrUrl!
          : '$baseUrl/?tableId=${table.id}';

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          build: (pw.Context context) {
            return pw.Container(
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: 2),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(16)),
              ),
              padding: const pw.EdgeInsets.all(32),
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  // ── Top Header ──
                  pw.Column(
                    children: [
                      pw.Text(
                        restaurantName.toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.teal900,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        'SMART ORDERING TABLE PLACARD',
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.grey700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      pw.SizedBox(height: 12),
                      pw.Divider(color: PdfColors.grey300, thickness: 1.5),
                    ],
                  ),

                  // ── Table Title & Floor Info ──
                  pw.Column(
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 10,
                        ),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.teal50,
                          borderRadius: const pw.BorderRadius.all(
                            pw.Radius.circular(30),
                          ),
                          border: pw.Border.all(color: PdfColors.teal300, width: 1.5),
                        ),
                        child: pw.Text(
                          table.tableName.isNotEmpty ? table.tableName.toUpperCase() : 'TABLE #${table.id}',
                          style: pw.TextStyle(
                            fontSize: 28,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.teal900,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 8),
                      pw.Text(
                        (table.floorName != null && table.floorName!.isNotEmpty)
                            ? 'Floor: ${table.floorName}'
                            : 'Dine-In Area',
                        style: const pw.TextStyle(
                          fontSize: 14,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ],
                  ),

                  // ── Scannable QR Code ──
                  pw.Column(
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.all(16),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(color: PdfColors.teal800, width: 2),
                          borderRadius: const pw.BorderRadius.all(
                            pw.Radius.circular(12),
                          ),
                        ),
                        child: pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: qrUrl,
                          width: 220,
                          height: 220,
                        ),
                      ),
                      pw.SizedBox(height: 16),
                      pw.Text(
                        'Scan with your phone camera to view menu & order',
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.teal900,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        qrUrl,
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey600,
                        ),
                      ),
                    ],
                  ),

                  // ── Footer ──
                  pw.Column(
                    children: [
                      pw.Divider(color: PdfColors.grey300, thickness: 1),
                      pw.SizedBox(height: 8),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                            'Table ID: #${table.id}',
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.grey600,
                            ),
                          ),
                          pw.Text(
                            'Powered by IQ POS',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColors.teal900,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    return Uint8List.fromList(await doc.save());
  }

  /// Exports table QR codes to a PDF in `Downloads/IQ POS/Table QR Codes/`.
  Future<TableQrExportResult> exportToFile({
    required List<TableModel> tables,
    String restaurantName = 'IQ Restaurant POS',
    String baseUrl = 'http://localhost:5173',
  }) async {
    if (tables.isEmpty) {
      return const TableQrExportResult(error: 'No tables provided for export.');
    }

    try {
      final bytes = await buildPdf(
        tables: tables,
        restaurantName: restaurantName,
        baseUrl: baseUrl,
      );

      final now = DateTime.now();
      final stamp =
          '${now.year}-${_two(now.month)}-${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
      final fileName = 'table-qr-codes-$stamp.pdf';

      final saved = await ExportStorage.instance.saveTableQrPdf(
        bytes: bytes,
        fileName: fileName,
      );

      return TableQrExportResult(
        path: saved.path,
        tablesCount: tables.length,
        pages: tables.length,
      );
    } catch (e) {
      return TableQrExportResult(
        error: 'Failed to export Table QR Code PDF: $e',
      );
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
