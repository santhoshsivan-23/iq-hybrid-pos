// ══════════════════════════════════════════════════════
//  RECEIPT ROUTING
//
//  Which printer prints which document, and whether it prints at all.
//
//  Two roles, configured independently, because they answer to different
//  people and different hardware. The customer receipt belongs to the counter;
//  the kitchen ticket belongs to the pass. A restaurant that puts them on one
//  printer and one that puts them on two are both ordinary, and so is one that
//  wants tickets only — a kitchen display for orders, paper for the kitchen.
//
//  Deliberately not a single "printing enabled" switch. Folding the two into
//  one is what made turning off receipt paper also silence the kitchen, which
//  is the failure this exists to make impossible: every combination of the two
//  is reachable, including both off.
// ══════════════════════════════════════════════════════

/// A document the POS prints, and the routing slot that owns it.
enum ReceiptRole {
  /// The customer's copy, printed when an order is completed.
  orderReceipt,

  /// The kitchen's copy — the first ticket for an order, and the VOID / NEW
  /// PRODUCTS amendments after it.
  kitchenReceipt,
}

extension ReceiptRoleLabel on ReceiptRole {
  String get label => switch (this) {
        ReceiptRole.orderReceipt => 'Order Receipt',
        ReceiptRole.kitchenReceipt => 'Kitchen Receipt',
      };

  String get description => switch (this) {
        ReceiptRole.orderReceipt =>
          'The customer copy, with prices and totals. Prints when an order is '
              'completed.',
        ReceiptRole.kitchenReceipt =>
          'What to cook, with no prices. Prints on Kitchen In — the full order '
              'the first time, then only what changed.',
      };
}

/// Where each document goes.
class ReceiptRouting {
  /// Whether the customer receipt prints at all.
  final bool orderReceiptEnabled;

  /// The printer it goes to, or null when none has been chosen.
  final int? orderReceiptPrinterId;

  /// Whether the kitchen ticket prints at all.
  ///
  /// Independent of [orderReceiptEnabled] in both directions: this being off
  /// does not stop a receipt, and a receipt being off does not stop a ticket.
  final bool kitchenReceiptEnabled;

  final int? kitchenReceiptPrinterId;

  const ReceiptRouting({
    this.orderReceiptEnabled = true,
    this.orderReceiptPrinterId,
    this.kitchenReceiptEnabled = true,
    this.kitchenReceiptPrinterId,
  });

  bool enabledFor(ReceiptRole role) => switch (role) {
        ReceiptRole.orderReceipt => orderReceiptEnabled,
        ReceiptRole.kitchenReceipt => kitchenReceiptEnabled,
      };

  int? printerIdFor(ReceiptRole role) => switch (role) {
        ReceiptRole.orderReceipt => orderReceiptPrinterId,
        ReceiptRole.kitchenReceipt => kitchenReceiptPrinterId,
      };

  ReceiptRouting withRole(
    ReceiptRole role, {
    bool? enabled,
    int? printerId,
    bool clearPrinter = false,
  }) {
    final nextPrinter = clearPrinter ? null : (printerId ?? printerIdFor(role));

    return switch (role) {
      ReceiptRole.orderReceipt => ReceiptRouting(
          orderReceiptEnabled: enabled ?? orderReceiptEnabled,
          orderReceiptPrinterId: nextPrinter,
          kitchenReceiptEnabled: kitchenReceiptEnabled,
          kitchenReceiptPrinterId: kitchenReceiptPrinterId,
        ),
      ReceiptRole.kitchenReceipt => ReceiptRouting(
          orderReceiptEnabled: orderReceiptEnabled,
          orderReceiptPrinterId: orderReceiptPrinterId,
          kitchenReceiptEnabled: enabled ?? kitchenReceiptEnabled,
          kitchenReceiptPrinterId: nextPrinter,
        ),
    };
  }

  Map<String, dynamic> toJson() => {
        'order_receipt_enabled': orderReceiptEnabled,
        'order_receipt_printer_id': orderReceiptPrinterId,
        'kitchen_receipt_enabled': kitchenReceiptEnabled,
        'kitchen_receipt_printer_id': kitchenReceiptPrinterId,
      };

  factory ReceiptRouting.fromJson(Map<String, dynamic> json) {
    int? id(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      return int.tryParse(v.toString());
    }

    bool flag(dynamic v, {bool fallback = true}) {
      if (v is bool) return v;
      if (v is num) return v != 0;
      if (v is String) return v == '1' || v.toLowerCase() == 'true';
      return fallback;
    }

    return ReceiptRouting(
      orderReceiptEnabled: flag(json['order_receipt_enabled']),
      orderReceiptPrinterId: id(json['order_receipt_printer_id']),
      kitchenReceiptEnabled: flag(json['kitchen_receipt_enabled']),
      kitchenReceiptPrinterId: id(json['kitchen_receipt_printer_id']),
    );
  }
}
