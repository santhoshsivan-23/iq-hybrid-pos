import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../models/printer_settings_model.dart';
import '../models/receipt_model.dart';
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

  Directory? _logosDir;

  // ── STORE LOGO FILE HELPERS ───────────────────────────────────

  /// Returns the directory used to store store logos, creating it on demand.
  Future<Directory> getStoreLogosDir() async {
    if (_logosDir != null) return _logosDir!;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}store-logos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _logosDir = dir;
    return dir;
  }

  /// Copies a source image file into the app's store-logos directory so it can
  /// be reloaded on later launches. Returns the new stable filename, or the
  /// original filename unchanged if the file is already inside the logos dir.
  Future<String?> copyLogoToAppDir(String? srcPath) async {
    if (srcPath == null || srcPath.isEmpty) return null;
    final logosDir = await getStoreLogosDir();

    // If already in our dir, just return the filename
    final normalisedSrc = File(srcPath).absolute.path;
    if (normalisedSrc.startsWith(logosDir.absolute.path)) {
      return _basename(normalisedSrc);
    }

    final ext = _extension(srcPath).isNotEmpty ? _extension(srcPath) : '.png';
    final name = 'logo-${DateTime.now().millisecondsSinceEpoch}$ext';
    final dest = '${logosDir.path}${Platform.pathSeparator}$name';
    await File(srcPath).copy(dest);
    return name; // relative filename inside store-logos
  }

  /// Reads the raw bytes of a logo from an absolute path or a store-logos
  /// filename. Equivalent to the JS `fileToDataUri` helper — the bytes feed
  /// both the ESC/POS rasteriser and the on-screen preview.
  Future<Uint8List?> readLogoBytes(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return null;

    // An uploaded logo is stored as the URL the backend serves it from, which
    // is the only form the web build can produce — and the only one it can
    // read back, since there is no local filesystem there.
    if (_isRemote(filePath)) {
      try {
        final response = await http
            .get(Uri.parse(filePath), headers: AppConstants.apiHeaders)
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) return null;
        return response.bodyBytes;
      } catch (_) {
        return null;
      }
    }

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

  /// `printers:getSystemPrinters` — enumerates OS-installed printers.
  Future<List<SystemPrinter>> getSystemPrinters() async {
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
      // Copy logo into app data dir and store only the filename
      final logoFilename =
          storeLogo != null ? await copyLogoToAppDir(storeLogo) : null;

      final printers = await _readAll();
      printers.add(PrinterSettings(
        id: await _nextId(),
        businessName: businessName ?? '',
        printerName: printerName.trim(),
        connectionType: connectionType,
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

    // storeLogo coming from the form could be:
    //   - null       → user removed the logo
    //   - a filename → unchanged (already in app dir)
    //   - an abs path→ newly picked file, copy it
    String? logoFilename;
    if (storeLogo == null || storeLogo.isEmpty) {
      logoFilename = null;
    } else if (_isAbsolute(storeLogo)) {
      logoFilename = await copyLogoToAppDir(storeLogo);
    } else {
      logoFilename = storeLogo;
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

  /// Whether this printer takes kitchen tickets.
  ///
  /// Left alone when the printer is disabled — the two are independent, and a
  /// printer switched off for the night must come back with its ticket role
  /// intact rather than silently reset.
  Future<PrintResult> toggleKitchenTicket(int id, bool enabled) async {
    final printers = await _readAll();
    for (var i = 0; i < printers.length; i++) {
      if (printers[i].id != id) continue;
      printers[i] = printers[i].copyWith(printKitchenTicket: enabled);
    }
    await _writeAll(printers);
    return const PrintResult(success: true);
  }

  /// True when at least one enabled printer will take a kitchen ticket.
  ///
  /// Read before offering to print one, so the UI can stay quiet on a site that
  /// has deliberately turned kitchen printing off everywhere.
  Future<bool> hasKitchenPrinter() async {
    final printers = await _readAll();
    return printers.any((p) => p.isEnabled && p.printKitchenTicket);
  }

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
        deviceName: printer.printerName,
        receipt: payload,
      );
    }
  }

  /// `printers:testPrint` — prints the fixed sample receipt to one printer.
  Future<PrintResult> testPrint(int id) async {
    final printer = await getById(id);
    if (printer == null) {
      return const PrintResult(success: false, error: 'Printer not found.');
    }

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
      order: const ReceiptOrder(
        orderNumber: 'TEST-0001',
        status: 'test print',
        subtotal: 100,
        discount: 0,
        total: 100,
      ),
      items: const [
        ReceiptItem(
          cartItemId: 0,
          quantity: 1,
          name: 'Sample item',
          lineTotal: 100,
        ),
      ],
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

  /// `printers:printReceipt` — fans the job out to every printer that takes it.
  ///
  /// Each printer contributes its own logo, address lines and phone number,
  /// exactly like the Electron main process does.
  ///
  /// A kitchen ticket goes only to printers with `printKitchenTicket` set, so a
  /// site can put tickets on the pass printer and receipts on the counter one.
  /// A receipt still goes to every enabled printer.
  Future<PrintResult> printReceipt(ReceiptData receiptData) async {
    final isKitchen = receiptData.document == PrintDocument.kitchenTicket;

    final activePrinters = (await _readAll())
        .where((p) => p.isEnabled && (!isKitchen || p.printKitchenTicket))
        .toList();

    if (activePrinters.isEmpty) {
      return PrintResult(
        success: false,
        // Distinct messages: "no printer at all" and "no printer set to take
        // kitchen tickets" need different fixes, and the second one is easy to
        // cause by accident after switching a toggle off.
        error: isKitchen
            ? 'No printer is set to print kitchen tickets. Turn on Kitchen '
                'ticket for a printer under Settings > Printers.'
            : 'No active printers. Please enable at least one printer under Settings > Printers.',
      );
    }

    final errors = <String>[];
    final successNames = <String>[];

    for (final printer in activePrinters) {
      try {
        // Built explicitly (not via copyWith) because the printer's own
        // branding must replace these fields even when it defines none —
        // the same unconditional override the JS spread performs.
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
        );
        await sendReceiptToPrinter(printer, payload);
        successNames.add(printer.printerName);
      } catch (err) {
        errors.add('${printer.printerName}: ${_message(err)}');
      }
    }

    if (errors.isNotEmpty) {
      if (successNames.isNotEmpty) {
        return PrintResult(
          success: true,
          printerName:
              '${successNames.join(', ')} (failed: ${errors.join('; ')})',
        );
      }
      return PrintResult(
        success: false,
        error: 'Printing failed: ${errors.join('; ')}',
      );
    }

    return PrintResult(success: true, printerName: successNames.join(', '));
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
