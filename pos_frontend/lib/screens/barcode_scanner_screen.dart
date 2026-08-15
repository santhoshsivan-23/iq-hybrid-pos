import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/barcode_scanner_model.dart';
import '../models/product_model.dart';
import '../services/barcode_label_print_service.dart';
import '../services/barcode_pdf_service.dart';
import '../services/barcode_scanner_service.dart';
import '../services/product_lookup_service.dart';
import '../services/product_service.dart';
import '../utils/currency.dart';
import '../widgets/barcode_product_picker.dart';
import '../widgets/barcode_view.dart';

// ══════════════════════════════════════════════════════
//  BARCODE SCANNER SCREEN
//
//  Setup and test bench for the till's scanner. Three parts, top to bottom:
//
//      ┌──────────────────────────────────────────────┐
//      │              SCANNER DEVICES                 │
//      ├───────────────────────┬──────────────────────┤
//      │   SCANNED PRODUCT     │   PRODUCT SEARCH     │
//      └───────────────────────┴──────────────────────┘
//
//  Nothing here touches a cart or an order. The screen exists to answer one
//  question before service starts — "does a scan reach the app and find the
//  right product" — and adding a sale to that would make the check itself a
//  transaction someone has to undo.
// ══════════════════════════════════════════════════════

class BarcodeScannerScreen extends StatefulWidget {
  final VoidCallback? onMenuToggle;

  const BarcodeScannerScreen({super.key, this.onMenuToggle});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  final BarcodeScannerService _scanner = BarcodeScannerService.instance;

  StreamSubscription<BarcodeScanEvent>? _scanSub;

  /// The product currently shown on the left, from a scan or from a search hit.
  ProductModel? _shownProduct;

  /// Set when the last scan matched nothing, so the left pane can say so.
  String? _unmatchedBarcode;

  /// Set when the lookup itself failed — kept apart from [_unmatchedBarcode]
  /// because "the server did not answer" and "no such product" call for
  /// completely different actions from whoever is standing at the till.
  String? _lookupError;

  /// How the product on the left arrived, shown as a small badge.
  BarcodeScanEvent? _lastScan;

  bool _isLookingUp = false;

  // ── Product search (right column) ──
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _manualCtrl = TextEditingController();
  List<ProductModel> _allProducts = [];
  String _searchQuery = '';
  bool _loadingProducts = true;

  @override
  void initState() {
    super.initState();
    _scanner.addListener(_onScannerChanged);
    _scanSub = _scanner.scans.listen(_onScan);
    _scanner.startWatchingDevices();
    // Asked here rather than at launch: Android 12+ needs a runtime permission
    // to list paired Bluetooth scanners, and a prompt that appears next to the
    // screen explaining what it is for is one an operator can answer. Refresh
    // is chained inside it, so the list is read once the answer is in.
    _scanner.ensureScannerPermissions().then((_) => _scanner.refreshDevices());
    _loadProducts();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanner.removeListener(_onScannerChanged);
    _scanner.stopWatchingDevices();
    _searchCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  void _onScannerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadProducts() async {
    // A high limit rather than paging: the search box filters in memory so a
    // result appears on the keystroke, which is the point of testing here.
    final res = await ProductService.instance.getProducts(limit: 500);
    if (!mounted) return;
    setState(() {
      _allProducts = res['success'] == true
          ? res['products'] as List<ProductModel>
          : [];
      _loadingProducts = false;
    });
  }

  // ── SCAN HANDLING ───────────────────────────────────

  Future<void> _onScan(BarcodeScanEvent event) async {
    if (!mounted) return;
    setState(() {
      _isLookingUp = true;
      _lastScan = event;
      _unmatchedBarcode = null;
      _lookupError = null;
    });

    final result =
        await ProductLookupService.instance.findByBarcode(event.barcode);
    if (!mounted) return;

    setState(() {
      _isLookingUp = false;
      if (result.isFound) {
        _shownProduct = result.product;
      } else if (result.hasError) {
        _lookupError = result.error;
        _shownProduct = null;
      } else {
        _unmatchedBarcode = event.barcode;
        _shownProduct = null;
      }
    });
  }

  /// Loading a product from the search list clears the scan badge: what is on
  /// the left was picked by hand, and leaving "scanned by Honeywell" above it
  /// would misreport where it came from.
  void _showSearchedProduct(ProductModel product) {
    setState(() {
      _shownProduct = product;
      _unmatchedBarcode = null;
      _lookupError = null;
      _lastScan = null;
    });
  }

  // ── PRINT / EXPORT ──────────────────────────────────
  //
  // Two independent features sharing only the product picker and the Code 39
  // encoder. Neither reads the per-printer Order Receipt / Kitchen Receipt
  // toggles, goes through `printReceipt`, or touches receipt routing.

  bool _printing = false;
  bool _exporting = false;

  Future<void> _openPrintPicker() async {
    final printers = await BarcodeLabelPrintService.instance.availablePrinters();
    if (!mounted) return;

    if (printers.isEmpty) {
      _toast(
        'Barcode printer is not connected. Please check the printer connection.',
        isError: true,
      );
      return;
    }

    // Resolved out of the same list the dropdown shows: PrinterSettings has no
    // value equality, so a separately-fetched default would not match any item
    // and the dropdown would throw on an unknown value.
    final fallback = await BarcodeLabelPrintService.instance.defaultPrinter();
    final initial = printers.firstWhere(
      (p) => p.id == fallback?.id,
      orElse: () => printers.first,
    );
    if (!mounted) return;

    final selection = await showBarcodeProductPicker(
      context: context,
      mode: BarcodePickerMode.print,
      products: _allProducts,
      printers: printers,
      initialPrinter: initial,
    );
    if (selection == null || !mounted) return;

    setState(() => _printing = true);
    final result = await BarcodeLabelPrintService.instance.printLabels(
      products: selection.products,
      printer: selection.printer,
    );
    if (!mounted) return;
    setState(() => _printing = false);

    if (result.error != null) {
      _toast(result.error!, isError: true);
      return;
    }

    final labels = result.printed.length;
    final batches = result.batches;
    _toast(
      'Printed $labels barcode label${labels == 1 ? '' : 's'} in '
      '$batches strip${batches == 1 ? '' : 's'}.'
      '${result.hasSkipped ? ' ${result.skipped.length} skipped — no SKU.' : ''}',
    );
  }

  Future<void> _openExportPicker() async {
    final selection = await showBarcodeProductPicker(
      context: context,
      mode: BarcodePickerMode.export,
      products: _allProducts,
    );
    if (selection == null || !mounted) return;

    setState(() => _exporting = true);
    final result =
        await BarcodePdfService.instance.exportToFile(selection.products);
    if (!mounted) return;
    setState(() => _exporting = false);

    if (result.error != null) {
      _toast(result.error!, isError: true);
      return;
    }

    // The full path is quoted back because "where did it go" is the first
    // question after an export, and there is no save dialog to have answered it.
    _toast(
      'Exported ${result.exported.length} label(s) across ${result.pages} '
      'page${result.pages == 1 ? '' : 's'} to ${result.path}.'
      '${result.hasSkipped ? ' ${result.skipped.length} skipped — no SKU.' : ''}',
    );
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? AppConstants.posRed : AppConstants.posGreenDark,
        duration: Duration(seconds: isError ? 5 : 4),
      ),
    );
  }

  List<ProductModel> get _searchResults {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return const [];
    return _allProducts
        .where((p) =>
            p.name.toLowerCase().contains(query) ||
            (p.sku?.toLowerCase().contains(query) ?? false))
        .take(40)
        .toList();
  }

  // ── LAYOUT ──────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppConstants.posBackground,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            const SizedBox(height: 20),
            _buildDevicesCard(),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, constraints) {
                // Below this the two panes would each be too narrow to read a
                // product name in, so they stack instead of shrinking.
                final stacked = constraints.maxWidth < 860;
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildScannedProductCard(),
                      const SizedBox(height: 16),
                      _buildSearchCard(),
                    ],
                  );
                }
                // Each column takes its own height rather than being matched
                // to the taller one. Matching them needs IntrinsicHeight, and
                // the search results are a lazy ListView, which cannot report
                // an intrinsic height at all — asking for one throws the
                // moment a search returns anything.
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildScannedProductCard()),
                    const SizedBox(width: 16),
                    Expanded(child: _buildSearchCard()),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return _Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          children: [
            if (widget.onMenuToggle != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(
                  onPressed: widget.onMenuToggle,
                  icon: const Icon(Icons.menu_rounded, color: AppConstants.posTextDark),
                ),
              ),
            Container(
              width: 42,
              height: 42,
              margin: const EdgeInsets.only(right: 14),
              decoration: BoxDecoration(
                color: AppConstants.posGreenLight,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.qr_code_scanner_rounded,
                size: 22,
                color: AppConstants.posGreen,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Barcode Scanner',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Pick the scanner this till uses, then scan an item to check it '
                    'reaches the app and finds the right product.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            // Print sits left of Export. Both open their own product picker and
            // share nothing downstream — one drives a printer, the other writes a
            // file, and neither can affect the other or any order printing.
            _headerButton(
              label: 'Print Barcode',
              icon: Icons.print_rounded,
              busy: _printing,
              onPressed: _printing ? null : _openPrintPicker,
            ),
            const SizedBox(width: 10),
            _headerButton(
              label: 'Export Barcode',
              icon: Icons.picture_as_pdf_rounded,
              busy: _exporting,
              filled: false,
              onPressed: _exporting ? null : _openExportPicker,
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerButton({
    required String label,
    required IconData icon,
    required bool busy,
    required VoidCallback? onPressed,
    bool filled = true,
  }) {
    final child = busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon, size: 17);

    final padding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 15);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final text = GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700);

    if (filled) {
      return ElevatedButton.icon(
        onPressed: onPressed,
        icon: child,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppConstants.posGreen,
          foregroundColor: Colors.white,
          padding: padding,
          shape: shape,
        ),
        label: Text(label, style: text),
      );
    }

    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: child,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppConstants.posGreen,
        side: const BorderSide(color: AppConstants.posGreenBorder, width: 1.5),
        padding: padding,
        shape: shape,
      ),
      label: Text(label, style: text),
    );
  }

  // ── SCANNER DEVICES ─────────────────────────────────

  Widget _buildDevicesCard() {
    final devices = _scanner.devices;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CardIcon(icon: Icons.qr_code_scanner_rounded),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Scanner Devices',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    Text(
                      'USB scanners and Bluetooth scanners paired through this '
                      "machine's USB Bluetooth dongle.",
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppConstants.posTextMedium,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _scanner.refreshDevices,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                style: TextButton.styleFrom(
                  foregroundColor: AppConstants.posGreen,
                ),
                label: Text(
                  'Refresh',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (devices.isEmpty)
            _EmptyNote(
              text: 'No scanner detected. Plug a USB scanner in, or pair a '
                  'Bluetooth scanner through the USB Bluetooth dongle, then '
                  'press Refresh.',
            )
          else
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppConstants.posBorderMedium),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < devices.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppConstants.posBorder),
                    _buildDeviceRow(devices[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDeviceRow(ScannerDevice device) {
    final isSelected = _scanner.selectedDevice?.id == device.id;
    final hardwareId = BarcodeScannerService.hardwareIdFor(device.id);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          // Status dot — green connected, red disconnected.
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: device.isConnected
                  ? AppConstants.posGreen
                  : AppConstants.posRed,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    _Chip(
                      label: device.connectionType.label,
                      icon: device.connectionType == ScannerConnectionType.bluetooth
                          ? Icons.bluetooth_rounded
                          : Icons.usb_rounded,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      device.isConnected ? 'Connected' : 'Disconnected',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: device.isConnected
                            ? AppConstants.posGreen
                            : AppConstants.posRed,
                      ),
                    ),
                    // Two identical guns on one counter share a friendly name;
                    // the vendor/product ids are what tell them apart.
                    if (hardwareId != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '• $hardwareId',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: AppConstants.posTextLight,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isSelected)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_rounded,
                    size: 17, color: AppConstants.posGreen),
                const SizedBox(width: 5),
                Text(
                  'Selected',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posGreen,
                  ),
                ),
              ],
            )
          else
            OutlinedButton(
              onPressed: () => _scanner.selectDevice(device),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppConstants.posGreen,
                side: const BorderSide(color: AppConstants.posGreenBorder),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: Text(
                'Select',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── LEFT: SCANNED PRODUCT ───────────────────────────

  Widget _buildScannedProductCard() {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CardIcon(icon: Icons.inventory_2_rounded),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'Scanned Product',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ),
              if (_isLookingUp)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppConstants.posGreen,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _buildScannedBody(),
          const SizedBox(height: 14),
          _buildManualEntry(),
        ],
      ),
    );
  }

  Widget _buildScannedBody() {
    if (_lookupError != null) {
      return _StatusBlock(
        icon: Icons.cloud_off_rounded,
        tint: AppConstants.posOrange,
        title: 'Lookup failed',
        // Not "product not found": the barcode may well be fine, and telling
        // the cashier to go and create a product would be wrong advice.
        body: '$_lookupError\nScan again once the connection is back.',
      );
    }

    if (_unmatchedBarcode != null) {
      return _StatusBlock(
        icon: Icons.search_off_rounded,
        tint: AppConstants.posRed,
        title: 'Product Not Found',
        body: 'Scanned barcode could not be matched to an existing product.',
      );
    }

    final product = _shownProduct;
    if (product == null) {
      return _EmptyNote(
        text: _scanner.isScanning
            ? 'Reading…'
            : 'Scan an item, or pick a product from the search on the right.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          product.name,
          style: GoogleFonts.inter(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppConstants.posTextDark,
          ),
        ),
        if (product.subtitle != null && product.subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            product.subtitle!,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: AppConstants.posTextMedium,
            ),
          ),
        ],
        const SizedBox(height: 16),
        // SKU and Barcode are the same string, shown as two rows on purpose:
        // this screen exists to prove the scan resolved correctly, and seeing
        // the scanned value sitting in the SKU row is the proof.
        _Field(
          label: 'SKU',
          value: product.sku?.trim().isNotEmpty == true ? product.sku! : '—',
        ),
        _Field(label: 'Price', value: formatCurrency(product.price)),
        _Field(
          label: 'Stock',
          value: product.isInStock ? 'In Stock' : 'Out of Stock',
          valueColor:
              product.isInStock ? AppConstants.posGreen : AppConstants.posRed,
        ),
        if (product.categoryName != null)
          _Field(label: 'Category', value: product.categoryName!),

        // The same symbol the search row shows, so the two panes can be
        // compared by eye — and so this one can be scanned straight back to
        // confirm the round trip.
        if (product.scanCode != null) ...[
          Text(
            'BARCODE',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppConstants.posTextLight,
            ),
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: BarcodeView(value: product.scanCode!),
          ),
          const SizedBox(height: 10),
        ],

        if (_lastScan != null) ...[
          const SizedBox(height: 6),
          Text(
            'Read by ${_lastScan!.scannerName}'
            '${_lastScan!.connectionType != null ? ' • ${_lastScan!.connectionType!.label}' : ''}',
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: AppConstants.posTextLight,
            ),
          ),
        ],
      ],
    );
  }

  /// Types a barcode by hand and pushes it through the same pipeline a scanner
  /// would. The only way to check the lookup half of the chain on a machine
  /// that has no scanner plugged in yet.
  Widget _buildManualEntry() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _manualCtrl,
            onSubmitted: _submitManual,
            style: GoogleFonts.inter(fontSize: 13.5),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              hintText: 'Type a barcode to test…',
              hintStyle: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.posTextLight,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posBorderMedium),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posBorderMedium),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posGreen),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        ElevatedButton(
          onPressed: () => _submitManual(_manualCtrl.text),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.posGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(
            'Test',
            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  void _submitManual(String value) {
    final code = value.trim();
    if (code.isEmpty) return;
    _manualCtrl.clear();
    _scanner.emitScan(code);
  }

  // ── RIGHT: PRODUCT SEARCH ───────────────────────────

  Widget _buildSearchCard() {
    final results = _searchResults;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CardIcon(icon: Icons.search_rounded),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'Product Search',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v),
            style: GoogleFonts.inter(fontSize: 13.5),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              prefixIcon: const Icon(Icons.search_rounded,
                  size: 19, color: AppConstants.posTextLight),
              hintText: 'Search product / SKU…',
              hintStyle: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.posTextLight,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posBorderMedium),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posBorderMedium),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppConstants.posGreen),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_loadingProducts)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: AppConstants.posGreen),
              ),
            )
          else if (_searchQuery.trim().isEmpty)
            _EmptyNote(text: 'Search by product name or SKU.')
          else if (results.isEmpty)
            _EmptyNote(text: 'No product matches "${_searchQuery.trim()}".')
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: results.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: AppConstants.posBorder),
                itemBuilder: (_, i) => _buildResultRow(results[i]),
              ),
            ),
        ],
      ),
    );
  }

  /// One search hit: the product's name, and under it the actual barcode
  /// drawn from its SKU.
  ///
  /// The bars are the point of this row. Scanning them off the screen puts the
  /// SKU back through the same lookup a physical label would, which is how the
  /// whole chain gets proved without printing anything — and what lands the
  /// product on the left-hand pane.
  ///
  /// No separate `SKU:` line: the caption printed under the bars is the SKU,
  /// and saying it twice on a narrow column pushes the barcode off the row.
  Widget _buildResultRow(ProductModel product) {
    final code = product.scanCode;

    return InkWell(
      onTap: () => _showSearchedProduct(product),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    product.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatCurrency(product.price),
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (code == null)
              Text(
                'No SKU — this product cannot be scanned. Give it one in '
                'Inventory.',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posOrange,
                  height: 1.4,
                ),
              )
            else
              // Horizontally scrollable: a long SKU makes a wide symbol, and
              // squeezing it to fit would narrow the modules below what a
              // scanner can resolve — a barcode that does not scan is worse
              // than one the operator has to nudge sideways.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: BarcodeView(value: code),
              ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════
//  SMALL SHARED PIECES
// ══════════════════════════════════════════════════════

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.posBorder),
      ),
      child: child,
    );
  }
}

class _CardIcon extends StatelessWidget {
  final IconData icon;
  const _CardIcon({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: AppConstants.posGreenLight,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 18, color: AppConstants.posGreen),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final IconData icon;
  const _Chip({required this.label, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppConstants.posBackground,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppConstants.posBorderMedium),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AppConstants.posTextMedium),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppConstants.posTextMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _Field({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppConstants.posTextLight,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppConstants.posTextDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBlock extends StatelessWidget {
  final IconData icon;
  final Color tint;
  final String title;
  final String body;

  const _StatusBlock({
    required this.icon,
    required this.tint,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: tint),
              const SizedBox(width: 8),
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: tint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: AppConstants.posTextMedium,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  final String text;
  const _EmptyNote({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      decoration: BoxDecoration(
        color: AppConstants.posBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppConstants.posBorder),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(
          fontSize: 12.5,
          color: AppConstants.posTextMedium,
          height: 1.5,
        ),
      ),
    );
  }
}
