import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/models/printer_settings_model.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/services/printer_service.dart';

/// Seeds the printer list the service reads from SharedPreferences.
void seedPrinters(List<Map<String, dynamic>> rows) {
  SharedPreferences.setMockInitialValues({
    'printer_settings': jsonEncode(rows),
    'printer_settings_next_id': rows.length,
  });
}

Map<String, dynamic> printerRow({
  required int id,
  required String name,
  bool enabled = true,
  Object? kitchen = 1,
}) =>
    {
      'id': id,
      'printer_name': name,
      'connection_type': 'usb',
      'paper_size': 'mm80',
      'is_default': 0,
      'is_enabled': enabled ? 1 : 0,
      if (kitchen != null) 'print_kitchen_ticket': kitchen,
    };

const _order = ReceiptOrder(orderNumber: 'ORD-1', total: 100);
const _items = [
  ReceiptItem(cartItemId: 0, name: 'Tea', quantity: 1, lineTotal: 100),
];

void main() {
  group('PrinterSettings.printKitchenTicket', () {
    test('defaults to true when the key predates the setting', () {
      // Every printer saved before this feature shipped has no such key. It
      // must keep printing kitchen tickets rather than silently going quiet.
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

      final restored = PrinterSettings.fromJson(off.toJson());
      expect(restored.printKitchenTicket, isFalse);
    });

    test('is independent of isEnabled', () {
      const p = PrinterSettings(
        id: 3,
        printerName: 'Pass',
        isEnabled: false,
        printKitchenTicket: true,
      );

      final restored = PrinterSettings.fromJson(p.toJson());
      expect(restored.isEnabled, isFalse);
      expect(restored.printKitchenTicket, isTrue);
    });
  });

  group('hasKitchenPrinter', () {
    test('is false when every printer has kitchen printing off', () async {
      seedPrinters([
        printerRow(id: 1, name: 'Counter', kitchen: 0),
        printerRow(id: 2, name: 'Bar', kitchen: 0),
      ]);

      expect(await PrinterService.instance.hasKitchenPrinter(), isFalse);
    });

    test('a disabled printer does not count, however it is configured',
        () async {
      // Disabled means the paper never comes out, so a kitchen toggle left on
      // must not make the system believe it has somewhere to print.
      seedPrinters([
        printerRow(id: 1, name: 'Pass', enabled: false, kitchen: 1),
      ]);

      expect(await PrinterService.instance.hasKitchenPrinter(), isFalse);
    });

    test('one enabled kitchen printer is enough', () async {
      seedPrinters([
        printerRow(id: 1, name: 'Counter', kitchen: 0),
        printerRow(id: 2, name: 'Pass', kitchen: 1),
      ]);

      expect(await PrinterService.instance.hasKitchenPrinter(), isTrue);
    });
  });

  group('kitchen ticket routing', () {
    test('refuses, with its own message, when no printer takes tickets',
        () async {
      seedPrinters([
        printerRow(id: 1, name: 'Counter', kitchen: 0),
      ]);

      final result = await PrinterService.instance.printReceipt(
        const ReceiptData(
          order: _order,
          items: _items,
          document: PrintDocument.kitchenTicket,
        ),
      );

      expect(result.success, isFalse);
      // "No printer at all" and "no printer set for kitchen" need different
      // fixes, so they must not share a message.
      expect(result.error, contains('kitchen'));
      expect(result.error, isNot(contains('No active printers')));
    });

    test('an empty printer list still reports the plain no-printer error',
        () async {
      seedPrinters([]);

      final result = await PrinterService.instance.printReceipt(
        const ReceiptData(
          order: _order,
          items: _items,
          document: PrintDocument.kitchenTicket,
        ),
      );

      expect(result.success, isFalse);
    });
  });

  group('toggleKitchenTicket', () {
    test('leaves the enabled flag alone', () async {
      seedPrinters([printerRow(id: 1, name: 'Pass', kitchen: 1)]);

      await PrinterService.instance.toggleKitchenTicket(1, false);
      final after = await PrinterService.instance.getById(1);

      expect(after!.printKitchenTicket, isFalse);
      // A printer switched off for kitchen duty must still print receipts.
      expect(after.isEnabled, isTrue);
    });

    test('a printer disabled and re-enabled keeps its kitchen role', () async {
      seedPrinters([printerRow(id: 1, name: 'Pass', kitchen: 1)]);

      await PrinterService.instance.toggleEnabled(1, false);
      await PrinterService.instance.toggleEnabled(1, true);
      final after = await PrinterService.instance.getById(1);

      expect(after!.printKitchenTicket, isTrue);
    });
  });
}
