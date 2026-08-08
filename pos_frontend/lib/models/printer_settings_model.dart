import '../constants/app_constants.dart';

/// Dart mirror of the Electron `printer_settings` table row.
///
/// Field names are kept snake_case in JSON so the persisted shape matches the
/// SQLite columns the JavaScript implementation uses.
class PrinterSettings {
  final int id;
  final String businessName;
  final String printerName;
  final String connectionType; // 'usb' | 'lan'

  /// How the platform addresses this USB printer, when that differs from the
  /// name shown to the operator.
  ///
  /// On Windows the two are the same string — the spooler's printer name. On
  /// Android there is no spooler and the device is addressed by
  /// `usb:<vendor>:<product>`, which nobody wants to read off a list, so the
  /// readable manufacturer/product goes in [printerName] and the key lives
  /// here. Null on every printer saved before this split, where [printerName]
  /// is still the address.
  final String? usbDeviceKey;

  final String? ipAddress;
  final int? port;
  final String paperSize; // 'mm58' | 'mm80'
  final String? storeLogoPath; // filename inside the store-logos dir
  final String? addrLine1;
  final String? addrLine2;
  final String? addrLine3;
  final String? addrLine4;
  final String? phoneNumber;
  final bool isDefault;
  final bool isEnabled;

  /// Whether kitchen tickets go to this printer.
  ///
  /// Independent of [isEnabled], which governs customer receipts: a restaurant
  /// with a counter printer and a pass printer wants the receipt on one and the
  /// ticket on the other, and neither should imply the other. Defaults to true
  /// so a site that has never touched the setting keeps getting its tickets.
  final bool printKitchenTicket;

  const PrinterSettings({
    required this.id,
    this.businessName = '',
    required this.printerName,
    this.connectionType = 'usb',
    this.usbDeviceKey,
    this.ipAddress,
    this.port,
    this.paperSize = 'mm80',
    this.storeLogoPath,
    this.addrLine1,
    this.addrLine2,
    this.addrLine3,
    this.addrLine4,
    this.phoneNumber,
    this.isDefault = false,
    this.isEnabled = true,
    this.printKitchenTicket = true,
  });

  factory PrinterSettings.fromJson(Map<String, dynamic> j) {
    return PrinterSettings(
      id: AppConstants.parseInt(j['id']),
      businessName: j['business_name'] as String? ?? '',
      printerName: j['printer_name'] as String? ?? '',
      connectionType: j['connection_type'] as String? ?? 'usb',
      usbDeviceKey: j['usb_device_key'] as String?,
      ipAddress: j['ip_address'] as String?,
      port: j['port'] != null ? AppConstants.parseInt(j['port']) : null,
      paperSize: j['paper_size'] as String? ?? 'mm80',
      storeLogoPath: j['store_logo_path'] as String?,
      addrLine1: j['addr_line1'] as String?,
      addrLine2: j['addr_line2'] as String?,
      addrLine3: j['addr_line3'] as String?,
      addrLine4: j['addr_line4'] as String?,
      phoneNumber: j['phone_number'] as String?,
      isDefault: _truthy(j['is_default']),
      isEnabled: j['is_enabled'] == null ? true : _truthy(j['is_enabled']),
      // Absent for every printer saved before this setting existed. Those
      // default to true, matching the behaviour they already had.
      printKitchenTicket: j['print_kitchen_ticket'] == null
          ? true
          : _truthy(j['print_kitchen_ticket']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_name': businessName,
        'printer_name': printerName,
        'connection_type': connectionType,
        'usb_device_key': usbDeviceKey,
        'ip_address': ipAddress,
        'port': port,
        'paper_size': paperSize,
        'store_logo_path': storeLogoPath,
        'addr_line1': addrLine1,
        'addr_line2': addrLine2,
        'addr_line3': addrLine3,
        'addr_line4': addrLine4,
        'phone_number': phoneNumber,
        'is_default': isDefault ? 1 : 0,
        'is_enabled': isEnabled ? 1 : 0,
        'print_kitchen_ticket': printKitchenTicket ? 1 : 0,
      };

  PrinterSettings copyWith({
    int? id,
    String? businessName,
    String? printerName,
    String? connectionType,
    String? usbDeviceKey,
    String? ipAddress,
    int? port,
    String? paperSize,
    String? storeLogoPath,
    String? addrLine1,
    String? addrLine2,
    String? addrLine3,
    String? addrLine4,
    String? phoneNumber,
    bool? isDefault,
    bool? isEnabled,
    bool? printKitchenTicket,
  }) {
    return PrinterSettings(
      id: id ?? this.id,
      businessName: businessName ?? this.businessName,
      printerName: printerName ?? this.printerName,
      connectionType: connectionType ?? this.connectionType,
      usbDeviceKey: usbDeviceKey ?? this.usbDeviceKey,
      ipAddress: ipAddress ?? this.ipAddress,
      port: port ?? this.port,
      paperSize: paperSize ?? this.paperSize,
      storeLogoPath: storeLogoPath ?? this.storeLogoPath,
      addrLine1: addrLine1 ?? this.addrLine1,
      addrLine2: addrLine2 ?? this.addrLine2,
      addrLine3: addrLine3 ?? this.addrLine3,
      addrLine4: addrLine4 ?? this.addrLine4,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      isDefault: isDefault ?? this.isDefault,
      isEnabled: isEnabled ?? this.isEnabled,
      printKitchenTicket: printKitchenTicket ?? this.printKitchenTicket,
    );
  }

  static bool _truthy(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v == '1' || v.toLowerCase() == 'true';
    return false;
  }
}

/// A printer detected on the operating system (`printers:getSystemPrinters`).
class SystemPrinter {
  final String name;
  final String displayName;

  const SystemPrinter({required this.name, required this.displayName});
}

/// Result of a print job — mirrors the `{ success, printerName, error }`
/// object the Electron IPC handlers return.
class PrintResult {
  final bool success;
  final String? printerName;
  final String? error;

  const PrintResult({required this.success, this.printerName, this.error});
}
