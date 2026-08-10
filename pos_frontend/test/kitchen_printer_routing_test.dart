import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/models/printer_settings_model.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/models/receipt_routing_model.dart';
import 'package:flutter_frontend/services/printer_service.dart';

// ══════════════════════════════════════════════════════
//  RECEIPT ROUTING
//
//  Two documents, two independent switches. The combination table below is the
//  point of the whole thing: every one of the four is reachable, and turning
//  one off never touches the other. They used to be one per-printer flag, which
//  is how switching a printer off for the night also silenced the kitchen.
// ══════════════════════════════════════════════════════

/// Seeds the printer list the service reads from SharedPreferences.
void seedPrinters(
  List<Map<String, dynamic>> rows, {
  Map<String, dynamic>? routing,
}) {
  SharedPreferences.setMockInitialValues({
    'printer_settings': jsonEncode(rows),
    'printer_settings_next_id': rows.length,
    if (routing != null) 'receipt_routing': jsonEncode(routing),
  });
}

Map<String, dynamic> printerRow({
  required int id,
  required String name,
  bool enabled = true,
  bool isDefault = false,
  Object? kitchen = 1,
}) =>
    {
      'id': id,
      'printer_name': name,
      'connection_type': 'usb',
      'paper_size': 'mm80',
      'is_default': isDefault ? 1 : 0,
      'is_enabled': enabled ? 1 : 0,
      if (kitchen != null) 'print_kitchen_ticket': kitchen,
    };

Map<String, dynamic> routingJson({
  bool order = true,
  int? orderPrinter,
  bool kitchen = true,
  int? kitchenPrinter,
}) =>
    {
      'order_receipt_enabled': order,
      'order_receipt_printer_id': orderPrinter,
      'kitchen_receipt_enabled': kitchen,
      'kitchen_receipt_printer_id': kitchenPrinter,
    };

const _order = ReceiptOrder(orderNumber: 'ORD-1', total: 100);
const _items = [
  ReceiptItem(cartItemId: 0, name: 'Tea', quantity: 1, lineTotal: 100),
];

ReceiptData _doc(PrintDocument document) => ReceiptData(
      order: _order,
      items: _items,
      document: document,
    );

void main() {
  group('ReceiptRouting', () {
    test('changing one role leaves the other untouched', () {
      const both = ReceiptRouting(
        orderReceiptEnabled: true,
        orderReceiptPrinterId: 1,
        kitchenReceiptEnabled: true,
        kitchenReceiptPrinterId: 2,
      );

      final kitchenOff =
          both.withRole(ReceiptRole.kitchenReceipt, enabled: false);

      expect(kitchenOff.kitchenReceiptEnabled, isFalse);
      // The whole reason these are two settings.
      expect(kitchenOff.orderReceiptEnabled, isTrue);
      expect(kitchenOff.orderReceiptPrinterId, 1);
      // Turning a role off must not forget which printer it was pointed at, or
      // switching it back on becomes a reconfiguration.
      expect(kitchenOff.kitchenReceiptPrinterId, 2);
    });

    test('a printer can be cleared without turning the role off', () {
      const routing = ReceiptRouting(orderReceiptPrinterId: 1);
      final cleared =
          routing.withRole(ReceiptRole.orderReceipt, clearPrinter: true);

      expect(cleared.orderReceiptPrinterId, isNull);
      expect(cleared.orderReceiptEnabled, isTrue);
    });

    test('survives a round trip through storage', () {
      const routing = ReceiptRouting(
        orderReceiptEnabled: false,
        orderReceiptPrinterId: 7,
        kitchenReceiptEnabled: true,
        kitchenReceiptPrinterId: 9,
      );

      final restored = ReceiptRouting.fromJson(routing.toJson());

      expect(restored.orderReceiptEnabled, isFalse);
      expect(restored.orderReceiptPrinterId, 7);
      expect(restored.kitchenReceiptEnabled, isTrue);
      expect(restored.kitchenReceiptPrinterId, 9);
    });
  });

  group('migration from the old per-printer flags', () {
    test('receipts follow the default printer, tickets the kitchen flag',
        () async {
      seedPrinters([
        printerRow(id: 1, name: 'Counter', isDefault: true, kitchen: 0),
        printerRow(id: 2, name: 'Pass', kitchen: 1),
      ]);

      final routing = await PrinterService.instance.getRouting();

      expect(routing.orderReceiptPrinterId, 1);
      expect(routing.kitchenReceiptPrinterId, 2);
      // A site that was printing before the upgrade must not go quiet because
      // of it.
      expect(routing.orderReceiptEnabled, isTrue);
      expect(routing.kitchenReceiptEnabled, isTrue);
    });

    test('falls back to the first enabled printer when none is default',
        () async {
      seedPrinters([
        printerRow(id: 1, name: 'Zeta', kitchen: 0),
        printerRow(id: 2, name: 'Alpha', kitchen: 0),
      ]);

      final routing = await PrinterService.instance.getRouting();

      // Sorted by name, matching how the list has always been ordered.
      expect(routing.orderReceiptPrinterId, 2);
      // Nothing claimed the kitchen, so it lands on the receipt printer rather
      // than nowhere — one printer doing both is the common small setup.
      expect(routing.kitchenReceiptPrinterId, 2);
    });

    test('an install with no printers migrates to no assignment', () async {
      seedPrinters([]);

      final routing = await PrinterService.instance.getRouting();

      expect(routing.orderReceiptPrinterId, isNull);
      expect(routing.kitchenReceiptPrinterId, isNull);
    });

    test('runs once — a saved routing is never re-derived', () async {
      seedPrinters(
        [printerRow(id: 1, name: 'Counter', isDefault: true)],
        routing: routingJson(order: false, orderPrinter: null),
      );

      final routing = await PrinterService.instance.getRouting();

      // Deliberately switched off. Re-migrating would turn it back on every
      // launch, which is the kind of bug nobody reports because it looks like
      // somebody else changed the setting.
      expect(routing.orderReceiptEnabled, isFalse);
      expect(routing.orderReceiptPrinterId, isNull);
    });
  });

  group('the four combinations', () {
    // Both roles pointed at real, active printers; only the switches vary.
    Future<void> seedBoth({required bool order, required bool kitchen}) async {
      seedPrinters(
        [
          printerRow(id: 1, name: 'Counter'),
          printerRow(id: 2, name: 'Pass'),
        ],
        routing: routingJson(
          order: order,
          orderPrinter: 1,
          kitchen: kitchen,
          kitchenPrinter: 2,
        ),
      );
    }

    test('ON / ON — both roles resolve a printer', () async {
      await seedBoth(order: true, kitchen: true);

      final service = PrinterService.instance;
      expect(await service.isRoleActive(ReceiptRole.orderReceipt), isTrue);
      expect(await service.isRoleActive(ReceiptRole.kitchenReceipt), isTrue);
      expect(
        (await service.printerForRole(ReceiptRole.orderReceipt))?.printerName,
        'Counter',
      );
      expect(
        (await service.printerForRole(ReceiptRole.kitchenReceipt))?.printerName,
        'Pass',
      );
    });

    test('ON / OFF — the receipt prints, the kitchen does not', () async {
      await seedBoth(order: true, kitchen: false);

      final service = PrinterService.instance;
      expect(await service.isRoleActive(ReceiptRole.orderReceipt), isTrue);
      expect(await service.isRoleActive(ReceiptRole.kitchenReceipt), isFalse);
      // Not "no printer available" — the kitchen printer is right there and
      // perfectly healthy. It must not be called at all.
      expect(await service.printerForRole(ReceiptRole.kitchenReceipt), isNull);
    });

    test('OFF / ON — the kitchen prints, the receipt does not', () async {
      await seedBoth(order: false, kitchen: true);

      final service = PrinterService.instance;
      expect(await service.isRoleActive(ReceiptRole.orderReceipt), isFalse);
      expect(await service.isRoleActive(ReceiptRole.kitchenReceipt), isTrue);
    });

    test('OFF / OFF — nothing prints', () async {
      await seedBoth(order: false, kitchen: false);

      final service = PrinterService.instance;
      expect(await service.isRoleActive(ReceiptRole.orderReceipt), isFalse);
      expect(await service.isRoleActive(ReceiptRole.kitchenReceipt), isFalse);
    });

    test('a role that is off refuses the job rather than printing', () async {
      await seedBoth(order: true, kitchen: false);

      final ticket = await PrinterService.instance
          .printKitchenReceipt(_doc(PrintDocument.kitchenTicket));

      expect(ticket.success, isFalse);
      expect(ticket.error, contains('Off'));
    });
  });

  group('what makes a role inactive', () {
    test('no printer selected', () async {
      seedPrinters(
        [printerRow(id: 1, name: 'Counter')],
        routing: routingJson(orderPrinter: null, kitchenPrinter: 1),
      );

      expect(
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt),
        isFalse,
      );
      expect(
        await PrinterService.instance.describeRole(ReceiptRole.orderReceipt),
        contains('no printer is selected'),
      );
    });

    test('the selected printer was deleted', () async {
      seedPrinters(
        [printerRow(id: 1, name: 'Counter')],
        routing: routingJson(orderPrinter: 99, kitchenPrinter: 1),
      );

      expect(
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt),
        isFalse,
      );
      expect(
        await PrinterService.instance.describeRole(ReceiptRole.orderReceipt),
        contains('no longer exists'),
      );
    });

    test('the selected printer is switched off as a device', () async {
      // The device switch overrides the routing: a printer nobody has turned on
      // prints nothing, whatever it has been assigned.
      seedPrinters(
        [printerRow(id: 1, name: 'Counter', enabled: false)],
        routing: routingJson(orderPrinter: 1, kitchenPrinter: 1),
      );

      expect(
        await PrinterService.instance.isRoleActive(ReceiptRole.orderReceipt),
        isFalse,
      );
      expect(
        await PrinterService.instance.describeRole(ReceiptRole.orderReceipt),
        contains('inactive'),
      );
    });

    test('a healthy assignment says where it is printing', () async {
      seedPrinters(
        [printerRow(id: 1, name: 'Counter')],
        routing: routingJson(orderPrinter: 1, kitchenPrinter: 1),
      );

      expect(
        await PrinterService.instance.describeRole(ReceiptRole.orderReceipt),
        contains('Counter'),
      );
    });
  });

  group('printReceipt dispatch', () {
    test('routes by document, so callers never name a printer', () async {
      // The receipt role is off and the kitchen role is on. A single call for
      // each document has to land on opposite answers with no other input.
      seedPrinters(
        [printerRow(id: 1, name: 'Pass')],
        routing: routingJson(
          order: false,
          orderPrinter: 1,
          kitchen: true,
          kitchenPrinter: 1,
        ),
      );

      final receipt = await PrinterService.instance
          .printReceipt(_doc(PrintDocument.receipt));
      expect(receipt.success, isFalse);
      expect(receipt.error, contains('Off'));

      // The kitchen role is on and pointed at a real printer, so this gets as
      // far as the hardware — which is absent under test, hence the failure. It
      // is the message that distinguishes the two: a refusal never reaches a
      // printer name.
      final ticket = await PrinterService.instance
          .printReceipt(_doc(PrintDocument.kitchenTicket));
      expect(ticket.error ?? '', isNot(contains('Off')));
    });
  });

  group('setRoleEnabled and setRolePrinter', () {
    test('each writes only its own role', () async {
      seedPrinters(
        [printerRow(id: 1, name: 'Counter'), printerRow(id: 2, name: 'Pass')],
        routing: routingJson(orderPrinter: 1, kitchenPrinter: 2),
      );

      await PrinterService.instance
          .setRoleEnabled(ReceiptRole.orderReceipt, false);
      await PrinterService.instance
          .setRolePrinter(ReceiptRole.kitchenReceipt, 1);

      final routing = await PrinterService.instance.getRouting();
      expect(routing.orderReceiptEnabled, isFalse);
      expect(routing.orderReceiptPrinterId, 1);
      expect(routing.kitchenReceiptEnabled, isTrue);
      expect(routing.kitchenReceiptPrinterId, 1);
    });

    test('both roles can share one printer', () async {
      // The common small setup: one machine behind the counter doing both.
      seedPrinters(
        [printerRow(id: 1, name: 'Only printer')],
        routing: routingJson(orderPrinter: 1, kitchenPrinter: 1),
      );

      final service = PrinterService.instance;
      expect(await service.isRoleActive(ReceiptRole.orderReceipt), isTrue);
      expect(await service.isRoleActive(ReceiptRole.kitchenReceipt), isTrue);
    });
  });

  group('PrinterSettings.printKitchenTicket', () {
    // Kept for the migration above to read. Nothing routes on it any more.
    test('defaults to true when the key predates the setting', () {
      final legacy = PrinterSettings.fromJson(const {
        'id': 1,
        'printer_name': 'Counter',
        'is_enabled': 1,
      });

      expect(legacy.printKitchenTicket, isTrue);
    });

    test('survives a round trip through storage', () {
      const off = PrinterSettings(
        id: 2,
        printerName: 'Counter',
        printKitchenTicket: false,
      );

      expect(PrinterSettings.fromJson(off.toJson()).printKitchenTicket, isFalse);
    });
  });
}
