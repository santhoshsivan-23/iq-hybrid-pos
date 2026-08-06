import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../printing/esc_pos.dart';
import '../services/auth_service.dart';
import '../services/printer_service.dart';
import '../widgets/app_dropdown.dart';

// ══════════════════════════════════════════════════════
//  PRINTERS SCREEN
//
//  Port of `src/pages/Printers.jsx` + `src/components/printers/
//  PrinterFormModal.jsx`: a printer list on the left, an add/edit form panel
//  on the right. Backed by [PrinterService], which is the Dart equivalent of
//  the Electron `printers:*` IPC handlers.
// ══════════════════════════════════════════════════════

class PrintersScreen extends StatefulWidget {
  final VoidCallback? onMenuToggle;

  const PrintersScreen({super.key, this.onMenuToggle});

  @override
  State<PrintersScreen> createState() => _PrintersScreenState();
}

class _PrintersScreenState extends State<PrintersScreen> {
  bool _loading = true;
  List<PrinterSettings> _printers = [];
  PrinterSettings? _editingPrinter; // null = "add printer" mode
  String? _businessNameDefault;

  /// `{ printerId: 'testing' | 'ok' | '<error message>' }`
  final Map<int, String?> _testStatus = {};

  @override
  void initState() {
    super.initState();
    _loadPrinters();
    _loadBusinessName();
  }

  Future<void> _handleToggleKitchenTicket(int id, bool enabled) async {
    await PrinterService.instance.toggleKitchenTicket(id, enabled);
    await _loadPrinters();
  }

  Future<void> _loadBusinessName() async {
    final user = await AuthService.instance.getStoredUser();
    if (!mounted) return;
    setState(() => _businessNameDefault = user?.companyName);
  }

  Future<void> _loadPrinters() async {
    setState(() => _loading = true);
    final data = await PrinterService.instance.list();
    if (!mounted) return;
    setState(() {
      _printers = data;
      _loading = false;
    });
  }

  Future<void> _handleSetDefault(int id) async {
    await PrinterService.instance.setDefault(id);
    await _loadPrinters();
  }

  Future<void> _handleToggleEnabled(int id, bool isEnabled) async {
    await PrinterService.instance.toggleEnabled(id, isEnabled);
    await _loadPrinters();
  }

  Future<void> _handleDelete(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete this printer?',
            style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: GoogleFonts.inter(color: AppConstants.posTextMedium)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posRed),
            child: Text('Delete',
                style: GoogleFonts.inter(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await PrinterService.instance.delete(id);
    if (!mounted) return;
    if (_editingPrinter?.id == id) setState(() => _editingPrinter = null);
    await _loadPrinters();
  }

  Future<void> _handleTestPrint(int id) async {
    setState(() => _testStatus[id] = 'testing');
    final result = await PrinterService.instance.testPrint(id);
    if (!mounted) return;
    setState(() => _testStatus[id] = result.success ? 'ok' : result.error);
    Future.delayed(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _testStatus[id] = null);
    });
  }

  void _handleSaved() {
    setState(() => _editingPrinter = null);
    _loadPrinters();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppConstants.posBackground,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── LEFT: printer list ──
            Expanded(child: _buildListColumn()),
            const SizedBox(width: 24),

            // ── RIGHT: add / edit form ──
            SizedBox(
              width: 420,
              child: Column(
                children: [
                  PrinterFormPanel(
                    key: ValueKey(_editingPrinter?.id ?? 'create'),
                    initialPrinter: _editingPrinter,
                    businessNameDefault: _businessNameDefault,
                    onCancel: () => setState(() => _editingPrinter = null),
                    onSaved: _handleSaved,
                  ),
                  const SizedBox(height: 16),
                  _buildProTipCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (widget.onMenuToggle != null)
              IconButton(
                onPressed: widget.onMenuToggle,
                icon: const Icon(Icons.menu_rounded,
                    color: AppConstants.posTextDark),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Printers',
                      style: GoogleFonts.inter(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posTextDark)),
                  Text('Manage your active printing hardware.',
                      style: GoogleFonts.inter(
                          fontSize: 13, color: AppConstants.posTextMedium)),
                ],
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => setState(() => _editingPrinter = null),
              icon: const Icon(Icons.add_rounded, size: 18),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
              label: Text('Add printer',
                  style: GoogleFonts.inter(
                      fontSize: 13, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        const SizedBox(height: 20),

        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
                child: CircularProgressIndicator(color: AppConstants.posGreen)),
          )
        else if (_printers.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppConstants.posBorder),
            ),
            child: Text(
              'No printers set up yet. Add a USB printer (auto-detected from Windows) or a '
              'LAN printer (manual IP + port) to start printing receipts automatically.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  fontSize: 13, color: AppConstants.posTextMedium, height: 1.5),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppConstants.posBorder),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _printers.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: AppConstants.posBorder),
                  _buildPrinterRow(_printers[i]),
                ],
              ],
            ),
          ),

        const SizedBox(height: 16),
        _buildHelpCard(),
      ],
    );
  }

  Widget _buildPrinterRow(PrinterSettings printer) {
    final status = _testStatus[printer.id];

    return Opacity(
      opacity: printer.isEnabled ? 1 : 0.65,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: printer.isEnabled
                    ? AppConstants.posGreenLight
                    : const Color(0xFFF1F5F9),
              ),
              child: Icon(Icons.print_rounded,
                  size: 20,
                  color: printer.isEnabled
                      ? AppConstants.posGreen
                      : AppConstants.posTextLight),
            ),
            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(printer.printerName,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posTextDark)),
                      ),
                      const SizedBox(width: 8),
                      _chip(printer.connectionType.toUpperCase(),
                          AppConstants.posGreenLight, AppConstants.posGreen),
                      if (printer.isDefault) ...[
                        const SizedBox(width: 6),
                        _chip('DEFAULT', const Color(0xFFECFDF5),
                            const Color(0xFF10B981)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${printer.connectionType == 'lan' ? '${printer.ipAddress}:${printer.port}' : 'USB / OS-installed'}'
                    ' · ${printer.paperSize == PaperSize.mm58 ? '58mm' : '80mm'} roll',
                    style: GoogleFonts.robotoMono(
                        fontSize: 11, color: AppConstants.posTextMedium),
                  ),
                  if (status != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        status == 'testing'
                            ? 'Sending test print…'
                            : status == 'ok'
                                ? 'Test print sent.'
                                : status,
                        style: GoogleFonts.inter(
                            fontSize: 11,
                            color: status == 'ok'
                                ? AppConstants.posGreen
                                : status == 'testing'
                                    ? AppConstants.posTextMedium
                                    : AppConstants.posRed),
                      ),
                    ),
                ],
              ),
            ),

            // Enabled toggle — governs customer receipts.
            _rowSwitch(
              value: printer.isEnabled,
              onChanged: (v) => _handleToggleEnabled(printer.id, v),
              onLabel: 'ACTIVE',
              offLabel: 'INACTIVE',
              onColor: AppConstants.posGreen,
            ),
            const SizedBox(width: 4),

            // Kitchen toggle — independent of the one above, so a site can put
            // tickets on the pass printer and receipts on the counter one.
            // Greyed out while the printer is off entirely: a disabled printer
            // prints nothing, and a live-looking kitchen switch on one would be
            // a promise it cannot keep.
            _rowSwitch(
              value: printer.printKitchenTicket,
              onChanged: printer.isEnabled
                  ? (v) => _handleToggleKitchenTicket(printer.id, v)
                  : null,
              onLabel: 'KITCHEN',
              offLabel: 'NO KITCHEN',
              onColor: const Color(0xFFF59E0B),
            ),
            const SizedBox(width: 8),

            if (!printer.isDefault)
              _smallButton('Make default', () => _handleSetDefault(printer.id)),
            const SizedBox(width: 6),
            _smallButton('Test print', () => _handleTestPrint(printer.id)),
            const SizedBox(width: 6),
            _smallButton(
                'Edit', () => setState(() => _editingPrinter = printer)),
            const SizedBox(width: 6),
            _smallButton('Delete', () => _handleDelete(printer.id),
                danger: true),
          ],
        ),
      ),
    );
  }

  /// A switch with its state spelled out beneath it.
  ///
  /// The label is not decoration: two adjacent switches with no words are a
  /// guessing game, and getting the kitchen one wrong is silent — the paper
  /// simply never appears. A null [onChanged] renders it inert and grey.
  Widget _rowSwitch({
    required bool value,
    required ValueChanged<bool>? onChanged,
    required String onLabel,
    required String offLabel,
    required Color onColor,
  }) {
    final live = onChanged != null;
    return SizedBox(
      width: 76,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: onColor,
            onChanged: onChanged,
          ),
          Text(
            value ? onLabel : offLabel,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: !live
                  ? AppConstants.posTextLight
                  : value
                      ? onColor
                      : AppConstants.posTextLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            style: GoogleFonts.inter(
                fontSize: 9, fontWeight: FontWeight.w800, color: fg)),
      );

  Widget _smallButton(String label, VoidCallback onTap,
          {bool danger = false}) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: danger ? AppConstants.posRedLight : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppConstants.posBorderMedium),
          ),
          child: Text(label,
              style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: danger
                      ? AppConstants.posRed
                      : AppConstants.posTextDark)),
        ),
      );

  Widget _buildHelpCard() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: AppConstants.posBorderMedium,
              style: BorderStyle.solid,
              width: 1),
        ),
        child: Column(
          children: [
            const Icon(Icons.point_of_sale_rounded,
                size: 34, color: AppConstants.posTextLight),
            const SizedBox(height: 8),
            Text('Need to connect a printer?',
                style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark)),
            const SizedBox(height: 4),
            SizedBox(
              width: 300,
              child: Text(
                'USB and LAN printers are supported. Ensure they are on the same subnet as your terminal.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: AppConstants.posTextMedium,
                    height: 1.5),
              ),
            ),
          ],
        ),
      );

  Widget _buildProTipCard() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppConstants.posBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.lightbulb_outline_rounded,
                size: 18, color: AppConstants.posGreen),
            const SizedBox(width: 10),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: AppConstants.posTextMedium,
                      height: 1.5),
                  children: [
                    TextSpan(
                        text: 'Pro Tip: ',
                        style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark)),
                    const TextSpan(text: 'Always perform a '),
                    TextSpan(
                        text: 'Test Print',
                        style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark)),
                    const TextSpan(
                        text:
                            ' after adding a new device to ensure formatting and paper sizes are synchronized.'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

// ══════════════════════════════════════════════════════
//  PRINTER FORM PANEL  (port of PrinterFormModal.jsx)
// ══════════════════════════════════════════════════════

const List<Map<String, String>> _paperSizes = [
  {'value': PaperSize.mm80, 'label': '80mm roll'},
  {'value': PaperSize.mm58, 'label': '58mm roll'},
];

class PrinterFormPanel extends StatefulWidget {
  final PrinterSettings? initialPrinter;
  final String? businessNameDefault;
  final VoidCallback onCancel;
  final VoidCallback onSaved;

  const PrinterFormPanel({
    super.key,
    this.initialPrinter,
    this.businessNameDefault,
    required this.onCancel,
    required this.onSaved,
  });

  @override
  State<PrinterFormPanel> createState() => _PrinterFormPanelState();
}

class _PrinterFormPanelState extends State<PrinterFormPanel> {
  late String _connectionType;
  late TextEditingController _businessName;
  late TextEditingController _printerName;
  late TextEditingController _ipAddress;
  late TextEditingController _port;
  late String _paperSize;

  /// The value to save — either null (no logo), an absolute path (newly
  /// picked file, copied on save) or a filename already in the app dir.
  String? _storeLogo;

  late TextEditingController _addrLine1;
  late TextEditingController _addrLine2;
  late TextEditingController _addrLine3;
  late TextEditingController _addrLine4;
  late TextEditingController _phoneNumber;

  /// Raw bytes used only for the image preview shown in this form.
  Uint8List? _logoPreview;

  List<SystemPrinter> _systemPrinters = [];
  String _error = '';
  bool _submitting = false;

  bool get _isEdit => widget.initialPrinter != null;

  @override
  void initState() {
    super.initState();
    final p = widget.initialPrinter;

    _connectionType = p?.connectionType ?? 'usb';
    _businessName = TextEditingController(
        text: p?.businessName.isNotEmpty == true
            ? p!.businessName
            : (widget.businessNameDefault ?? ''));
    _printerName = TextEditingController(text: p?.printerName ?? '');
    _ipAddress = TextEditingController(text: p?.ipAddress ?? '');
    _port = TextEditingController(
        text: p?.port != null ? p!.port.toString() : '9100');
    _paperSize = p?.paperSize ?? PaperSize.mm80;
    _storeLogo = p?.storeLogoPath;
    _addrLine1 = TextEditingController(text: p?.addrLine1 ?? '');
    _addrLine2 = TextEditingController(text: p?.addrLine2 ?? '');
    _addrLine3 = TextEditingController(text: p?.addrLine3 ?? '');
    _addrLine4 = TextEditingController(text: p?.addrLine4 ?? '');
    _phoneNumber = TextEditingController(text: p?.phoneNumber ?? '');

    // On edit mode: load the existing logo as a preview
    if (p?.storeLogoPath != null) {
      PrinterService.instance.readLogoBytes(p!.storeLogoPath).then((bytes) {
        if (!mounted || bytes == null) return;
        setState(() => _logoPreview = bytes);
      });
    }

    _loadSystemPrinters();
  }

  @override
  void dispose() {
    _businessName.dispose();
    _printerName.dispose();
    _ipAddress.dispose();
    _port.dispose();
    _addrLine1.dispose();
    _addrLine2.dispose();
    _addrLine3.dispose();
    _addrLine4.dispose();
    _phoneNumber.dispose();
    super.dispose();
  }

  Future<void> _loadSystemPrinters() async {
    if (_connectionType != 'usb') return;
    final printers = await PrinterService.instance.getSystemPrinters();
    if (!mounted) return;
    setState(() => _systemPrinters = printers);
  }

  Future<void> _handlePickLogo() async {
    final filePath = await PrinterService.instance.pickLogo();
    if (filePath == null || !mounted) return;

    setState(() => _storeLogo = filePath);

    final bytes = await PrinterService.instance.readLogoBytes(filePath);
    if (!mounted) return;
    setState(() => _logoPreview = bytes);
  }

  void _handleRemoveLogo() {
    setState(() {
      _storeLogo = null;
      _logoPreview = null;
    });
  }

  Future<void> _handleSubmit() async {
    setState(() => _error = '');

    if (_printerName.text.trim().isEmpty) {
      setState(() => _error = _connectionType == 'usb'
          ? 'Choose a detected printer.'
          : 'Printer name is required.');
      return;
    }
    if (_connectionType == 'lan' &&
        (_ipAddress.text.trim().isEmpty || _port.text.trim().isEmpty)) {
      setState(() =>
          _error = 'IP address and port are required for LAN printers.');
      return;
    }

    setState(() => _submitting = true);

    final result = _isEdit
        ? await PrinterService.instance.update(
            id: widget.initialPrinter!.id,
            businessName: _businessName.text.trim(),
            printerName: _printerName.text.trim(),
            connectionType: _connectionType,
            ipAddress:
                _connectionType == 'lan' ? _ipAddress.text.trim() : null,
            port: _connectionType == 'lan'
                ? int.tryParse(_port.text.trim())
                : null,
            paperSize: _paperSize,
            storeLogo: _storeLogo,
            addrLine1: _nullIfEmpty(_addrLine1.text),
            addrLine2: _nullIfEmpty(_addrLine2.text),
            addrLine3: _nullIfEmpty(_addrLine3.text),
            addrLine4: _nullIfEmpty(_addrLine4.text),
            phoneNumber: _nullIfEmpty(_phoneNumber.text),
          )
        : await PrinterService.instance.create(
            businessName: _businessName.text.trim(),
            printerName: _printerName.text.trim(),
            connectionType: _connectionType,
            ipAddress:
                _connectionType == 'lan' ? _ipAddress.text.trim() : null,
            port: _connectionType == 'lan'
                ? int.tryParse(_port.text.trim())
                : null,
            paperSize: _paperSize,
            storeLogo: _storeLogo,
            addrLine1: _nullIfEmpty(_addrLine1.text),
            addrLine2: _nullIfEmpty(_addrLine2.text),
            addrLine3: _nullIfEmpty(_addrLine3.text),
            addrLine4: _nullIfEmpty(_addrLine4.text),
            phoneNumber: _nullIfEmpty(_phoneNumber.text),
          );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (!result.success) {
      setState(() => _error = result.error ?? 'Failed to save printer.');
      return;
    }
    widget.onSaved();
  }

  static String? _nullIfEmpty(String v) => v.trim().isEmpty ? null : v.trim();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.posBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: const BoxDecoration(
              border:
                  Border(bottom: BorderSide(color: AppConstants.posBorder)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(_isEdit ? 'Edit printer' : 'Add printer',
                      style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posTextDark)),
                ),
                Tooltip(
                  message:
                      'USB printers are auto-detected; LAN printers need a manual IP + port.',
                  child: const Icon(Icons.info_outline_rounded,
                      size: 18, color: AppConstants.posTextLight),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Connection type (add mode only)
                if (!_isEdit) ...[
                  _label('Connection type'),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: ['usb', 'lan'].map((type) {
                        final active = _connectionType == type;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _connectionType = type;
                                _printerName.text = '';
                              });
                              _loadSystemPrinters();
                            },
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color:
                                    active ? Colors.white : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                type.toUpperCase(),
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: active
                                        ? AppConstants.posGreen
                                        : AppConstants.posTextMedium),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                _label('Business name (printed on receipts)'),
                const SizedBox(height: 6),
                _textField(_businessName, hint: 'Siva Stores'),
                const SizedBox(height: 16),

                // Store logo
                _label('Store logo (printed at top of receipt)'),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppConstants.posBackground,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppConstants.posBorderMedium),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _logoPreview != null
                          ? Padding(
                              padding: const EdgeInsets.all(4),
                              child: Image.memory(_logoPreview!,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => const Icon(
                                      Icons.image_outlined,
                                      color: AppConstants.posTextLight)),
                            )
                          : const Icon(Icons.image_outlined,
                              size: 24, color: AppConstants.posTextLight),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OutlinedButton(
                            onPressed: _handlePickLogo,
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(
                                  color: AppConstants.posBorderMedium),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            child: Text(
                                _storeLogo != null
                                    ? 'Change logo'
                                    : 'Upload logo',
                                style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppConstants.posTextDark)),
                          ),
                          if (_storeLogo != null)
                            TextButton(
                              onPressed: _handleRemoveLogo,
                              style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap),
                              child: Text('Remove logo',
                                  style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      color: AppConstants.posRed)),
                            ),
                          const SizedBox(height: 2),
                          Text('PNG or JPG · shown at top of every receipt.',
                              style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: AppConstants.posTextLight)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Address & phone
                _label('Store address & phone (optional — printed below logo)'),
                const SizedBox(height: 8),
                ..._addressFields(),

                // Printer identity
                if (_connectionType == 'usb') ...[
                  _label('Detected printer'),
                  const SizedBox(height: 6),
                  _dropdown(
                    value: _printerName.text.isEmpty ? null : _printerName.text,
                    hint: 'Choose a printer…',
                    items: _systemPrinters
                        .map((p) => DropdownMenuItem<String>(
                              value: p.name,
                              child: Text(p.displayName,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(fontSize: 13)),
                            ))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _printerName.text = v ?? ''),
                  ),
                  if (_systemPrinters.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'No printers detected by Windows yet — make sure the USB printer is '
                        'plugged in and its driver is installed.',
                        style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: AppConstants.posTextMedium,
                            height: 1.4),
                      ),
                    ),
                ] else ...[
                  _label('Printer name'),
                  const SizedBox(height: 6),
                  _textField(_printerName, hint: 'e.g. Counter printer'),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label('IP address'),
                            const SizedBox(height: 6),
                            _textField(_ipAddress,
                                hint: '192.168.1.50', mono: true),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label('Port'),
                            const SizedBox(height: 6),
                            _textField(_port,
                                hint: '9100', mono: true, numeric: true),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),

                _label('Paper size'),
                const SizedBox(height: 6),
                AppDropdown<String>(
                  value: _paperSize,
                  hint: 'Paper size',
                  icon: Icons.receipt_long_rounded,
                  items: _paperSizes
                      .map((p) => AppDropdownItem<String>(
                            value: p['value']!,
                            label: p['label']!,
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _paperSize = v),
                ),

                if (_error.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: AppConstants.posRedLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(_error,
                        style: GoogleFonts.inter(
                            fontSize: 12.5, color: AppConstants.posRed)),
                  ),
                ],

                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: widget.onCancel,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                              color: AppConstants.posBorderMedium),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('Cancel',
                            style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppConstants.posTextDark)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _submitting ? null : _handleSubmit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.posGreen,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                            _submitting
                                ? 'Saving…'
                                : _isEdit
                                    ? 'Save changes'
                                    : 'Add printer',
                            style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _addressFields() {
    final fields = <List<dynamic>>[
      ['Address line 1', _addrLine1, 'e.g. 12 Main Street'],
      ['Address line 2', _addrLine2, 'e.g. City Centre'],
      ['Address line 3', _addrLine3, 'e.g. Coimbatore'],
      ['Address line 4', _addrLine4, 'e.g. Tamil Nadu — 641001'],
      ['Phone number', _phoneNumber, 'e.g. +91 98765 43210'],
    ];
    return [
      for (final f in fields) ...[
        _label(f[0] as String),
        const SizedBox(height: 4),
        _textField(f[1] as TextEditingController, hint: f[2] as String),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 6),
    ];
  }

  Widget _label(String text) => Text(text,
      style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppConstants.posTextMedium));

  Widget _textField(TextEditingController ctrl,
          {String? hint, bool mono = false, bool numeric = false}) =>
      TextField(
        controller: ctrl,
        keyboardType: numeric ? TextInputType.number : TextInputType.text,
        inputFormatters:
            numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
        style: mono
            ? GoogleFonts.robotoMono(
                fontSize: 13, color: AppConstants.posTextDark)
            : GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextDark),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle:
              GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextLight),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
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
      );

  Widget _dropdown({
    required String? value,
    required String hint,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        hint: Text(hint,
            style: GoogleFonts.inter(
                fontSize: 13, color: AppConstants.posTextLight)),
        items: items,
        onChanged: onChanged,
        decoration: InputDecoration(
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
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
      );
}
