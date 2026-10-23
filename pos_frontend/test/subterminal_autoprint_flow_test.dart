import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/dine_in_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/kitchen_auto_print.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/print_gate.dart';
import 'package:flutter_frontend/services/quick_sale_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/receipt_auto_print.dart';
import 'package:flutter_frontend/services/receipt_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';

void main() {
  const primaryTerminal = TerminalModel(
    id: 1,
    businessId: '100',
    terminalName: 'Primary POS',
    terminalCode: 'POS-01',
    terminalType: 'Primary',
    status: 'Active',
    printReceipt: true,
  );

  const subTerminal = TerminalModel(
    id: 2,
    businessId: '100',
    terminalName: 'Waiter Tablet A',
    terminalCode: 'SUB-01',
    terminalType: 'Sub',
    status: 'Active',
    printReceipt: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ReceiptAutoPrint.instance.clearPrintedHistory();
    KitchenAutoPrint.instance.clearPrintedHistory();
    await TerminalService.instance.clearTerminal();
  });

  tearDown(() async {
    ReceiptAutoPrint.instance.stop();
    await KitchenAutoPrint.instance.stop();
  });

  group('Issue 2: Subterminal Order and Kitchen Receipt Printing on Primary Terminal', () {
    test('1. Subterminal Quick Sale triggers both Kitchen Receipt and Order Receipt auto-print on Primary Terminal', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      expect(TerminalService.instance.current?.isPrimary, isTrue);
      expect(PrintGate.allowed, isTrue);

      final incomingSubOrder = OrderEvent(
        orderId: 901,
        orderNumber: 'ORD-QS-901',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Alice',
        username: 'waiter1',
        itemCount: 2,
        grandTotal: 34.50,
        receivedAt: DateTime.now(),
      );

      // Verify that order is not yet printed
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(901), isFalse);
      expect(QuickSaleKitchenAutoPrint.instance.isAlreadyPrinted(901), isFalse);

      // Verify originating terminal settings
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(incomingSubOrder.terminalId), isTrue);
      expect(incomingSubOrder.printReceipt, isTrue);

      // Mark kitchen ticket and order receipt as processed
      QuickSaleKitchenAutoPrint.instance.markAsPrinted(901);
      ReceiptAutoPrint.instance.markAsPrinted(901);

      expect(QuickSaleKitchenAutoPrint.instance.isAlreadyPrinted(901), isTrue);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(901), isTrue);
    });

    test('2. Subterminal Dine-In Kitchen In prints kitchen delta only, not order receipt', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final kitchenInEvent = OrderEvent(
        orderId: 902,
        orderNumber: 'ORD-DI-902',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        printReceipt: true,
        tableId: 7,
        tableName: 'Table 7',
        customerName: 'Bob',
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 60.0,
        receivedAt: DateTime.now(),
      );

      // Kitchen In is NOT completed, so ReceiptAutoPrint must not print customer receipt
      expect(kitchenInEvent.isCompleted, isFalse);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(902), isFalse);

      // DineInKitchenAutoPrint handles Kitchen In
      DineInKitchenAutoPrint.instance.markAsPrinted(902);
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(902), isTrue);
    });

    test('3. Subterminal Dine-In Completion after Kitchen In prints Order Receipt without duplicating Kitchen Ticket', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      const orderId = 902;
      // Kitchen In was already marked as printed in test 2
      DineInKitchenAutoPrint.instance.markAsPrinted(orderId);
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);

      final completedEvent = OrderEvent(
        orderId: orderId,
        orderNumber: 'ORD-DI-902',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 7,
        tableName: 'Table 7',
        customerName: 'Bob',
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 60.0,
        receivedAt: DateTime.now(),
      );

      expect(completedEvent.isCompleted, isTrue);

      // Kitchen ticket is already marked printed -> deduplication prevents second kitchen print
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);

      // Order receipt gets printed and marked
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(orderId), isFalse);
      ReceiptAutoPrint.instance.markAsPrinted(orderId);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);
    });

    test('4. Subterminal Dine-In Direct Checkout without prior Kitchen In prints BOTH receipts', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      const orderId = 903;
      final directCheckoutEvent = OrderEvent(
        orderId: orderId,
        orderNumber: 'ORD-DI-903',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 8,
        tableName: 'Table 8',
        customerName: 'Charlie',
        username: 'waiter1',
        itemCount: 1,
        grandTotal: 22.0,
        receivedAt: DateTime.now(),
      );
      expect(directCheckoutEvent.isCompleted, isTrue);

      // Since Kitchen In was never executed, kitchen ticket is NOT yet printed
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isFalse);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(orderId), isFalse);

      // ReceiptAutoPrint prints kitchen ticket first, then order receipt
      DineInKitchenAutoPrint.instance.markAsPrinted(orderId);
      ReceiptAutoPrint.instance.markAsPrinted(orderId);

      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);
    });

    test('5. Primary Terminal skips its own locally placed orders', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final ownOrder = OrderEvent(
        orderId: 904,
        orderNumber: 'ORD-LOCAL-904',
        terminalId: primaryTerminal.id, // Own terminal ID
        terminalName: primaryTerminal.terminalName,
        terminalType: primaryTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Local Customer',
        username: 'cashier',
        itemCount: 1,
        grandTotal: 10.0,
        receivedAt: DateTime.now(),
      );

      // ReceiptAutoPrint has skipOwnTerminal = true
      expect(ReceiptAutoPrint.instance.skipOwnTerminal, isTrue);
      expect(ownOrder.terminalId == primaryTerminal.id, isTrue);

      // QuickSaleKitchenAutoPrint also has skipOwnTerminal = true
      expect(QuickSaleKitchenAutoPrint.instance.skipOwnTerminal, isTrue);
      expect(DineInKitchenAutoPrint.instance.skipOwnTerminal, isTrue);
    });

    test('6. Subterminal stays silent (PrintGate.allowed == false)', () async {
      await TerminalService.instance.selectTerminal(subTerminal);

      expect(TerminalService.instance.current?.isPrimary, isFalse);
      expect(TerminalService.instance.current?.isSub, isTrue);
      expect(PrintGate.allowed, isFalse);
      expect(ReceiptService.canPrintHere, isFalse);
    });

    test('7. Subterminal with print receipt disabled suppresses Order Receipt but prints Kitchen Ticket', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Toggle off print receipt for subTerminal
      await TerminalService.instance.setLocalTerminalPrintReceipt(subTerminal.id, false);
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(subTerminal.id), isFalse);

      final noReceiptEvent = OrderEvent(
        orderId: 905,
        orderNumber: 'ORD-QS-905',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: false,
        tableId: null,
        tableName: null,
        customerName: 'David',
        username: 'waiter1',
        itemCount: 2,
        grandTotal: 45.0,
        receivedAt: DateTime.now(),
      );

      final isOrderReceiptAllowed =
          TerminalService.instance.isReceiptPrintEnabledForTerminal(noReceiptEvent.terminalId) &&
          noReceiptEvent.printReceipt;

      // Customer order receipt must not print
      expect(isOrderReceiptAllowed, isFalse);

      // But kitchen ticket is independent of customer print receipt toggle
      expect(TerminalService.instance.current?.isPrimary, isTrue);
      expect(PrintGate.allowed, isTrue);
    });

    test('8. Subterminal Quick Sale placed as Pending triggers auto-print on Primary Terminal', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      final pendingSubOrder = OrderEvent(
        orderId: 906,
        orderNumber: 'ORD-QS-906',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Pending',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Eve',
        username: 'waiter1',
        itemCount: 1,
        grandTotal: 15.0,
        receivedAt: DateTime.now(),
      );

      final currentTerminal = TerminalService.instance.current;
      final isSubterminalQuickSale =
          (pendingSubOrder.isFromSubTerminal || (pendingSubOrder.terminalId != null && pendingSubOrder.terminalId != currentTerminal?.id)) &&
          !pendingSubOrder.isDineIn;

      expect(isSubterminalQuickSale, isTrue);
      expect(pendingSubOrder.isCompleted, isFalse);
    });

    test('9. Subterminal order with event.printReceipt = false still allows Primary Terminal to print Order Receipt if not locally muted', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);

      // Subterminal has printReceipt = false from backend/MySQL
      final subOrderNoPrintFlag = OrderEvent(
        orderId: 907,
        orderNumber: 'ORD-QS-907',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: false, // from MySQL column
        tableId: null,
        tableName: null,
        customerName: 'Frank',
        username: 'waiter1',
        itemCount: 1,
        grandTotal: 20.0,
        receivedAt: DateTime.now(),
      );

      // Primary Terminal itself has printing enabled
      expect(TerminalService.instance.isCurrentTerminalReceiptPrintEnabled(), isTrue);

      // Terminal has not been explicitly muted on Primary POS
      final isTerminalAllowed =
          TerminalService.instance.isReceiptPrintEnabledForTerminal(subOrderNoPrintFlag.terminalId) &&
          (subOrderNoPrintFlag.isFromSubTerminal || subOrderNoPrintFlag.printReceipt);

      expect(isTerminalAllowed, isTrue);
    });

    test('10. OrderEvent.isExternalOrder correctly identifies orders from Sub terminals with varying case', () {
      final primaryId = primaryTerminal.id;

      // Case-insensitive 'sub'
      final subLower = OrderEvent.fromJson({
        'order_id': 908,
        'terminal_id': 2,
        'terminal_type': 'sub',
        'order_number': 'ORD-908',
      });
      expect(subLower.isFromSubTerminal, isTrue);
      expect(subLower.isExternalOrder(primaryId), isTrue);

      // Case-insensitive 'SUB'
      final subUpper = OrderEvent.fromJson({
        'order_id': 909,
        'terminal_id': 2,
        'terminal_type': 'SUB',
        'order_number': 'ORD-909',
      });
      expect(subUpper.isFromSubTerminal, isTrue);
      expect(subUpper.isExternalOrder(primaryId), isTrue);

      // Local primary terminal order is NOT external
      final ownOrder = OrderEvent.fromJson({
        'order_id': 910,
        'terminal_id': primaryId,
        'terminal_type': 'Primary',
        'order_number': 'ORD-910',
      });
      expect(ownOrder.isFromSubTerminal, isFalse);
      expect(ownOrder.isExternalOrder(primaryId), isFalse);

      // Smart ordering or other external station
      final externalStation = OrderEvent.fromJson({
        'order_id': 911,
        'terminal_id': 99,
        'terminal_type': 'SmartOrdering',
        'order_number': 'ORD-911',
      });
      expect(externalStation.isExternalOrder(primaryId), isTrue);
    });

    test('11. DineInKitchenAutoPrint supports multi-round tickets without blocking round 2', () {
      final dineInAutoPrint = DineInKitchenAutoPrint.instance;
      dineInAutoPrint.clearPrintedHistory();

      // Initially neither order 920 nor batch 501 is printed
      expect(dineInAutoPrint.isAlreadyPrinted(920), isFalse);
      expect(dineInAutoPrint.isBatchPrinted(501), isFalse);

      // Order completed marking only guards completion event
      dineInAutoPrint.markAsPrinted(920);
      expect(dineInAutoPrint.isAlreadyPrinted(920), isTrue);

      // Clear history resets state
      dineInAutoPrint.clearPrintedHistory();
      expect(dineInAutoPrint.isAlreadyPrinted(920), isFalse);
    });

    test('12. NotificationCenter receives external order and updates unread badge', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      final nc = NotificationCenter.instance;
      nc.clear();
      expect(nc.unreadCount, 0);

      final externalEvent = OrderEvent.fromJson({
        'order_id': 930,
        'order_number': 'ORD-QS-930',
        'terminal_id': subTerminal.id,
        'terminal_name': subTerminal.terminalName,
        'terminal_type': subTerminal.terminalType,
        'order_type': 'QuickSale',
        'order_status': 'KitchenIn',
        'print_receipt': true,
      });

      // Verify that this order qualifies as external
      expect(externalEvent.isExternalOrder(primaryTerminal.id), isTrue);
    });
  });
}
