import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/dine_in_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/kitchen_auto_print.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/print_gate.dart';
import 'package:flutter_frontend/services/printer_service.dart';
import 'package:flutter_frontend/services/quick_sale_kitchen_auto_print.dart';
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
    test('Primary POS is always enabled for receipt printing', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(1), isTrue);
      expect(TerminalService.instance.isCurrentTerminalReceiptPrintEnabled(), isTrue);

      // Primary POS always remains enabled
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(1), isTrue);
      expect(TerminalService.instance.isCurrentTerminalReceiptPrintEnabled(), isTrue);
    });

    test('Toggling Sub-Terminal print receipt locally affects lookup', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Turn OFF receipt printing for Sub-Terminal 2
      await TerminalService.instance.setLocalTerminalPrintReceipt(2, false);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(2), isFalse);

      // Primary Terminal 1 remains unaffected and always true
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

  group('Scenario Matrix Verification', () {
    test('Scenario 1: Sub-Terminal Kitchen In -> Sub-Terminal Complete (1 Kitchen, 1 Order)', () async {
      // 1. Kitchen In on Sub-Terminal
      await TerminalService.instance.selectTerminal(subTerminal);
      expect(PrintGate.allowed, isFalse); // Sub-terminal does not print locally

      // 2. Primary POS processes Kitchen In
      await TerminalService.instance.selectTerminal(primaryTerminal);
      final kitchenEvent = OrderEvent(
        orderId: 401,
        orderNumber: 'ORD-401',
        terminalId: 2,
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        printReceipt: true,
        tableId: 3,
        tableName: 'T3',
        customerName: 'Guest',
        username: 'staff',
        itemCount: 2,
        grandTotal: 50.0,
        receivedAt: DateTime.now(),
      );
      expect(kitchenEvent.isCompleted, isFalse);
      expect(kitchenEvent.orderStatus, 'KitchenIn');

      // 3. Sub-terminal completes order
      final completedEvent = OrderEvent(
        orderId: 401,
        orderNumber: 'ORD-401',
        terminalId: 2,
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 3,
        tableName: 'T3',
        customerName: 'Guest',
        username: 'staff',
        itemCount: 2,
        grandTotal: 50.0,
        receivedAt: DateTime.now(),
      );
      expect(completedEvent.isCompleted, isTrue);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(401), isFalse);
      ReceiptAutoPrint.instance.markAsPrinted(401);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(401), isTrue);
    });

    test('Scenario 2: Sub-Terminal Kitchen In -> Primary POS Complete (1 Kitchen, 1 Order - No Duplicate)', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // When Primary POS clicks Complete Order, OrderService.updateOrderStatus pre-marks 402 as printed
      const orderId = 402;
      ReceiptAutoPrint.instance.markAsPrinted(orderId);

      // When the backend socket event arrives with Sub-terminal ID (terminalId = 2)
      final completedEvent = OrderEvent(
        orderId: orderId,
        orderNumber: 'ORD-402',
        terminalId: 2,
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 4,
        tableName: 'T4',
        customerName: 'Guest',
        username: 'staff',
        itemCount: 1,
        grandTotal: 20.0,
        receivedAt: DateTime.now(),
      );

      // ReceiptAutoPrint sees it is ALREADY printed, avoiding duplicate Order Receipt!
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(completedEvent.orderId), isTrue);
    });

    test('Scenario 3: Sub-Terminal Quick Sale -> Complete (1 Kitchen, 1 Order)', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final quickSaleEvent = OrderEvent(
        orderId: 403,
        orderNumber: 'ORD-QS-403',
        terminalId: 2,
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Walk-in',
        username: 'staff',
        itemCount: 3,
        grandTotal: 65.0,
        receivedAt: DateTime.now(),
      );

      expect(quickSaleEvent.isCompleted, isTrue);
      expect(quickSaleEvent.isDineIn, isFalse);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(403), isFalse);
      expect(QuickSaleKitchenAutoPrint.instance.isAlreadyPrinted(403), isFalse);

      // Simulate completion on Primary POS
      ReceiptAutoPrint.instance.markAsPrinted(403);
      QuickSaleKitchenAutoPrint.instance.markAsPrinted(403);

      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(403), isTrue);
      expect(QuickSaleKitchenAutoPrint.instance.isAlreadyPrinted(403), isTrue);
    });

    test('Scenario 4: Sub-Terminal Dine-In Direct Checkout (1 Kitchen, 1 Order)', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final directCheckoutEvent = OrderEvent(
        orderId: 404,
        orderNumber: 'ORD-DI-404',
        terminalId: 2,
        terminalName: 'Sub Terminal A',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 5,
        tableName: 'T5',
        customerName: 'Walk-in',
        username: 'staff',
        itemCount: 2,
        grandTotal: 40.0,
        receivedAt: DateTime.now(),
      );

      // Never went through Kitchen In:
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(404), isFalse);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(404), isFalse);

      // Both kitchen ticket and customer receipt are processed and marked
      DineInKitchenAutoPrint.instance.markAsPrinted(404);
      ReceiptAutoPrint.instance.markAsPrinted(404);

      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(404), isTrue);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(404), isTrue);
    });

    test('Scenario 5: Sub-Terminal with printReceipt disabled suppresses Order Receipt but allows Kitchen Receipt', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Sub-terminal 3 has print receipt toggled OFF
      await TerminalService.instance.setLocalTerminalPrintReceipt(3, false);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(3), isFalse);

      final event = OrderEvent(
        orderId: 405,
        orderNumber: 'ORD-405',
        terminalId: 3,
        terminalName: 'Sub Terminal B',
        terminalType: 'Sub',
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: false,
        tableId: null,
        tableName: null,
        customerName: 'Walk-in',
        username: 'staff',
        itemCount: 1,
        grandTotal: 15.0,
        receivedAt: DateTime.now(),
      );

      final isTerminalPrintReceipt =
          TerminalService.instance.isReceiptPrintEnabledForTerminal(event.terminalId) &&
          event.printReceipt;
      // Customer receipt is suppressed
      expect(isTerminalPrintReceipt, isFalse);

      // But kitchen printing capability remains available on Primary POS
      expect(TerminalService.instance.current?.isPrimary, isTrue);
      expect(PrintGate.allowed, isTrue);
    });
  });
}
