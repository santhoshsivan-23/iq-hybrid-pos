import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../models/receipt_model.dart';
import '../models/receipt_routing_model.dart';
import '../printing/android_usb_printer.dart';
import '../printing/esc_pos.dart';
import '../printing/lan_printer.dart';
import '../printing/usb_printer.dart';
import 'upload_service.dart';

// ══════════════════════════════════════════════════════
//  PRINTER SERVICE
//
//  Dart port of `electron/ipc/printers.js`. The SQLite `printer_settings`
//  table is replaced by a JSON list in SharedPreferences; every handler keeps
//  the same name, argument order, validation rules and return shape.
// ══════════════════════════════════════════════════════

class PrinterService {
  PrinterService._();
  static final PrinterService instance = PrinterService._();

  static const String _prefsKey = 'printer_settings';
  static const String _prefsNextIdKey = 'printer_settings_next_id';
  static const String _prefsRoutingKey = 'receipt_routing';

  /// Fetches uploaded logos. Overridable for tests; defaults to a plain client.
  http.Client client = http.Client();

  Directory? _logosDir;

  // ── STORE LOGO FILE HELPERS ───────────────────────────────────

  /// Returns the directory used to store store logos, creating it on demand.
  ///
  /// Only the path is cached, never the fact that it exists: app storage can be
  /// cleared underneath a running app, and a cache that skipped the check would
  /// hand back a directory that is gone — so the next logo save would fail with
  /// the same "no such file or directory" it is meant to prevent.
  Future<Directory> getStoreLogosDir() async {
    var dir = _logosDir;
    if (dir == null) {
      final base = await getApplicationSupportDirectory();
      dir = Directory('${base.path}${Platform.pathSeparator}store-logos');
      _logosDir = dir;
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Brings a picked logo into the app's store-logos directory so it can be
  /// reloaded on later launches. Returns the stable filename inside that
  /// directory, or the filename unchanged if the file is already there.
  ///
  /// [src] is whatever [pickLogo] handed back, which is not always a local
  /// path: only Windows drives a native file dialog, and every other platform
  /// — Android included — uploads the image and gets a backend URL. Copying a
  /// URL with `File.copy` is what produced
  /// `PathNotFoundException … path = 'http://…/uploads/product-….png'`, so a
  /// remote source is downloaded rather than copied.
  ///
  /// Falls back to returning the URL itself when the download fails: the logo
  /// still renders (both [readLogoBytes] and the ESC/POS rasteriser fetch
  /// remote logos), it just costs a request each time instead of being local.
  Future<String?> copyLogoToAppDir(String? src) async {
    if (src == null || src.isEmpty) return null;

    // Web has no filesystem to copy into, and readLogoBytes fetches remote
    // logos directly — so the URL is already the storable form there.
    if (kIsWeb) return src;

    final logosDir = await getStoreLogosDir();

    if (_isRemote(src)) {
      final bytes = await _fetchBytes(src);
      if (bytes == null || bytes.isEmpty) return src;
      final name = _newLogoName(Uri.tryParse(src)?.path ?? src);
      final dest = '${logosDir.path}${Platform.pathSeparator}$name';
      await File(dest).writeAsBytes(bytes, flush: true);
      return name;
    }

    // If already in our dir, just return the filename
    final normalisedSrc = File(src).absolute.path;
    if (normalisedSrc.startsWith(logosDir.absolute.path)) {
      return _basename(normalisedSrc);
    }

    final name = _newLogoName(src);
    final dest = '${logosDir.path}${Platform.pathSeparator}$name';
    await File(src).copy(dest);
    return name; // relative filename inside store-logos
  }

  /// Normalises the form's logo value into what gets persisted on the printer.
  ///
  /// The form can hand back four things — null (logo removed), a filename
  /// already inside store-logos (edit with the logo untouched), an absolute
  /// path (Windows file dialog) or a backend URL (every other platform). Only
  /// the last two need bringing local, and running the first two through
  /// [copyLogoToAppDir] is what made `create` throw where `update` did not.
  Future<String?> _resolveLogoForSave(String? storeLogo) async {
    if (storeLogo == null || storeLogo.trim().isEmpty) return null;
    final value = storeLogo.trim();

    if (!kIsWeb && !_isRemote(value) && !_isAbsolute(value)) {
      return value; // already a store-logos filename
    }
    return copyLogoToAppDir(value);
  }

  static String _newLogoName(String source) {
    final ext = _extension(source).isNotEmpty ? _extension(source) : '.png';
    return 'logo-${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  /// GETs [url] and returns its bytes, or null when it cannot be fetched.
  Future<Uint8List?> _fetchBytes(String url) async {
    try {
      final response = await client
          .get(Uri.parse(url), headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Reads the raw bytes of a logo from an absolute path or a store-logos
  /// filename. Equivalent to the JS `fileToDataUri` helper — the bytes feed
  /// both the ESC/POS rasteriser and the on-screen preview.
  Future<Uint8List?> readLogoBytes(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return null;

    // An uploaded logo is stored as the URL the backend serves it from, which
    // is the only form the web build can produce — and the only one it can
    // read back, since there is no local filesystem there.
    if (_isRemote(filePath)) return _fetchBytes(filePath);

    // Web has no filesystem, so a stored path can only be a leftover from a
    // desktop install; reading it would throw rather than return null.
    if (kIsWeb) return null;

    try {
      final resolved = _isAbsolute(filePath)
          ? filePath
          : '${(await getStoreLogosDir()).path}${Platform.pathSeparator}$filePath';
      final file = File(resolved);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  static bool _isRemote(String value) =>
      value.startsWith('http://') || value.startsWith('https://');

  // ── SYSTEM PRINTER DISCOVERY ──────────────────────────────────

  /// `printers:getSystemPrinters` — every USB printer this device can print to.
  ///
  /// Windows answers from the spooler's installed-printer list. Android has no
  /// spooler, so the USB bus is enumerated directly — a printer on the end of
  /// an OTG cable is detected with no driver to install and nothing to set up
  /// first. Any other platform has neither and returns nothing, which shows the
  /// form's "no printers detected" note rather than an empty dropdown.
  Future<List<SystemPrinter>> getSystemPrinters() async {
    if (kIsWeb) return [];

    if (Platform.isAndroid) {
      final devices = await listAndroidUsbPrinters();
      return devices
          .map((d) => SystemPrinter(
                // The vendor:product key is what gets saved, so the printer
                // still resolves after a replug reassigns its device id.
                name: d.deviceKey,
                displayName: d.displayName,
              ))
          .toList();
    }

    if (!Platform.isWindows) return [];
    try {
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          'Get-CimInstance -ClassName Win32_Printer | '
              'Select-Object Name, DriverName | ConvertTo-Json -Compress',
        ],
        runInShell: false,
      );
      if (result.exitCode != 0) return [];

      final out = (result.stdout ?? '').toString().trim();
      if (out.isEmpty) return [];

      final decoded = jsonDecode(out);
      final rows = decoded is List ? decoded : [decoded];
      final printers = <SystemPrinter>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final name = row['Name'] as String?;
        if (name == null || name.isEmpty) continue;
        printers.add(SystemPrinter(name: name, displayName: name));
      }
      return printers;
    } catch (_) {
      return [];
    }
  }

  /// Opens an image picker and returns a reference to the chosen logo, or null
  /// when the user cancelled.
  ///
  /// On Windows the native dialog is used and the absolute path is returned, so
  /// existing installs keep behaving exactly as before. Everywhere else — the
  /// web build in particular — the file is uploaded to the backend and its URL
  /// is returned instead. Both forms are accepted by [readLogoBytes].
  ///
  /// The old implementation opened with `Platform.isWindows`, which throws
  /// UnsupportedError on web rather than returning false, so pressing "Upload
  /// logo" in a browser failed before it did anything.
  Future<String?> pickLogo() async {
    if (kIsWeb || !Platform.isWindows) return _pickAndUploadLogo();

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final scriptPath =
        '${Directory.systemTemp.path}${Platform.pathSeparator}pick-logo-$stamp.ps1';
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = "Select Store Logo"
$dialog.Filter = "Images|*.png;*.jpg;*.jpeg;*.gif;*.webp;*.bmp"
$dialog.Multiselect = $false
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($dialog.FileName)
}
''';

    try {
      await File(scriptPath).writeAsString(script, flush: true);
      final result = await Process.run(
        'powershell.exe',
        ['-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath],
        runInShell: false,
      );
      final picked = (result.stdout ?? '').toString().trim();
      if (picked.isEmpty) return null;
      return picked; // absolute path — will be copied on save
    } catch (_) {
      return null;
    } finally {
      try {
        await File(scriptPath).delete();
      } catch (_) {}
    }
  }

  /// Picks an image and stores it on the backend, returning the served URL.
  ///
  /// Used wherever there is no native file dialog to drive — the browser most
  /// of all, which has no filesystem path to hand back in the first place.
  Future<String?> _pickAndUploadLogo() async {
    final result = await UploadService.instance.pickAndUploadImage();
    if (result.cancelled) return null;
    if (!result.isSuccess) {
      // Surfaced by the caller as "no logo chosen"; the reason is logged so a
      // failed upload is not silently indistinguishable from a cancel.
      debugPrint('Logo upload failed: ${result.error}');
      return null;
    }
    return result.imageUrl;
  }

  // ── PERSISTENCE (replaces the SQLite table) ───────────────────

  Future<List<PrinterSettings>> _readAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => PrinterSettings.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeAll(List<PrinterSettings> printers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(printers.map((p) => p.toJson()).toList()),
    );
  }

  Future<int> _nextId() async {
    final prefs = await SharedPreferences.getInstance();
    final next = (prefs.getInt(_prefsNextIdKey) ?? 0) + 1;
    await prefs.setInt(_prefsNextIdKey, next);
    return next;
  }

  /// `printers:list` — ORDER BY is_default DESC, printer_name.
  Future<List<PrinterSettings>> list() async {
    final printers = await _readAll();
    printers.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.printerName.compareTo(b.printerName);
    });
    return printers;
  }

  Future<PrinterSettings?> getById(int id) async {
    for (final p in await _readAll()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// `printers:getDefaultPrinterInfo` — the default printer, else the first
  /// enabled one, else the first one at all.
  Future<PrinterSettings?> getDefaultPrinterInfo() async {
    final printers = await _readAll();
    if (printers.isEmpty) return null;

    final byName = [...printers]
      ..sort((a, b) => a.printerName.compareTo(b.printerName));

    for (final p in byName) {
      if (p.isDefault) return p;
    }
    for (final p in byName) {
      if (p.isEnabled) return p;
    }
    return byName.first;
  }

  /// `printers:create`
  Future<PrintResult> create({
    String? businessName,
    required String printerName,
    required String connectionType,
    String? usbDeviceKey,
    String? ipAddress,
    int? port,
    String? paperSize,
    String? storeLogo,
    String? addrLine1,
    String? addrLine2,
    String? addrLine3,
    String? addrLine4,
    String? phoneNumber,
  }) async {
    if (printerName.trim().isEmpty) {
      return const PrintResult(
          success: false, error: 'Printer name is required.');
    }
    if (connectionType == 'lan' &&
        ((ipAddress == null || ipAddress.isEmpty) ||
            port == null ||
            port == 0)) {
      return const PrintResult(
          success: false,
          error: 'IP address and port are required for LAN printers.');
    }

    try {
      // Bring the logo into the app data dir and store only the filename.
      final logoFilename = await _resolveLogoForSave(storeLogo);

      final printers = await _readAll();
      printers.add(PrinterSettings(
        id: await _nextId(),
        businessName: businessName ?? '',
        printerName: printerName.trim(),
        connectionType: connectionType,
        usbDeviceKey: connectionType == 'usb' ? usbDeviceKey : null,
        ipAddress: connectionType == 'lan' ? ipAddress : null,
        port: connectionType == 'lan' ? port : null,
        paperSize: paperSize ?? PaperSize.mm80,
        storeLogoPath: logoFilename,
        addrLine1: addrLine1,
        addrLine2: addrLine2,
        addrLine3: addrLine3,
        addrLine4: addrLine4,
        phoneNumber: phoneNumber,
        isDefault: false,
        isEnabled: true,
      ));
      await _writeAll(printers);
      return const PrintResult(success: true);
    } catch (err) {
      return PrintResult(success: false, error: err.toString());
    }
  }

  /// `printers:update`
  Future<PrintResult> update({
    required int id,
    String? businessName,
    required String printerName,
    required String connectionType,
    String? usbDeviceKey,
    String? ipAddress,
    int? port,
    String? paperSize,
    String? storeLogo,
    String? addrLine1,
    String? addrLine2,
    String? addrLine3,
    String? addrLine4,
    String? phoneNumber,
  }) async {
    if (printerName.trim().isEmpty) {
      return const PrintResult(
          success: false, error: 'Printer name is required.');
    }
    if (connectionType == 'lan' &&
        ((ipAddress == null || ipAddress.isEmpty) ||
            port == null ||
            port == 0)) {
      return const PrintResult(
          success: false,
          error: 'IP address and port are required for LAN printers.');
    }

    // Same four shapes as on create — null, a store-logos filename, an
    // absolute path or a backend URL. Reported rather than thrown: an
    // unreadable image must not take the rest of the edit down with it.
    final String? logoFilename;
    try {
      logoFilename = await _resolveLogoForSave(storeLogo);
    } catch (err) {
      return PrintResult(
          success: false, error: 'Could not save the logo: ${_message(err)}');
    }

    final printers = await _readAll();
    final idx = printers.indexWhere((p) => p.id == id);
    if (idx < 0) {
      return const PrintResult(success: false, error: 'Printer not found.');
    }

    // Rebuilt rather than copied: every nullable column must be able to go
    // back to null (switching LAN → USB, removing a logo, clearing an
    // address line), which `copyWith`'s null-coalescing cannot express.
    printers[idx] = PrinterSettings(
      id: printers[idx].id,
      businessName: businessName ?? '',
      printerName: printerName.trim(),
      connectionType: connectionType,
      usbDeviceKey: connectionType == 'usb' ? usbDeviceKey : null,
      ipAddress: connectionType == 'lan' ? ipAddress : null,
      port: connectionType == 'lan' ? port : null,
      paperSize: paperSize ?? PaperSize.mm80,
      storeLogoPath: logoFilename,
      addrLine1: addrLine1,
      addrLine2: addrLine2,
      addrLine3: addrLine3,
      addrLine4: addrLine4,
      phoneNumber: phoneNumber,
      isDefault: printers[idx].isDefault,
      isEnabled: printers[idx].isEnabled,
      // Preserved rather than reset: the kitchen toggle lives on the printer
      // list, not in this form, so an edit here must not silently undo it.
      printKitchenTicket: printers[idx].printKitchenTicket,
    );
    await _writeAll(printers);
    return const PrintResult(success: true);
  }

  /// `printers:delete`
  Future<PrintResult> delete(int id) async {
    final printers = await _readAll();
    printers.removeWhere((p) => p.id == id);
    await _writeAll(printers);
    return const PrintResult(success: true);
  }

  /// `printers:setDefault` — clears every other default and enables the target.
  Future<PrintResult> setDefault(int id) async {
    final printers = await _readAll();
    for (var i = 0; i < printers.length; i++) {
      if (printers[i].id == id) {
        printers[i] = printers[i].copyWith(isDefault: true, isEnabled: true);
      } else {
        printers[i] = printers[i].copyWith(isDefault: false);
      }
    }
    await _writeAll(printers);
    return const PrintResult(success: true);
  }

  /// `printers:toggleEnabled` — disabling a printer also clears its default.
  Future<PrintResult> toggleEnabled(int id, bool isEnabled) async {
    final printers = await _readAll();
    for (var i = 0; i < printers.length; i++) {
      if (printers[i].id != id) continue;
      printers[i] = printers[i].copyWith(
        isEnabled: isEnabled,
        isDefault: isEnabled ? printers[i].isDefault : false,
      );
    }
    await _writeAll(printers);
    return const PrintResult(success: true);
  }

  // ── RECEIPT ROUTING ───────────────────────────────────────────
  //
  // Which printer prints which document, and whether it prints at all. Two
  // independent roles: the customer receipt and the kitchen ticket. Every
  // combination is reachable, both off included — folding them into one switch
  // is what made turning off receipt paper also silence the kitchen.

  /// Where each document currently goes.
  ///
  /// The first read on an installation that predates routing derives an answer
  /// from the printers already configured and saves it, so an upgrade keeps
  /// printing what it was printing without anyone opening the screen.
  Future<ReceiptRouting> getRouting() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsRoutingKey);

    if (raw != null && raw.isNotEmpty) {
      try {
        return ReceiptRouting.fromJson(
            jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        // Corrupt storage falls through to the migration below rather than to
        // "nothing prints", which is the one outcome nobody would diagnose.
      }
    }

    final migrated = await _routingFromExistingPrinters();
    await saveRouting(migrated);
    return migrated;
  }

  /// Reads the old per-printer flags as a routing table.
  ///
  /// `is_default` (falling back to the first enabled printer) is where receipts
  /// used to go, and `print_kitchen_ticket` is where tickets used to go. Both
  /// roles come up enabled: a site that was printing before an upgrade must not
  /// go quiet because of one.
  Future<ReceiptRouting> _routingFromExistingPrinters() async {
    final printers = await _readAll();
    if (printers.isEmpty) return const ReceiptRouting();

    final byName = [...printers]
      ..sort((a, b) => a.printerName.compareTo(b.printerName));

    PrinterSettings? receiptPrinter;
    for (final p in byName) {
      if (p.isDefault && p.isEnabled) {
        receiptPrinter = p;
        break;
      }
    }
    receiptPrinter ??= byName.where((p) => p.isEnabled).firstOrNull;

    final kitchenPrinter = byName
            .where((p) => p.isEnabled && p.printKitchenTicket)
            .firstOrNull ??
        receiptPrinter;

    return ReceiptRouting(
      orderReceiptEnabled: true,
      orderReceiptPrinterId: receiptPrinter?.id,
      kitchenReceiptEnabled: true,
      kitchenReceiptPrinterId: kitchenPrinter?.id,
    );
  }

  Future<void> saveRouting(ReceiptRouting routing) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsRoutingKey, jsonEncode(routing.toJson()));
  }

  /// Turns one role on or off, leaving the other exactly as it was.
  Future<PrintResult> setRoleEnabled(ReceiptRole role, bool enabled) async {
    final routing = await getRouting();
    await saveRouting(routing.withRole(role, enabled: enabled));
    return const PrintResult(success: true);
  }

  /// Assigns a printer to a role. A null [printerId] clears the assignment,
  /// which leaves the role on but with nothing to print to.
  Future<PrintResult> setRolePrinter(ReceiptRole role, int? printerId) async {
    final routing = await getRouting();
    await saveRouting(routing.withRole(
      role,
      printerId: printerId,
      clearPrinter: printerId == null,
    ));
    return const PrintResult(success: true);
  }

  /// The printer a role would print to right now, or null when it would print
  /// nothing.
  ///
  /// Null covers four situations that are all "do not print", and the caller
  /// does not need to tell them apart: the role is switched off, no printer is
  /// assigned, the assigned printer has been deleted, or it is switched off as
  /// a device. [describeRole] is what spells the difference out for a person.
  Future<PrinterSettings?> printerForRole(ReceiptRole role) async {
    final routing = await getRouting();
    if (!routing.enabledFor(role)) return null;

    final id = routing.printerIdFor(role);
    if (id == null) return null;

    final printer = await getById(id);
    if (printer == null || !printer.isEnabled) return null;
    return printer;
  }

  /// Whether [role] will actually put paper out.
  Future<bool> isRoleActive(ReceiptRole role) async =>
      (await printerForRole(role)) != null;

  /// Why a role is or is not printing, phrased for the person configuring it.
  Future<String> describeRole(ReceiptRole role) async {
    final routing = await getRouting();
    if (!routing.enabledFor(role)) return 'Off — nothing will print.';

    final id = routing.printerIdFor(role);
    if (id == null) return 'On, but no printer is selected.';

    final printer = await getById(id);
    if (printer == null) {
      return 'On, but the selected printer no longer exists.';
    }
    if (!printer.isEnabled) {
      return 'On, but ${printer.printerName} is inactive.';
    }
    return 'Printing to ${printer.printerName}.';
  }

  /// True when at least one enabled printer will take a kitchen ticket.
  ///
  /// Now a question about the kitchen role rather than about any printer's own
  /// flag. Kept under its old name because every caller asks it for the same
  /// reason: stay quiet rather than promise paper that will not appear.
  Future<bool> hasKitchenPrinter() => isRoleActive(ReceiptRole.kitchenReceipt);

  // ── PRINTING ──────────────────────────────────────────────────

  /// Routes one receipt to one printer, LAN over raw TCP or USB via the
  /// Windows spooler — same branch as the JS `sendReceiptToPrinter`.
  Future<void> sendReceiptToPrinter(
    PrinterSettings printer,
    ReceiptData receiptData,
  ) async {
    final payload = receiptData.copyWith(paperSize: printer.paperSize);

    if (printer.connectionType == 'lan') {
      final buffer = await buildReceiptBuffer(payload);
      await sendToLanPrinter(printer.ipAddress, printer.port, buffer);
    } else {
      await printViaUsb(
        // The name is what the operator reads; the key is what the platform
        // answers to. They are the same string on Windows and on anything
        // saved before the two were split, hence the fallback.
        deviceName: printer.usbDeviceKey ?? printer.printerName,
        receipt: payload,
      );
    }
  }

  /// `printers:testPrint` — prints a fixed sample to one printer.
  ///
  /// [document] chooses which sample. Testing a kitchen printer with a customer
  /// receipt proves the cable and nothing else: the two layouts differ in
  /// character size and column widths, and a pass printer that mangles the
  /// double-width dish lines would pass a receipt test cleanly.
  Future<PrintResult> testPrint(
    int id, {
    PrintDocument document = PrintDocument.receipt,
  }) async {
    final printer = await getById(id);
    if (printer == null) {
      return const PrintResult(success: false, error: 'Printer not found.');
    }

    final isKitchen = document == PrintDocument.kitchenTicket;

    final logoBytes = await readLogoBytes(printer.storeLogoPath);
    final sampleReceipt = ReceiptData(
      businessName: printer.businessName.isEmpty
          ? 'Test print'
          : printer.businessName,
      logoBytes: logoBytes,
      addrLine1: printer.addrLine1,
      addrLine2: printer.addrLine2,
      addrLine3: printer.addrLine3,
      addrLine4: printer.addrLine4,
      phoneNumber: printer.phoneNumber,
      order: ReceiptOrder(
        orderNumber: 'TEST-0001',
        status: 'test print',
        subtotal: isKitchen ? null : 100,
        discount: 0,
        total: 100,
        orderType: isKitchen ? 'DineIn' : null,
        tableName: isKitchen ? 'Test table' : null,
      ),
      // A kitchen sample exercises both sections, so the test proves the whole
      // amendment layout rather than only the half a first ticket uses.
      items: const [
        ReceiptItem(
          cartItemId: 0,
          quantity: 1,
          name: 'Sample item',
          lineTotal: 100,
        ),
      ],
      voidedItems: isKitchen
          ? const [
              ReceiptItem(
                cartItemId: 1,
                quantity: 2,
                name: 'Sample voided item',
                lineTotal: 0,
              ),
            ]
          : const [],
      kitchenAmendment: isKitchen,
      document: document,
      paperSize: printer.paperSize,
    );

    try {
      await sendReceiptToPrinter(printer, sampleReceipt);
      return const PrintResult(success: true);
    } catch (err) {
      return PrintResult(
          success: false, error: 'Test print failed: ${_message(err)}');
    }
  }

  /// `printers:printReceipt` — sends a job to the printer its document is
  /// routed to.
  ///
  /// Dispatches on [ReceiptData.document], so a caller that only knows it is
  /// holding a receipt or a ticket never has to know where either one goes.
  /// Both roles are configured independently; either can be off without
  /// affecting the other.
  Future<PrintResult> printReceipt(ReceiptData receiptData) {
    return receiptData.document == PrintDocument.kitchenTicket
        ? printKitchenReceipt(receiptData)
        : printOrderReceipt(receiptData);
  }

  /// The customer's copy, to whichever printer the Order Receipt role names.
  Future<PrintResult> printOrderReceipt(ReceiptData receiptData) {
    return _printForRole(
      ReceiptRole.orderReceipt,
      receiptData.copyWith(document: PrintDocument.receipt),
    );
  }

  /// The kitchen's copy, to whichever printer the Kitchen Receipt role names.
  Future<PrintResult> printKitchenReceipt(ReceiptData receiptData) {
    return _printForRole(
      ReceiptRole.kitchenReceipt,
      receiptData.copyWith(document: PrintDocument.kitchenTicket),
    );
  }

  /// One document, one printer, one attempt.
  ///
  /// A role that is switched off or has no usable printer returns a failure
  /// carrying the reason rather than throwing — the callers are order flows,
  /// and none of them should abort a sale because paper did not come out.
  Future<PrintResult> _printForRole(
    ReceiptRole role,
    ReceiptData receiptData,
  ) async {
    final printer = await printerForRole(role);
    if (printer == null) {
      return PrintResult(success: false, error: await describeRole(role));
    }

    try {
      // Built explicitly (not via copyWith) because the printer's own branding
      // must replace these fields even when it defines none — the same
      // unconditional override the JS spread performs.
      final logoBytes = await readLogoBytes(printer.storeLogoPath);
      final payload = ReceiptData(
        businessName: receiptData.businessName,
        logoBytes: logoBytes,
        addrLine1: printer.addrLine1,
        addrLine2: printer.addrLine2,
        addrLine3: printer.addrLine3,
        addrLine4: printer.addrLine4,
        phoneNumber: printer.phoneNumber,
        order: receiptData.order,
        items: receiptData.items,
        paperSize: receiptData.paperSize,
        document: receiptData.document,
        voidedItems: receiptData.voidedItems,
        kitchenAmendment: receiptData.kitchenAmendment,
      );
      await sendReceiptToPrinter(printer, payload);
      return PrintResult(success: true, printerName: printer.printerName);
    } catch (err) {
      return PrintResult(
        success: false,
        error: 'Printing failed on ${printer.printerName}: ${_message(err)}',
      );
    }
  }

  /// Test print for a role rather than for a printer.
  ///
  /// The question being asked from the routing screen is "will an order receipt
  /// come out of the right machine", and answering it through the role is what
  /// makes the test cover the routing as well as the cable. A role that is off
  /// says so instead of quietly printing anyway.
  Future<PrintResult> testPrintRole(ReceiptRole role) async {
    final printer = await printerForRole(role);
    if (printer == null) {
      return PrintResult(success: false, error: await describeRole(role));
    }
    return testPrint(
      printer.id,
      document: role == ReceiptRole.kitchenReceipt
          ? PrintDocument.kitchenTicket
          : PrintDocument.receipt,
    );
  }

  // ── SMALL PATH HELPERS (avoids a `path` package dependency) ───

  static String _message(Object err) {
    final text = err.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  static bool _isAbsolute(String p) {
    if (p.startsWith('/') || p.startsWith('\\')) return true;
    return p.length >= 3 &&
        p.substring(1, 3).replaceAll('/', '\\') == ':\\' &&
        RegExp(r'^[A-Za-z]$').hasMatch(p[0]);
  }

  static String _basename(String p) {
    final idx = p.lastIndexOf(RegExp(r'[\\/]'));
    return idx < 0 ? p : p.substring(idx + 1);
  }

  static String _extension(String p) {
    final base = _basename(p);
    final idx = base.lastIndexOf('.');
    return idx <= 0 ? '' : base.substring(idx);
  }
}
