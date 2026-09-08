import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../models/receipt_model.dart' show PrintDocument;
import '../models/receipt_routing_model.dart';
import '../printing/android_usb_printer.dart';
import '../printing/esc_pos.dart';
import '../services/auth_service.dart';
import '../services/printer_service.dart';
import '../widgets/app_dropdown.dart';

/// Whether this build drives USB printers off the device's own USB bus.
///
/// True only on Android, where there is no print spooler to enumerate: the app
/// watches the bus itself, so the Printers screen has hot-plug behaviour and
/// permission prompts that the Windows build has no equivalent of.
bool get _usesDirectUsb => !kIsWeb && Platform.isAndroid;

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

  /// USB printers currently on the bus, on platforms the app enumerates
  /// itself. Shown as a live strip so a printer that has just been plugged in
  /// is visibly detected before anyone opens the form.
  List<SystemPrinter> _detectedUsb = [];
  StreamSubscription<String>? _usbWatch;

  @override
  void initState() {
    super.initState();
    _loadPrinters();
    _loadBusinessName();

    if (_usesDirectUsb) {
      _loadDetectedUsb();
      _usbWatch = androidUsbHotplug().listen((_) => _loadDetectedUsb());
    }
  }

  @override
  void dispose() {
    _usbWatch?.cancel();
    super.dispose();
  }

  Future<void> _loadDetectedUsb() async {
    final detected = await PrinterService.instance.getSystemPrinters();
    if (!mounted) return;
    setState(() => _detectedUsb = detected);
  }

  /// Flips one receipt type on one printer.
  ///
  /// Scoped to the printer that owns the switch, so a site with ten of them
  /// has ten independent pairs — this is the whole point of the setting.
  Future<void> _handleToggleRole(
    int printerId,
    ReceiptRole role,
    bool enabled,
  ) async {
    await PrinterService.instance.setPrinterRole(printerId, role, enabled);
    await _loadPrinters();
  }

  /// Test print keyed by role rather than by printer id.
  ///
  /// Negative keys so the two never collide with a printer's own row status —
  /// the routing card and the list below it can both be mid-test at once.
  Future<void> _handleTestRole(ReceiptRole role) async {
    final key = _roleStatusKey(role);
    setState(() => _testStatus[key] = 'testing');
    final result = await PrinterService.instance.testPrintRole(role);
    if (!mounted) return;
    setState(() => _testStatus[key] = result.success ? 'ok' : result.error);
    Future.delayed(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _testStatus[key] = null);
    });
  }

  static int _roleStatusKey(ReceiptRole role) =>
      role == ReceiptRole.orderReceipt ? -1 : -2;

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

  Future<void> _handleTestPrint(
    int id, {
    PrintDocument document = PrintDocument.receipt,
  }) async {
    setState(() => _testStatus[id] = 'testing');
    final result =
        await PrinterService.instance.testPrint(id, document: document);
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
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Container(
      color: AppConstants.posBackground,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 14 : 24,
          vertical: isMobile ? 14 : 24,
        ),
        child: isMobile
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildListColumn(),
                  const SizedBox(height: 20),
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
              )
            : Row(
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
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isMobile)
          Column(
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
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppConstants.posTextDark)),
                        Text('Manage active hardware.',
                            style: GoogleFonts.inter(
                                fontSize: 12, color: AppConstants.posTextMedium)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () => setState(() => _editingPrinter = null),
                icon: const Icon(Icons.add_rounded, size: 18),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                label: Text('Add printer',
                    style: GoogleFonts.inter(
                        fontSize: 13, fontWeight: FontWeight.w700)),
              ),
            ],
          )
        else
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

        if (!_loading) ...[
          _buildCoverageCard(),
          const SizedBox(height: 14),
        ],

        if (_usesDirectUsb && _detectedUsb.isNotEmpty) ...[
          _buildDetectedUsbCard(),
          const SizedBox(height: 14),
        ],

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
              _usesDirectUsb
                  ? 'No printers set up yet. Add a USB printer (auto-detected once it is '
                      'connected to this device) or a LAN printer (manual IP + port) to '
                      'start printing receipts automatically.'
                  : 'No printers set up yet. Add a USB printer (auto-detected from Windows) or a '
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

  // ── RECEIPT COVERAGE ────────────────────────────────────────
  //
  // Where each document is going, across every printer at once.
  //
  // The switches themselves live on the printer rows below, which is the right
  // place to change one machine and the wrong place to answer "will receipts
  // print at all?" while looking at a list of six. This card answers that, and
  // is the only thing on the screen that can notice a document nobody is
  // printing — the state a till discovers at the worst possible moment.

  Widget _buildCoverageCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.posBorder),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(Icons.receipt_long_rounded,
                    size: 18, color: AppConstants.posGreen),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Receipt coverage',
                        style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark)),
                    Text(
                      'Each printer below carries its own pair of switches. Any '
                      'number of printers can take a document, or none.',
                      style: GoogleFonts.inter(
                          fontSize: 12, color: AppConstants.posTextMedium),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final role in ReceiptRole.values) ...[
            if (role != ReceiptRole.values.first) const SizedBox(height: 8),
            _buildCoverageRow(role),
          ],
        ],
      ),
    );
  }

  Widget _buildCoverageRow(ReceiptRole role) {
    // Only printers that are switched on as devices count. A machine nobody
    // has turned on prints exactly as much as one with the toggle off, and
    // counting it here would let the card report coverage that does not exist.
    final active =
        _printers.where((p) => p.printsNow(role)).toList();
    final configuredButOff =
        _printers.where((p) => p.prints(role) && !p.isEnabled).toList();

    final status = _testStatus[_roleStatusKey(role)];

    final String detail;
    final Color tint;
    if (active.isNotEmpty) {
      detail = active.map((p) => p.printerName).join(', ');
      tint = AppConstants.posGreen;
    } else if (configuredButOff.isNotEmpty) {
      detail =
          'Nothing — ${configuredButOff.map((p) => p.printerName).join(', ')} '
          '${configuredButOff.length == 1 ? 'is' : 'are'} inactive.';
      tint = AppConstants.posRed;
    } else {
      detail = 'Nothing — no printer is set to print this.';
      tint = AppConstants.posRed;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            active.isNotEmpty
                ? Icons.check_circle_rounded
                : Icons.error_outline_rounded,
            size: 17,
            color: tint,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('${role.label}  →  ',
                        style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark)),
                    Expanded(
                      child: Text(detail,
                          style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tint)),
                    ),
                  ],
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
          // Offered only when it would do something. A test button on a
          // document nothing is printing would fail every time and teach
          // nothing.
          if (active.isNotEmpty) ...[
            const SizedBox(width: 8),
            _smallButton('Test', () => _handleTestRole(role)),
          ],
        ],
      ),
    );
  }

  /// One printer, laid out over two lines.
  ///
  /// Line one is identity only — name, connection type, address, paper width —
  /// so the "which printer is this?" question is answered by a single glance
  /// along one row. Every control lives on line two, below it: crowding the
  /// toggles and four buttons onto the identity line pushed the IP address into
  /// an ellipsis on narrower terminals, which is the one thing an operator
  /// actually needs to read when a LAN printer stops answering.
  Widget _buildPrinterRow(PrinterSettings printer) {
    final status = _testStatus[printer.id];
    final isLan = printer.connectionType == 'lan';
    final isMobile = MediaQuery.of(context).size.width < 600;
    final leftIndent = isMobile ? 0.0 : 52.0;

    return Opacity(
      opacity: printer.isEnabled ? 1 : 0.65,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── LINE 1 — printer name · LAN · IP address · MM ──
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(printer.printerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posTextDark)),
                        _chip(printer.connectionType.toUpperCase(),
                            AppConstants.posGreenLight, AppConstants.posGreen),
                        Text(
                          isLan
                              ? '${printer.ipAddress}:${printer.port}'
                              // On Android the USB address is the printer's
                              // identity on the bus; on Windows it is the
                              // spooler entry, which the name already shows.
                              : (_usesDirectUsb
                                  ? (printer.usbDeviceKey ?? 'USB')
                                  : 'USB / OS-installed'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.robotoMono(
                              fontSize: 11.5,
                              color: AppConstants.posTextMedium),
                        ),
                        _chip(
                            printer.paperSize == PaperSize.mm58
                                ? '58MM'
                                : '80MM',
                            const Color(0xFFF1F5F9),
                            AppConstants.posTextMedium),
                        if (printer.isDefault)
                          _chip('DEFAULT', const Color(0xFFECFDF5),
                              const Color(0xFF10B981)),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            if (status != null)
              Padding(
                padding: EdgeInsets.only(left: leftIndent, top: 6),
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

            // ── LINE 2 — this printer's three switches ──
            //
            // Three deliberately separate questions. ACTIVE is whether the
            // machine is in service at all; the other two are what it prints
            // while it is. Folding them together is what made switching a
            // printer off for the night also silence the kitchen.
            Padding(
              padding: EdgeInsets.only(left: leftIndent, top: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 8,
                children: [
                  _rowSwitch(
                    value: printer.isEnabled,
                    onChanged: (v) => _handleToggleEnabled(printer.id, v),
                    onLabel: 'ACTIVE',
                    offLabel: 'INACTIVE',
                    onColor: AppConstants.posGreen,
                  ),
                  for (final role in ReceiptRole.values)
                    _rowSwitch(
                      value: printer.prints(role),
                      // Left live on an inactive printer on purpose: a manager
                      // setting a machine up before plugging it in should not
                      // have to switch it on first, and the summary line below
                      // already says nothing will print meanwhile.
                      onChanged: (v) =>
                          _handleToggleRole(printer.id, role, v),
                      onLabel: role == ReceiptRole.orderReceipt
                          ? 'ORDER ON'
                          : 'KITCHEN ON',
                      offLabel: role == ReceiptRole.orderReceipt
                          ? 'ORDER OFF'
                          : 'KITCHEN OFF',
                      onColor: role == ReceiptRole.orderReceipt
                          ? AppConstants.posGreen
                          : const Color(0xFFF59E0B),
                    ),
                ],
              ),
            ),

            // ── LINE 3 — what this printer will actually produce ──
            Padding(
              padding: EdgeInsets.only(left: leftIndent, top: 6),
              child: _printerSummary(printer),
            ),

            // ── LINE 4 — actions ──
            Padding(
              padding: EdgeInsets.only(left: leftIndent, top: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 8,
                children: [
                  if (!printer.isDefault)
                    _smallButton(
                        'Make default', () => _handleSetDefault(printer.id)),
                  _smallButton('Test print', () => _handleTestPrint(printer.id)),
                  // Offered only where it proves something: the kitchen layout
                  // uses different column widths and double-width dish lines,
                  // so a receipt test on a pass printer proves the cable and
                  // nothing else.
                  if (printer.kitchenReceiptEnabled)
                    _smallButton(
                        'Test kitchen',
                        () => _handleTestPrint(printer.id,
                            document: PrintDocument.kitchenTicket)),
                  _smallButton(
                      'Edit', () => setState(() => _editingPrinter = printer)),
                  _smallButton('Delete', () => _handleDelete(printer.id),
                      danger: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What this printer will actually produce, in one line.
  ///
  /// Says the outcome rather than repeating the switches directly above it.
  /// The two cases worth spelling out are the ones the switches alone cannot
  /// show: a printer configured for both documents but switched off as a
  /// device, and a printer that is on but set to print neither. Both are
  /// legitimate, and both are silent — this is where they stop being silent.
  Widget _printerSummary(PrinterSettings printer) {
    final roles = ReceiptRole.values.where(printer.prints).toList();

    final String text;
    final Color tint;
    if (!printer.isEnabled) {
      text = 'Inactive — nothing prints on this machine.';
      tint = AppConstants.posTextLight;
    } else if (roles.isEmpty) {
      text = 'Set up, but printing nothing.';
      tint = AppConstants.posTextLight;
    } else {
      text = 'Prints: ${roles.map((r) => r.label).join(' · ')}';
      tint = AppConstants.posGreen;
    }

    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: tint,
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

  /// Live strip of USB printers on the bus right now.
  ///
  /// The form's dropdown already lists these, but only once it is open on the
  /// USB tab — an operator who has just plugged a printer in wants to see the
  /// app notice it without having to go looking. Each one says whether it is
  /// already set up, so the strip answers "is it detected?" and "do I need to
  /// add it?" in one glance.
  Widget _buildDetectedUsbCard() {
    // Matched on the platform address, not the display name: two printers of
    // the same model report the same product string.
    final configured = _printers
        .where((p) => p.connectionType == 'usb')
        .map((p) => (p.usbDeviceKey ?? p.printerName).toLowerCase())
        .toSet();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppConstants.posGreenLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.posGreenBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.usb_rounded,
                  size: 17, color: AppConstants.posGreenDark),
              const SizedBox(width: 8),
              Text(
                  'Detected on USB (${_detectedUsb.length})',
                  style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posGreenDark)),
            ],
          ),
          const SizedBox(height: 8),
          for (final device in _detectedUsb)
            Padding(
              padding: const EdgeInsets.only(left: 25, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(device.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: AppConstants.posTextDark)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                      configured.contains(device.name.toLowerCase())
                          ? 'Added'
                          : 'Not added yet',
                      style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: configured.contains(device.name.toLowerCase())
                              ? AppConstants.posGreenDark
                              : AppConstants.posTextMedium)),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 25, top: 4),
            child: Text(
                'Use Add printer → USB to set one up. Detection refreshes on its own '
                'when a printer is plugged in or removed.',
                style: GoogleFonts.inter(
                    fontSize: 11, color: AppConstants.posTextMedium, height: 1.4)),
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

  /// Platform address of the selected USB printer — the spooler name on
  /// Windows, `usb:<vendor>:<product>` on Android. Held apart from
  /// [_printerName] so the list can show something a person would recognise.
  String? _usbDeviceKey;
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

  /// Re-enumerates the bus whenever a cable moves, on platforms that have one
  /// to watch. Without it a printer plugged in after this panel opened would
  /// stay invisible until the screen was left and reopened.
  StreamSubscription<String>? _usbWatch;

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
    // Printers saved before the split addressed the device by its name.
    _usbDeviceKey = p?.usbDeviceKey ?? (p?.connectionType == 'usb' ? p?.printerName : null);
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

    if (_usesDirectUsb) {
      _usbWatch = androidUsbHotplug().listen((_) => _loadSystemPrinters());
    }
  }

  @override
  void dispose() {
    _usbWatch?.cancel();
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

  /// The dropdown's options, keyed by platform address: every detected printer,
  /// plus the one already saved here when it is not currently among them.
  ///
  /// That last entry is not cosmetic — a DropdownButtonFormField whose value is
  /// absent from its items asserts, and a saved USB printer disappears from the
  /// bus every time it is unplugged. Editing its address lines while the cable
  /// is out has to keep working.
  List<DropdownMenuItem<String>> _detectedPrinterItems() {
    final items = _systemPrinters
        .map((p) => DropdownMenuItem<String>(
              value: p.name,
              child: Text(p.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 13)),
            ))
        .toList();

    final saved = _usbDeviceKey;
    if (saved != null &&
        saved.isNotEmpty &&
        !_systemPrinters.any((p) => p.name == saved)) {
      final label =
          _printerName.text.isEmpty ? saved : _printerName.text;
      items.add(DropdownMenuItem<String>(
        value: saved,
        child: Text('$label — not connected',
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
                fontSize: 13, color: AppConstants.posTextMedium)),
      ));
    }
    return items;
  }

  /// Records the chosen printer and, where the app drives USB itself, secures
  /// access to it now.
  ///
  /// The permission prompt is deliberately pulled forward to this screen: asked
  /// lazily it would surface on the first Complete of the day, putting an
  /// Android system dialog between the cashier and the customer's receipt.
  Future<void> _handlePickSystemPrinter(String? value) async {
    String? detectedName;
    for (final p in _systemPrinters) {
      if (p.name == value) {
        detectedName = p.displayName;
        break;
      }
    }

    setState(() {
      _usbDeviceKey = value;
      // Falls back to the key when the device is not on the bus, so the
      // "not connected" option can be re-selected without blanking the name.
      _printerName.text = detectedName ?? value ?? '';
    });

    if (value == null || value.isEmpty || !_usesDirectUsb) return;

    final granted = await requestAndroidUsbPermission(value);
    if (!mounted || granted) return;
    setState(() => _error =
        'USB access was not granted for that printer, so it cannot be printed '
        'to. Reconnect it and allow access when Android asks.');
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
            usbDeviceKey: _connectionType == 'usb' ? _usbDeviceKey : null,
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
            usbDeviceKey: _connectionType == 'usb' ? _usbDeviceKey : null,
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
                                _usbDeviceKey = null;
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
                    value: (_usbDeviceKey?.isEmpty ?? true) ? null : _usbDeviceKey,
                    hint: 'Choose a printer…',
                    items: _detectedPrinterItems(),
                    onChanged: _handlePickSystemPrinter,
                  ),
                  if (_systemPrinters.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _usesDirectUsb
                            ? 'No USB printer detected yet — connect the printer to this device '
                                '(an OTG adapter is needed on most phones and tablets) and it '
                                'appears here on its own. Allow USB access when Android asks.'
                            : 'No printers detected by Windows yet — make sure the USB printer is '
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
