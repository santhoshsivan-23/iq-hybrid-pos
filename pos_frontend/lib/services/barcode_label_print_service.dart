import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../models/printer_settings_model.dart';
import '../models/product_model.dart';
import '../printing/barcode_label_escpos.dart';
import '../printing/esc_pos.dart';
import '../printing/lan_printer.dart';
import '../printing/usb_printer.dart';
import 'printer_service.dart';

// ══════════════════════════════════════════════════════
//  BARCODE LABEL PRINT SERVICE
//
//      selected products
//            ↓
//      validate (SKU present and encodable)
//            ↓
//      split into batches of 10
//            ↓
//      for each batch:  build bytes → send → CUT → wait
//            ↓
//      report what printed
//
//  Completely separate from order and kitchen receipt printing. It does not
//  read the per-printer Order Receipt / Kitchen Receipt toggles, does not go
//  through `printReceipt`, and does not touch the routing those two documents
//  use — a barcode run cannot start, stop or redirect either of them, and
//  turning both receipt toggles off on a printer does not stop it printing
//  labels. What is shared is the transport underneath: the same USB and LAN
//  writers, reached with a byte stream this service builds itself.
// ══════════════════════════════════════════════════════

/// How many labels go on one strip before the paper is cut.
///
/// Ten is the batch size the counter works in: a strip of ten is about as much
/// as fits in a hand, and cutting after each one means a long run can be torn
/// off and distributed while the rest is still printing.
const int kBarcodeBatchSize = 10;

/// What a print run did.
class BarcodePrintResult {
  /// Products whose labels reached the printer.
  final List<ProductModel> printed;

  /// Products refused before printing because they carry no usable SKU.
  ///
  /// Reported rather than silently dropped: the operator selected them and
  /// would otherwise be counting labels and coming up short with no idea why.
  final List<ProductModel> skipped;

  /// How many batches were sent — one cut each.
  final int batches;

  /// Set when the run failed outright. [printed] is what got out before it did.
  final String? error;

  const BarcodePrintResult({
    this.printed = const [],
    this.skipped = const [],
    this.batches = 0,
    this.error,
  });

  bool get success => error == null && printed.isNotEmpty;
  bool get hasSkipped => skipped.isNotEmpty;
}

class BarcodeLabelPrintService {
  BarcodeLabelPrintService._();
  static final BarcodeLabelPrintService instance = BarcodeLabelPrintService._();

  /// Swappable for tests, which have no printer on the other end.
  ///
  /// Takes the printer and the finished bytes, which is the whole of what this
  /// service asks of a transport.
  @visibleForTesting
  Future<void> Function(PrinterSettings printer, Uint8List bytes)? sendOverride;

  /// Which products can be turned into a label.
  ///
  /// A product needs a SKU, and that SKU has to be expressible in Code 39.
  /// Both are checked before anything is sent: a thermal printer handed an
  /// invalid barcode payload prints a blank strip, and the operator finds out
  /// by looking at wasted paper.
  static List<ProductModel> printable(Iterable<ProductModel> products) =>
      products.where((p) => _labelFor(p).isPrintable).toList();

  static List<ProductModel> unprintable(Iterable<ProductModel> products) =>
      products.where((p) => !_labelFor(p).isPrintable).toList();

  static BarcodeLabel _labelFor(ProductModel product) => BarcodeLabel(
        productName: product.name,
        sku: product.scanCode ?? '',
      );

  /// Printers a barcode run can be sent to.
  ///
  /// Every enabled printer, regardless of its Order Receipt and Kitchen
  /// Receipt toggles. Those two settings say which *documents* a printer takes
  /// and a barcode label is neither — reading them here would mean a counter
  /// printer set to kitchen-only silently refused labels, which is a rule
  /// nobody wrote down.
  Future<List<PrinterSettings>> availablePrinters() async {
    final printers = await PrinterService.instance.list();
    return printers.where((p) => p.isEnabled).toList();
  }

  /// The printer a run defaults to: the one marked default, else the first
  /// enabled one.
  Future<PrinterSettings?> defaultPrinter() async {
    final printers = await availablePrinters();
    if (printers.isEmpty) return null;
    for (final p in printers) {
      if (p.isDefault) return p;
    }
    return printers.first;
  }

  /// Prints [products] as barcode labels, ten to a strip.
  ///
  /// Batches are sent one at a time and each is awaited before the next
  /// starts. That is not politeness: two jobs racing into the Windows spooler
  /// interleave their bytes, and half an ESC/POS barcode command followed by
  /// half of another prints as noise.
  Future<BarcodePrintResult> printLabels({
    required List<ProductModel> products,
    PrinterSettings? printer,
  }) async {
    if (products.isEmpty) {
      return const BarcodePrintResult(
        error: 'Please select at least one product to print.',
      );
    }

    final good = printable(products);
    final bad = unprintable(products);

    if (good.isEmpty) {
      return BarcodePrintResult(
        skipped: bad,
        error: bad.length == 1
            ? 'This product does not have an SKU and cannot be printed as a '
                'barcode.'
            : 'None of the selected products have an SKU, so none of them can '
                'be printed as a barcode.',
      );
    }

    final target = printer ?? await defaultPrinter();
    if (target == null) {
      return BarcodePrintResult(
        skipped: bad,
        error: 'Barcode printer is not connected. Please check the printer '
            'connection.',
      );
    }

    final batches = <List<ProductModel>>[];
    for (var i = 0; i < good.length; i += kBarcodeBatchSize) {
      batches.add(good.sublist(
        i,
        (i + kBarcodeBatchSize).clamp(0, good.length),
      ));
    }

    final done = <ProductModel>[];
    for (var i = 0; i < batches.length; i++) {
      final batch = batches[i];
      final bytes = buildBarcodeBatch(
        batch.map(_labelFor).toList(),
        paperSize: target.paperSize,
      );

      try {
        await _send(target, bytes);
      } catch (err) {
        return BarcodePrintResult(
          printed: done,
          skipped: bad,
          batches: i,
          // Names the batch, because a run that failed at strip three has
          // already put twenty labels on the counter and the operator needs to
          // know where to resume.
          error: done.isEmpty
              ? 'Barcode printer is not connected. Please check the printer '
                  'connection.'
              : 'Printing stopped after ${done.length} label(s): '
                  '${_message(err)}',
        );
      }
      done.addAll(batch);
    }

    return BarcodePrintResult(
      printed: done,
      skipped: bad,
      batches: batches.length,
    );
  }

  /// Puts one batch on the wire.
  ///
  /// Reuses the existing transports rather than reimplementing them — the same
  /// raw-USB writer and the same LAN socket the receipt path uses — but never
  /// the receipt *builder*, so no barcode condition ends up inside the code
  /// that formats a customer receipt.
  Future<void> _send(PrinterSettings printer, Uint8List bytes) async {
    final override = sendOverride;
    if (override != null) return override(printer, bytes);

    if (printer.connectionType == 'lan') {
      await sendToLanPrinter(printer.ipAddress, printer.port, bytes);
      return;
    }

    if (kIsWeb || (!Platform.isWindows && !Platform.isAndroid)) {
      throw Exception(
        'USB printing is not supported on this platform. Add the printer as a '
        'LAN printer instead.',
      );
    }

    await sendRawToUsb(
      deviceName: printer.usbDeviceKey ?? printer.printerName,
      bytes: bytes,
    );
  }

  /// A single label, for the "test this printer takes barcodes" case.
  Future<BarcodePrintResult> printOne(
    ProductModel product, {
    PrinterSettings? printer,
  }) =>
      printLabels(products: [product], printer: printer);

  static String _message(Object err) {
    final text = err.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }
}

/// The paper width label geometry is tuned for, when no printer says otherwise.
const String kDefaultLabelPaper = PaperSize.mm80;
