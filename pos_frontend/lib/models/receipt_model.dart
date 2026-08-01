import 'dart:typed_data';

import '../constants/app_constants.dart';

// ══════════════════════════════════════════════════════
//  RECEIPT MODELS
//
//  Mirrors the `{ businessName, storeLogo, order, items }` payload the
//  JavaScript renderer hands to `printers:printReceipt`, plus the per-printer
//  fields the Electron main process merges in (logo, address lines, phone).
// ══════════════════════════════════════════════════════

/// A combo component or modifier line printed under its parent item.
class ReceiptSubItem {
  final int id;
  final String name;

  const ReceiptSubItem({required this.id, required this.name});
}

/// One printed line item. `lineTotal` is the extended price (unit × qty),
/// exactly like the JS `item.lineTotal`.
class ReceiptItem {
  final int cartItemId;
  final String name;
  final int quantity;
  final double lineTotal;
  final List<ReceiptSubItem> comboItems;
  final List<ReceiptSubItem> selectedModifiers;

  const ReceiptItem({
    required this.cartItemId,
    required this.name,
    required this.quantity,
    required this.lineTotal,
    this.comboItems = const [],
    this.selectedModifiers = const [],
  });

  /// Builds a receipt line from a backend order item.
  ///
  /// The Flutter backend stores combo components / modifiers inline in
  /// `product_name` as extra lines prefixed with `>` (combo) or `•`
  /// (modifier). They are split back out here so the printed receipt renders
  /// them as separate `  > name` rows just like the JavaScript version.
  factory ReceiptItem.fromOrderItem(Map<String, dynamic> raw, int index) {
    final rawName = raw['product_name'] as String? ?? 'Product';
    final quantity = AppConstants.parseInt(raw['quantity'], 1);
    final unitPrice = AppConstants.parseDouble(raw['price']);

    // `line_total` is used when the backend provides it, otherwise it is
    // derived the same way the order-details screen derives it.
    final lineTotal = raw['line_total'] != null
        ? AppConstants.parseDouble(raw['line_total'])
        : unitPrice * quantity;

    final lines = rawName.split('\n');
    final mainName = lines.isEmpty ? rawName : lines.first.trim();

    final combos = <ReceiptSubItem>[];
    final modifiers = <ReceiptSubItem>[];
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      if (line.startsWith('>')) {
        combos.add(ReceiptSubItem(
          id: combos.length,
          name: line.substring(1).trim(),
        ));
      } else if (line.startsWith('•')) {
        modifiers.add(ReceiptSubItem(
          id: modifiers.length,
          name: line.substring(1).trim(),
        ));
      } else {
        modifiers.add(ReceiptSubItem(id: modifiers.length, name: line));
      }
    }

    return ReceiptItem(
      cartItemId: AppConstants.parseInt(raw['id'], index),
      name: mainName,
      quantity: quantity,
      lineTotal: lineTotal,
      comboItems: combos,
      selectedModifiers: modifiers,
    );
  }
}

/// Order-level totals printed in the receipt footer.
class ReceiptOrder {
  final String? orderNumber;
  final String? status;
  final double? subtotal;
  final double? discount;
  final double? taxAmount;
  final double? taxPercentage;
  final double? total;
  final DateTime? createdAt;

  const ReceiptOrder({
    this.orderNumber,
    this.status,
    this.subtotal,
    this.discount,
    this.taxAmount,
    this.taxPercentage,
    this.total,
    this.createdAt,
  });

  /// Maps a backend order row (`/api/orders`) onto the receipt fields the
  /// JavaScript printer expects.
  factory ReceiptOrder.fromOrderMap(Map<String, dynamic> raw) {
    DateTime? created;
    final rawCreated = raw['created_at'];
    if (rawCreated is String && rawCreated.isNotEmpty) {
      created = DateTime.tryParse(rawCreated)?.toLocal();
    } else if (rawCreated is DateTime) {
      created = rawCreated.toLocal();
    }

    return ReceiptOrder(
      orderNumber: raw['order_number'] as String?,
      status: raw['order_status'] as String?,
      subtotal: raw['subtotal'] != null
          ? AppConstants.parseDouble(raw['subtotal'])
          : null,
      discount: AppConstants.parseDouble(raw['discount_amount']),
      taxAmount: AppConstants.parseDouble(raw['tax_amount']),
      taxPercentage: AppConstants.parseDouble(raw['tax_percentage']),
      total: AppConstants.parseDouble(raw['grand_total']),
      createdAt: created,
    );
  }
}

/// Everything one print job needs. `logoBytes` holds the raw image file the
/// selected printer is configured with — the Dart equivalent of the
/// `logoDataUri` the Electron main process attaches per printer.
class ReceiptData {
  final String? businessName;
  final Uint8List? logoBytes;
  final String? addrLine1;
  final String? addrLine2;
  final String? addrLine3;
  final String? addrLine4;
  final String? phoneNumber;
  final ReceiptOrder order;
  final List<ReceiptItem> items;
  final String paperSize;

  const ReceiptData({
    this.businessName,
    this.logoBytes,
    this.addrLine1,
    this.addrLine2,
    this.addrLine3,
    this.addrLine4,
    this.phoneNumber,
    required this.order,
    required this.items,
    this.paperSize = 'mm80',
  });

  ReceiptData copyWith({
    String? businessName,
    Uint8List? logoBytes,
    String? addrLine1,
    String? addrLine2,
    String? addrLine3,
    String? addrLine4,
    String? phoneNumber,
    ReceiptOrder? order,
    List<ReceiptItem>? items,
    String? paperSize,
  }) {
    return ReceiptData(
      businessName: businessName ?? this.businessName,
      logoBytes: logoBytes ?? this.logoBytes,
      addrLine1: addrLine1 ?? this.addrLine1,
      addrLine2: addrLine2 ?? this.addrLine2,
      addrLine3: addrLine3 ?? this.addrLine3,
      addrLine4: addrLine4 ?? this.addrLine4,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      order: order ?? this.order,
      items: items ?? this.items,
      paperSize: paperSize ?? this.paperSize,
    );
  }

  /// Builds receipt items from a backend order row's `items` array.
  static List<ReceiptItem> itemsFromOrderMap(Map<String, dynamic> raw) {
    final rawItems = raw['items'] as List<dynamic>? ?? [];
    final out = <ReceiptItem>[];
    for (var i = 0; i < rawItems.length; i++) {
      out.add(ReceiptItem.fromOrderItem(
        rawItems[i] as Map<String, dynamic>,
        i,
      ));
    }
    return out;
  }
}
