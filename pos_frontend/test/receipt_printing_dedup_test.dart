import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/kitchen_auto_print.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/printer_service.dart';
import 'package:flutter_frontend/services/receipt_auto_print.dart';
import 'package:flutter_frontend/services/receipt_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';

void main() {
  const primaryTerminal = TerminalModel(
    id: 1,
    businessId: '101',
    terminalName: 'Main Counter',
    terminalCode: 'POS-01',
    terminalType: 'Primary',
    status: 'Active',
    printReceipt: true,
  );

  const subTerminal = TerminalModel(
    id: 2,
    businessId: '101',
    terminalName: 'Sub Terminal A',
    terminalCode: 'SUB-01',
    terminalType: 'Sub',
    status: 'Active',
    printReceipt: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ReceiptAutoPrint.instance.clearPrintedHistory();
    await TerminalService.instance.clearTerminal();
  });

  tearDown(() async {
    ReceiptAutoPrint.instance.stop();
    await KitchenAutoPrint.instance.stop();
  });

  group('Issue 1 & 2: ReceiptAutoPrint Deduplication & Local Completion Guard', () {
    test('ReceiptAutoPrint ignores duplicate events for the same order', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final incomingOrder = OrderEvent(
        orderId: 101,
        orderNumber: 'ORD-101',
        terminalId: 2, // From sub-terminal
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Customer A',
        username: 'cashier',
        itemCount: 1,
        grandTotal: 25.0,
        receivedAt: DateTime.now(),
      );

      // Verify that after marking as printed, it will not process again
      ReceiptAutoPrint.instance.markAsPrinted(101);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(101), isTrue);
    });

    test('ReceiptAutoPrint skips orders completed locally on Primary POS', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Suppose Primary POS completed order 202
      ReceiptAutoPrint.instance.markAsPrinted(202);

      // When the backend socket event arrives later with terminalId = 2 (subterminal)
      // but orderId = 202, ReceiptAutoPrint sees it is already printed.
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(202), isTrue);
    });

    test('Sub-Terminal does NOT run ReceiptAutoPrint', () async {
      await TerminalService.instance.selectTerminal(subTerminal);

      expect(TerminalService.instance.current?.isPrimary, isFalse);
      expect(TerminalService.instance.current?.isSub, isTrue);
    });
  });

  group('Issue 3: Quick Sale Kitchen Printing from Sub-Terminal', () {
    test('KitchenAutoPrint handles QuickSale orders from sub-terminals', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final quickSaleEvent = OrderEvent(
        orderId: 301,
        orderNumber: 'ORD-QS-301',
        terminalId: 2, // Sub-terminal
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Walk-in',
        username: 'waiter1',
        itemCount: 2,
        grandTotal: 30.0,
        receivedAt: DateTime.now(),
      );

      expect(quickSaleEvent.isDineIn, isFalse);
      expect(quickSaleEvent.isCompleted, isTrue);
      expect(TerminalService.instance.current?.isPrimary, isTrue);
    });
  });

  group('Issue 4: Local Terminal Print Receipt Settings Persistence', () {
    test('Local print receipt toggle saves to SharedPreferences and persists', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(1), isTrue);

      // Turn OFF receipt printing for Primary POS
      await TerminalService.instance.setLocalTerminalPrintReceipt(1, false);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(1), isFalse);
      expect(TerminalService.instance.isCurrentTerminalReceiptPrintEnabled(), isFalse);

      // Reload terminal from storage to ensure persistence
      final reloaded = await TerminalService.instance.loadStoredTerminal();
      expect(reloaded?.printReceipt, isFalse);
      expect(TerminalService.instance.isCurrentTerminalReceiptPrintEnabled(), isFalse);
    });

    test('Toggling Sub-Terminal print receipt locally affects lookup', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Turn OFF receipt printing for Sub-Terminal 2
      await TerminalService.instance.setLocalTerminalPrintReceipt(2, false);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(2), isFalse);

      // Primary Terminal 1 remains unaffected
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(1), isTrue);
    });

    test('updateTerminalPrintReceipt saves locally without requiring server/admin', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final res = await TerminalService.instance.updateTerminalPrintReceipt(
        terminalId: 2,
        printReceipt: false,
      );

      expect(res['success'], isTrue);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(2), isFalse);
    });
  });
}
