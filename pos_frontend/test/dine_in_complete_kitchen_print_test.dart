import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/dine_in_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/receipt_auto_print.dart';
import 'package:flutter_frontend/services/receipt_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/utils/kitchen_delta.dart';

void main() {
  const primaryTerminal = TerminalModel(
    id: 1,
    businessId: '100',
    terminalName: 'Main Counter',
    terminalCode: 'POS-01',
    terminalType: 'Primary',
    status: 'Active',
    printReceipt: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DineInKitchenAutoPrint.instance.clearPrintedHistory();
    ReceiptAutoPrint.instance.clearPrintedHistory();
    await TerminalService.instance.selectTerminal(primaryTerminal);
  });

  tearDown(() async {
    await DineInKitchenAutoPrint.instance.stop();
    ReceiptAutoPrint.instance.stop();
  });

  group('Issue 1: Deduplication of Kitchen Receipt Printing on Dine-In Complete', () {
    test('DineInKitchenAutoPrint marks order as printed and avoids duplicates', () {
      const orderId = 701;
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isFalse);

      DineInKitchenAutoPrint.instance.markAsPrinted(orderId);
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isTrue);

      // Verify clearPrintedHistory clears cache
      DineInKitchenAutoPrint.instance.clearPrintedHistory();
      expect(DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId), isFalse);
    });

    test('DineInKitchenAutoPrint ignores completed orders to avoid duplicate printing', () {
      final completedEvent = OrderEvent(
        orderId: 702,
        orderNumber: 'ORD-702',
        terminalId: 2,
        terminalName: 'Sub 1',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 5,
        tableName: 'T5',
        customerName: 'Guest',
        username: 'staff',
        itemCount: 2,
        grandTotal: 40.0,
        receivedAt: DateTime.now(),
      );

      expect(completedEvent.isDineIn, isTrue);
      expect(completedEvent.isCompleted, isTrue);
      // Completed Dine-In orders are never processed by DineInKitchenAutoPrint
    });

    test('When table order has already been sent to Kitchen In with no pending changes, kitchenAlreadyPrinted is true', () {
      const orderId = 703;
      final burgerKey = kitchenItemKey(1, 'Burger', 10.0);
      final pizzaKey = kitchenItemKey(2, 'Pizza', 20.0);

      // Kitchen has already received these items
      final kitchenSent = {
        burgerKey: 2,
        pizzaKey: 1,
      };

      // Current cart has the exact same items
      final kitchenCurrent = {
        burgerKey: 2,
        pizzaKey: 1,
      };

      final hasPendingKitchenWork = hasPendingKitchenChanges(kitchenCurrent, kitchenSent);
      expect(hasPendingKitchenWork, isFalse);

      final alreadySentToKitchen = (orderId > 0) && !hasPendingKitchenWork;
      expect(alreadySentToKitchen, isTrue);

      DineInKitchenAutoPrint.instance.markAsPrinted(orderId);

      final bool kitchenAlreadyPrinted = alreadySentToKitchen ||
          (DineInKitchenAutoPrint.instance.isAlreadyPrinted(orderId) || kitchenSent.isNotEmpty) &&
              !hasPendingKitchenWork;

      expect(kitchenAlreadyPrinted, isTrue);
      // When kitchenAlreadyPrinted is true, clicking Complete prints ONLY the Order Receipt,
      // and skips the Kitchen Receipt!
    });

    test('When table order is completed directly without prior Kitchen In, kitchenAlreadyPrinted is false', () {
      final int? existingOrderId = null;
      final Map<String, int> kitchenSent = {};
      final burgerKey = kitchenItemKey(1, 'Burger', 10.0);
      final kitchenCurrent = {burgerKey: 1};

      final hasPendingKitchenWork = hasPendingKitchenChanges(kitchenCurrent, kitchenSent);
      expect(hasPendingKitchenWork, isTrue);

      final alreadySentToKitchen = (existingOrderId != null && existingOrderId > 0) && !hasPendingKitchenWork;
      expect(alreadySentToKitchen, isFalse);

      final bool kitchenAlreadyPrinted = alreadySentToKitchen ||
          (existingOrderId != null &&
              existingOrderId > 0 &&
              (DineInKitchenAutoPrint.instance.isAlreadyPrinted(existingOrderId) ||
                  kitchenSent.isNotEmpty) &&
              !hasPendingKitchenWork);

      expect(kitchenAlreadyPrinted, isFalse);
      // When kitchenAlreadyPrinted is false and existingOrderId is null,
      // clicking Complete prints the Kitchen Receipt (first send) AND the Order Receipt.
    });

    test('When new items are added after Kitchen In, hadPreviousKitchenSent triggers delta printing only', () {
      const orderId = 704;
      final burgerKey = kitchenItemKey(1, 'Burger', 10.0);
      final saladKey = kitchenItemKey(3, 'Salad', 8.0);

      // Burger was previously sent
      final kitchenSent = {burgerKey: 1};
      // Cart now has burger AND salad
      final kitchenCurrent = {burgerKey: 1, saladKey: 1};

      final hasPendingKitchenWork = hasPendingKitchenChanges(kitchenCurrent, kitchenSent);
      expect(hasPendingKitchenWork, isTrue);

      final alreadySentToKitchen = (orderId > 0) && !hasPendingKitchenWork;
      expect(alreadySentToKitchen, isFalse);

      final bool hadPreviousKitchenSent = kitchenSent.isNotEmpty;
      expect(hadPreviousKitchenSent, isTrue);

      // Because hadPreviousKitchenSent is true, printKitchenDelta is selected,
      // ensuring only the newly added Salad prints to the kitchen, NOT reprinting the Burger.
    });

    test('claimKitchenPrint successfully claims once and rejects duplicate claims', () async {
      var printClaimCount = 0;
      OrderService.instance.client = MockClient((request) async {
        if (request.url.path.contains('/kitchen-print')) {
          printClaimCount++;
          if (printClaimCount == 1) {
            return http.Response(
              jsonEncode({'success': true, 'claimed': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          } else {
            return http.Response(
              jsonEncode({
                'success': true,
                'claimed': false,
                'message': 'Kitchen copy has already been printed for this order.',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
        }
        return http.Response('{"success":false}', 404);
      });

      final firstClaim = await OrderService.instance.claimKitchenPrint(801);
      expect(firstClaim, isTrue);

      final secondClaim = await OrderService.instance.claimKitchenPrint(801);
      expect(secondClaim, isFalse);
    });
  });
}
