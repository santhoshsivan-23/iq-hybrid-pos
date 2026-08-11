import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/product_model.dart';
import '../widgets/barcode_view.dart';

// ══════════════════════════════════════════════════════
//  BARCODE PDF EXPORT
//
//      selected products
//            ↓
//      validate (SKU present and encodable)
//            ↓
//      10 labels per page, 2 columns × 5 rows
//            ↓
//      more than 10 → more pages, last one part-filled
//            ↓
//      save to disk
//
//  Independent of printing in both directions: exporting does not need a
//  printer configured, does not consult one, and cannot be affected by a
//  printer being offline. The two features share the product picker and the
//  Code 39 encoder, and nothing else.
// ══════════════════════════════════════════════════════

/// Labels per page — five rows of two.
const int kLabelsPerPage = 10;
const int _columns = 2;

/// What an export produced.
class BarcodeExportResult {
  /// Where the file was written, or null when nothing was written.
  final String? path;

  /// Products included in the PDF.
  final List<ProductModel> exported;

  /// Products left out because they carry no usable SKU.
  final List<ProductModel> skipped;

  final int pages;

  /// Set when the export failed or the operator cancelled the save dialog.
  final String? error;

  /// True when the operator backed out rather than anything going wrong.
  final bool cancelled;

  const BarcodeExportResult({
    this.path,
    this.exported = const [],
    this.skipped = const [],
    this.pages = 0,
    this.error,
    this.cancelled = false,
  });

  bool get success => path != null && error == null;
  bool get hasSkipped => skipped.isNotEmpty;
}

class BarcodePdfService {
  BarcodePdfService._();
  static final BarcodePdfService instance = BarcodePdfService._();

  /// Which products can be drawn as a label — same rule as printing: a SKU
  /// that Code 39 can carry.
  static List<ProductModel> exportable(Iterable<ProductModel> products) =>
      products.where((p) => canEncodeCode39(p.scanCode ?? '')).toList();

  static List<ProductModel> unexportable(Iterable<ProductModel> products) =>
      products.where((p) => !canEncodeCode39(p.scanCode ?? '')).toList();

  /// Builds the PDF and hands back its bytes.
  ///
  /// Split from [exportToFile] so the document can be built and checked
  /// without touching the filesystem, which is what makes it testable.
  Future<Uint8List> buildPdf(List<ProductModel> products) async {
    final doc = pw.Document();
    final good = exportable(products);

    for (var start = 0; start < good.length; start += kLabelsPerPage) {
      final pageItems = good.sublist(
        start,
        (start + kLabelsPerPage).clamp(0, good.length),
      );
      doc.addPage(_buildPage(pageItems));
    }

    return Uint8List.fromList(await doc.save());
  }

  pw.Page _buildPage(List<ProductModel> items) {
    // Rows are built two at a time so a part-filled final page leaves an empty
    // cell rather than a stretched one — five rows of two, always.
    final rows = <pw.Widget>[];
    for (var i = 0; i < items.length; i += _columns) {
      final left = items[i];
      final right = i + 1 < items.length ? items[i + 1] : null;

      rows.add(
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(child: _cell(left)),
              pw.SizedBox(width: 8),
              // An empty Expanded, not a missing one: without it the last odd
              // label would stretch across the full page width and print at a
              // different size from every other label in the run.
              pw.Expanded(child: right == null ? pw.SizedBox() : _cell(right)),
            ],
          ),
        ),
      );
      rows.add(pw.SizedBox(height: 8));
    }

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }

  /// One label: product name, SKU, then the bars.
  pw.Widget _cell(ProductModel product) {
    final code = (product.scanCode ?? '').trim().toUpperCase();

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
      ),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            product.name,
            maxLines: 2,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            code,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 6),
          pw.Expanded(child: _bars(code)),
          pw.SizedBox(height: 3),
          // The caption a real label carries, under the bars where a scanner's
          // aiming line will not sit on it.
          pw.Text(code, style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
    );
  }

  /// The Code 39 symbol, drawn as filled rectangles.
  ///
  /// Uses the same [encodeCode39] the on-screen barcode does, so a label
  /// printed from the PDF and the one shown in the app are the same symbol —
  /// if one scans, both do.
  pw.Widget _bars(String code) {
    final modules = encodeCode39(code);
    if (modules == null) {
      return pw.Center(
        child: pw.Text(
          'No barcode',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.red),
        ),
      );
    }

    // Runs of set modules become one rectangle each. Drawing per module would
    // leave hairline seams between adjacent bars at PDF rendering resolution,
    // and a scanner reads those as extra bars.
    final children = <pw.Widget>[];
    var i = 0;
    while (i < modules.length) {
      var j = i;
      while (j < modules.length && modules[j] == modules[i]) {
        j++;
      }
      children.add(
        pw.Expanded(
          flex: j - i,
          child: pw.Container(
            color: modules[i] == '1' ? PdfColors.black : PdfColors.white,
          ),
        ),
      );
      i = j;
    }

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: children,
    );
  }

  /// Builds the PDF and writes it where the operator chooses.
  ///
  /// Windows and the other desktops get a native Save dialog. Android has no
  /// equivalent for a plain file, so the PDF lands in the app's documents
  /// directory and the path is reported back — which is what the caller shows.
  Future<BarcodeExportResult> exportToFile(List<ProductModel> products) async {
    if (products.isEmpty) {
      return const BarcodeExportResult(
        error: 'Please select at least one product to export.',
      );
    }

    final good = exportable(products);
    final bad = unexportable(products);

    if (good.isEmpty) {
      return BarcodeExportResult(
        skipped: bad,
        error: bad.length == 1
            ? 'This product does not have an SKU and cannot be exported as a '
                'barcode.'
            : 'None of the selected products have an SKU, so none of them can '
                'be exported as a barcode.',
      );
    }

    final Uint8List bytes;
    try {
      bytes = await buildPdf(good);
    } catch (err) {
      return BarcodeExportResult(
        skipped: bad,
        error: 'Could not build the PDF: $err',
      );
    }

    final pages = (good.length / kLabelsPerPage).ceil();
    final filename =
        'barcodes-${DateTime.now().toIso8601String().split('T').first}.pdf';

    try {
      final path = await _write(bytes, filename);
      if (path == null) {
        // Cancelled, not failed. Reported apart so the screen stays quiet
        // instead of showing an error for something the operator chose.
        return BarcodeExportResult(
          exported: good,
          skipped: bad,
          pages: pages,
          cancelled: true,
        );
      }
      return BarcodeExportResult(
        path: path,
        exported: good,
        skipped: bad,
        pages: pages,
      );
    } catch (err) {
      return BarcodeExportResult(
        skipped: bad,
        error: 'Could not save the PDF: $err',
      );
    }
  }

  /// Returns the path written, or null when the operator cancelled.
  Future<String?> _write(Uint8List bytes, String filename) async {
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save barcode labels',
        fileName: filename,
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        bytes: bytes,
      );
      if (path == null) return null;

      // On desktop `saveFile` returns the chosen path but does not always
      // write the bytes itself, so the write is done here. Harmless when the
      // platform already wrote them — the content is identical.
      final file = File(path);
      if (!await file.exists() || await file.length() != bytes.length) {
        await file.writeAsBytes(bytes, flush: true);
      }
      return path;
    }

    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}${Platform.pathSeparator}$filename';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }
}
