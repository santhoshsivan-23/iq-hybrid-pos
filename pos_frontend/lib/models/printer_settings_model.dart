import '../constants/app_constants.dart';
import 'receipt_routing_model.dart';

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

  /// Whether customer receipts print on this machine.
  ///
  /// Every printer carries its own copy of this and [kitchenReceiptEnabled],
  /// so a site with ten printers has ten independent pairs and changing one
  /// cannot reach any of the others. All four combinations are reachable,
  /// including both off — that printer stays configured and simply receives
  /// nothing.
  final bool orderReceiptEnabled;

  /// Whether kitchen tickets print on this machine.
  final bool kitchenReceiptEnabled;

  /// Whether reports (Cash Register, Reports Screen, Analytics Dashboard)
  /// print on this machine.
  final bool printReports;

  /// Linked Printer Group for category-based or product-based routing.
  final int? printerGroupId;
  final String? printerGroupName;
  final String? assignmentType; // 'Category' | 'Product' | null
  final List<int> categoryIds;
  final List<int> productIds;
  final List<String> categoryNames;
  final List<String> productNames;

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
    this.orderReceiptEnabled = true,
    this.kitchenReceiptEnabled = true,
    this.printReports = false,
    this.printerGroupId,
    this.printerGroupName,
    this.assignmentType,
    this.categoryIds = const [],
    this.productIds = const [],
    this.categoryNames = const [],
    this.productNames = const [],
  });

  bool get hasItemFilter {
    if (printerGroupId == null || assignmentType == null) return false;
    final type = assignmentType!.trim().toLowerCase();
    return (type == 'category' && categoryIds.isNotEmpty) ||
        (type == 'product' && productIds.isNotEmpty);
  }

  /// Whether this printer is configured to take [role].
  ///
  /// Says nothing about [isEnabled]. The two questions are deliberately
  /// separate — "is this machine switched on" and "what does it print" — and
  /// [printsNow] is the one that answers both at once.
  bool prints(ReceiptRole role) => switch (role) {
        ReceiptRole.orderReceipt => orderReceiptEnabled,
        ReceiptRole.kitchenReceipt => kitchenReceiptEnabled,
      };

  /// Whether paper will actually come out of this machine for [role].
  ///
  /// A printer switched off as a device prints nothing regardless of its
  /// receipt toggles, so [isEnabled] gates both of them here rather than in
  /// each caller — forgetting it in one place is how a disabled printer would
  /// still be handed jobs.
  bool printsNow(ReceiptRole role) => isEnabled && prints(role);

  /// Whether paper will actually come out of this machine for reports.
  bool get printsReportsNow => isEnabled && printReports;

  /// Flips one receipt type, leaving the other exactly as it was.
  PrinterSettings withRole(ReceiptRole role, bool enabled) => switch (role) {
        ReceiptRole.orderReceipt => copyWith(orderReceiptEnabled: enabled),
        ReceiptRole.kitchenReceipt => copyWith(kitchenReceiptEnabled: enabled),
      };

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
      // Both default to on for a printer saved before per-printer receipt
      // toggles existed. What those installs were *actually* printing is not
      // decided here though — the routing table they used is read once by
      // PrinterService, which stamps these flags to match. This is only the
      // floor for a printer that has no history at all.
      orderReceiptEnabled: j['order_receipt_enabled'] == null
          ? true
          : _truthy(j['order_receipt_enabled']),
      kitchenReceiptEnabled: _legacyKitchenFlag(j),
      printReports: _truthy(j['print_reports']),
      printerGroupId: j['printer_group_id'] != null
          ? AppConstants.parseInt(j['printer_group_id'])
          : (j['printerGroupId'] != null
              ? AppConstants.parseInt(j['printerGroupId'])
              : null),
      printerGroupName: j['printer_group_name'] as String? ??
          j['printerGroupName'] as String?,
      assignmentType: j['assignment_type'] as String? ??
          j['assignmentType'] as String?,
      categoryIds: _parseIntList(j['category_ids'] ?? j['categoryIds']),
      productIds: _parseIntList(j['product_ids'] ?? j['productIds']),
      categoryNames: _parseStringList(j['category_names'] ?? j['categoryNames']),
      productNames: _parseStringList(j['product_names'] ?? j['productNames']),
    );
  }

  static List<int> _parseIntList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw
          .map((e) => AppConstants.parseInt(e))
          .where((e) => e > 0)
          .toList();
    }
    return const [];
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  /// The kitchen toggle, falling back through the flag it replaced.
  ///
  /// `print_kitchen_ticket` was the per-printer setting before routing, and a
  /// site that turned it off for a counter printer meant it. Reading it here
  /// keeps that intent through the upgrade instead of quietly sending tickets
  /// to a machine somebody had deliberately excluded.
  static bool _legacyKitchenFlag(Map<String, dynamic> j) {
    if (j['kitchen_receipt_enabled'] != null) {
      return _truthy(j['kitchen_receipt_enabled']);
    }
    if (j['print_kitchen_ticket'] != null) {
      return _truthy(j['print_kitchen_ticket']);
    }
    return true;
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
        'order_receipt_enabled': orderReceiptEnabled ? 1 : 0,
        'kitchen_receipt_enabled': kitchenReceiptEnabled ? 1 : 0,
        'print_reports': printReports ? 1 : 0,
        'printer_group_id': printerGroupId,
        'printer_group_name': printerGroupName,
        'assignment_type': assignmentType,
        'category_ids': categoryIds,
        'product_ids': productIds,
        'category_names': categoryNames,
        'product_names': productNames,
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
    bool? orderReceiptEnabled,
    bool? kitchenReceiptEnabled,
    bool? printReports,
    int? printerGroupId,
    String? printerGroupName,
    String? assignmentType,
    List<int>? categoryIds,
    List<int>? productIds,
    List<String>? categoryNames,
    List<String>? productNames,
    bool clearPrinterGroup = false,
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
      orderReceiptEnabled: orderReceiptEnabled ?? this.orderReceiptEnabled,
      kitchenReceiptEnabled:
          kitchenReceiptEnabled ?? this.kitchenReceiptEnabled,
      printReports: printReports ?? this.printReports,
      printerGroupId: clearPrinterGroup ? null : (printerGroupId ?? this.printerGroupId),
      printerGroupName: clearPrinterGroup ? null : (printerGroupName ?? this.printerGroupName),
      assignmentType: clearPrinterGroup ? null : (assignmentType ?? this.assignmentType),
      categoryIds: clearPrinterGroup ? const [] : (categoryIds ?? this.categoryIds),
      productIds: clearPrinterGroup ? const [] : (productIds ?? this.productIds),
      categoryNames: clearPrinterGroup ? const [] : (categoryNames ?? this.categoryNames),
      productNames: clearPrinterGroup ? const [] : (productNames ?? this.productNames),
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
