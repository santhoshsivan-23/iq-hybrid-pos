import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../models/product_model.dart';
import 'barcode_view.dart';

// ══════════════════════════════════════════════════════
//  BARCODE PRODUCT PICKER
//
//  The "which products?" step shared by Print Barcode and Export Barcode.
//
//  One widget, two entry points. The two features are independent in what they
//  do with the answer — one drives a printer, the other writes a PDF — but the
//  question they ask is identical, and two copies of a checkbox list would
//  drift the moment one of them gained a search box.
//
//  Products without a usable SKU are shown rather than hidden, greyed and
//  unselectable, with the reason on the row. Hiding them would leave an
//  operator hunting for an item that is on the menu, in the inventory, and
//  simply absent from this list.
// ══════════════════════════════════════════════════════

/// What the picker was opened for. Changes only the wording and the icon.
enum BarcodePickerMode { print, export }

extension _PickerModeInfo on BarcodePickerMode {
  String get title => switch (this) {
        BarcodePickerMode.print => 'Print Barcode',
        BarcodePickerMode.export => 'Export Barcode',
      };

  String get confirmLabel => switch (this) {
        BarcodePickerMode.print => 'Print',
        BarcodePickerMode.export => 'Export PDF',
      };

  IconData get icon => switch (this) {
        BarcodePickerMode.print => Icons.print_rounded,
        BarcodePickerMode.export => Icons.picture_as_pdf_rounded,
      };

  String get emptySelectionMessage => switch (this) {
        BarcodePickerMode.print =>
          'Please select at least one product to print.',
        BarcodePickerMode.export =>
          'Please select at least one product to export.',
      };

  String get unusableReason => switch (this) {
        BarcodePickerMode.print =>
          'No SKU — cannot be printed as a barcode.',
        BarcodePickerMode.export =>
          'No SKU — cannot be exported as a barcode.',
      };
}

/// What the picker hands back. Null when the operator cancelled.
class BarcodePickerSelection {
  final List<ProductModel> products;

  /// Which printer to send to. Always null in export mode.
  final PrinterSettings? printer;

  const BarcodePickerSelection({required this.products, this.printer});
}

/// Opens the picker. Returns null on Cancel.
Future<BarcodePickerSelection?> showBarcodeProductPicker({
  required BuildContext context,
  required BarcodePickerMode mode,
  required List<ProductModel> products,
  List<PrinterSettings> printers = const [],
  PrinterSettings? initialPrinter,
}) {
  return showDialog<BarcodePickerSelection>(
    context: context,
    builder: (_) => _BarcodeProductPicker(
      mode: mode,
      products: products,
      printers: printers,
      initialPrinter: initialPrinter,
    ),
  );
}

class _BarcodeProductPicker extends StatefulWidget {
  final BarcodePickerMode mode;
  final List<ProductModel> products;
  final List<PrinterSettings> printers;
  final PrinterSettings? initialPrinter;

  const _BarcodeProductPicker({
    required this.mode,
    required this.products,
    required this.printers,
    this.initialPrinter,
  });

  @override
  State<_BarcodeProductPicker> createState() => _BarcodeProductPickerState();
}

class _BarcodeProductPickerState extends State<_BarcodeProductPicker> {
  /// Selected product ids. Ids rather than objects so a refetch that rebuilds
  /// the model list cannot silently empty the selection.
  final Set<int> _selected = {};

  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  PrinterSettings? _printer;

  @override
  void initState() {
    super.initState();
    _printer = widget.initialPrinter;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Products that can actually be turned into a barcode.
  List<ProductModel> get _usable =>
      widget.products.where((p) => canEncodeCode39(p.scanCode ?? '')).toList();

  List<ProductModel> get _visible {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.products;
    return widget.products
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            (p.sku?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  bool _isUsable(ProductModel p) => canEncodeCode39(p.scanCode ?? '');

  /// Select All covers what is on screen and selectable, so it means what it
  /// says while a search is filtering the list.
  void _selectAll() {
    setState(() {
      for (final p in _visible.where(_isUsable)) {
        _selected.add(p.id);
      }
    });
  }

  void _deselectAll() {
    setState(() {
      for (final p in _visible) {
        _selected.remove(p.id);
      }
    });
  }

  void _confirm() {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.mode.emptySelectionMessage),
          backgroundColor: AppConstants.posRed,
        ),
      );
      return;
    }

    final chosen =
        widget.products.where((p) => _selected.contains(p.id)).toList();
    Navigator.pop(
      context,
      BarcodePickerSelection(
        products: chosen,
        printer: widget.mode == BarcodePickerMode.print ? _printer : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final usableCount = _usable.length;
    final skippedCount = widget.products.length - usableCount;

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(skippedCount),
            const Divider(height: 1, color: AppConstants.posBorder),
            _buildToolbar(visible),
            const Divider(height: 1, color: AppConstants.posBorder),
            Flexible(
              child: visible.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 44),
                      child: Text(
                        widget.products.isEmpty
                            ? 'No products to show.'
                            : 'No product matches "${_query.trim()}".',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: AppConstants.posBorder),
                      itemBuilder: (_, i) => _buildRow(visible[i]),
                    ),
            ),
            const Divider(height: 1, color: AppConstants.posBorder),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(int skippedCount) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppConstants.posGreenLight,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(widget.mode.icon,
                size: 18, color: AppConstants.posGreen),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.mode.title,
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                Text(
                  skippedCount == 0
                      ? '${_selected.length} of ${widget.products.length} selected'
                      : '${_selected.length} of ${_usable.length} selected · '
                          '$skippedCount without a SKU',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: skippedCount == 0
                        ? AppConstants.posTextMedium
                        : AppConstants.posOrange,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(List<ProductModel> visible) {
    final selectableOnScreen = visible.where(_isUsable).length;
    final selectedOnScreen =
        visible.where((p) => _selected.contains(p.id)).length;
    final allSelected =
        selectableOnScreen > 0 && selectedOnScreen >= selectableOnScreen;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 40,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: GoogleFonts.inter(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 18, color: AppConstants.posTextLight),
                  hintText: 'Search product / SKU…',
                  hintStyle: GoogleFonts.inter(
                      fontSize: 13, color: AppConstants.posTextLight),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide:
                        const BorderSide(color: AppConstants.posBorderMedium),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide:
                        const BorderSide(color: AppConstants.posBorderMedium),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: const BorderSide(color: AppConstants.posGreen),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: allSelected ? _deselectAll : _selectAll,
            style: TextButton.styleFrom(
              foregroundColor: AppConstants.posGreen,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(
              allSelected ? 'Deselect all' : 'Select all',
              style: GoogleFonts.inter(
                  fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(ProductModel product) {
    final usable = _isUsable(product);
    final checked = _selected.contains(product.id);

    return InkWell(
      // Null for an unusable product, so the whole row is inert rather than
      // only the checkbox — a tap that does nothing is less confusing than a
      // tap that silently fails.
      onTap: usable
          ? () => setState(() {
                if (checked) {
                  _selected.remove(product.id);
                } else {
                  _selected.add(product.id);
                }
              })
          : null,
      child: Opacity(
        opacity: usable ? 1 : 0.55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Checkbox(
                value: checked,
                activeColor: AppConstants.posGreen,
                onChanged: usable
                    ? (v) => setState(() {
                          if (v == true) {
                            _selected.add(product.id);
                          } else {
                            _selected.remove(product.id);
                          }
                        })
                    : null,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      usable
                          ? product.scanCode!
                          : widget.mode.unusableReason,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: usable
                            ? AppConstants.posTextMedium
                            : AppConstants.posOrange,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Only Print asks where the job goes. Export writes a file and has
          // no printer to name — showing the control there would imply the PDF
          // depended on a printer being set up, which it does not.
          if (widget.mode == BarcodePickerMode.print &&
              widget.printers.length > 1) ...[
            _buildPrinterPicker(),
            const SizedBox(height: 12),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  foregroundColor: AppConstants.posTextMedium,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                child: Text('Cancel',
                    style: GoogleFonts.inter(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _confirm,
                icon: Icon(widget.mode.icon, size: 17),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                label: Text(
                  widget.mode.confirmLabel,
                  style: GoogleFonts.inter(
                      fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrinterPicker() {
    return Row(
      children: [
        Text(
          'Printer',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppConstants.posTextMedium,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppConstants.posBorderMedium),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<PrinterSettings>(
                value: _printer,
                isDense: true,
                isExpanded: true,
                onChanged: (v) => setState(() => _printer = v),
                items: [
                  for (final p in widget.printers)
                    DropdownMenuItem(
                      value: p,
                      child: Text(
                        p.printerName,
                        style: GoogleFonts.inter(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
