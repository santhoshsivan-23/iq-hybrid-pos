import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/printing/esc_pos.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/utils/kitchen_delta.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Kitchen In Void and New Item Printing & KDS Logic', () {
    test('1. First Send: 2 products added to an order triggers full Kitchen In ticket', () async {
      final initialItems = [
        {'product_id': 101, 'product_name': 'Cheeseburger', 'price': 12.00, 'quantity': 2},
        {'product_id': 102, 'product_name': 'French Fries', 'price': 4.50, 'quantity': 1},
      ];

      final delta = KitchenDelta.fromResponse({
        'batch_id': 1,
        'new_items': initialItems,
        'void_items': [],
        'first_send': true,
      });

      expect(delta.isFirstSend, isTrue);
      expect(delta.newItems.length, equals(2));
      expect(delta.voidItems.isEmpty, isTrue);
      expect(delta.newItems[0].productName, equals('Cheeseburger'));
      expect(delta.newItems[0].quantity, equals(2));
      expect(delta.newItems[1].productName, equals('French Fries'));
      expect(delta.newItems[1].quantity, equals(1));

      // ESC/POS print: first send should NOT have amendment headings
      final receipt = ReceiptData(
        businessName: 'IQ Restaurant',
        order: ReceiptOrder(
          orderNumber: 'DI-261023-001',
          orderType: 'DineIn',
          tableName: 'Table 5',
          createdAt: DateTime(2026, 10, 23, 12, 0),
        ),
        items: delta.newItems.map((i) => ReceiptItem(
          cartItemId: i.productId ?? 0,
          name: i.productName,
          lineTotal: i.price * i.quantity,
          quantity: i.quantity,
        )).toList(),
        voidedItems: const [],
        kitchenAmendment: false,
      );

      final buffer = await buildKitchenTicketBuffer(receipt);
      final printedText = latin1.decode(buffer);

      expect(printedText, contains('Table 5'));
      expect(printedText, contains('2 x Cheeseburger'));
      expect(printedText, contains('1 x French Fries'));
      expect(printedText, isNot(contains('VOID')));
      expect(printedText, isNot(contains('NEW PRODUCTS')));
    });

    test('2. Voided Products: removing a product and triggering Kitchen In prints VOIDED status', () async {
      // Order previously sent: Cheeseburger x 2, French Fries x 1
      // French Fries is removed, so current cart has: Cheeseburger x 2
      final voidedLines = [
        {'product_id': 102, 'product_name': 'French Fries', 'price': 4.50, 'quantity': 1},
      ];

      final delta = KitchenDelta.fromResponse({
        'batch_id': 2,
        'new_items': [],
        'void_items': voidedLines,
        'first_send': false,
      });

      expect(delta.isFirstSend, isFalse);
      expect(delta.newItems.isEmpty, isTrue);
      expect(delta.voidItems.length, equals(1));
      expect(delta.voidItems[0].productName, equals('French Fries'));
      expect(delta.voidItems[0].quantity, equals(1));

      // ESC/POS print: amendment ticket with VOID heading and [VOIDED] status
      final receipt = ReceiptData(
        businessName: 'IQ Restaurant',
        order: ReceiptOrder(
          orderNumber: 'DI-261023-001',
          orderType: 'DineIn',
          tableName: 'Table 5',
          createdAt: DateTime(2026, 10, 23, 12, 5),
        ),
        items: const [],
        voidedItems: delta.voidItems.map((i) => ReceiptItem(
          cartItemId: i.productId ?? 0,
          name: i.productName,
          lineTotal: i.price * i.quantity,
          quantity: i.quantity,
        )).toList(),
        kitchenAmendment: true,
      );

      final buffer = await buildKitchenTicketBuffer(receipt);
      final printedText = latin1.decode(buffer);

      expect(printedText, contains(kitchenVoidHeading)); // 'VOID'
      expect(printedText, contains('1 x French Fries [VOIDED]'));
      expect(printedText, isNot(contains(kitchenNewItemsHeading))); // No new items heading
    });

    test('3. Quantity Reduction: reducing quantity produces void delta and updates ticket', () async {
      // Order previously sent: Cheeseburger x 3
      // Quantity reduced to 1 -> delta should have Cheeseburger x 2 voided
      final voidedLines = [
        {'product_id': 101, 'product_name': 'Cheeseburger', 'price': 12.00, 'quantity': 2},
      ];

      final delta = KitchenDelta.fromResponse({
        'batch_id': 3,
        'new_items': [],
        'void_items': voidedLines,
        'first_send': false,
      });

      expect(delta.voidItems.length, equals(1));
      expect(delta.voidItems[0].productName, equals('Cheeseburger'));
      expect(delta.voidItems[0].quantity, equals(2));

      // ESC/POS print verifies 2 x Cheeseburger [VOIDED]
      final receipt = ReceiptData(
        businessName: 'IQ Restaurant',
        order: ReceiptOrder(
          orderNumber: 'DI-261023-001',
          orderType: 'DineIn',
          tableName: 'Table 5',
          createdAt: DateTime(2026, 10, 23, 12, 10),
        ),
        items: const [],
        voidedItems: delta.voidItems.map((i) => ReceiptItem(
          cartItemId: i.productId ?? 0,
          name: i.productName,
          lineTotal: i.price * i.quantity,
          quantity: i.quantity,
        )).toList(),
        kitchenAmendment: true,
      );

      final buffer = await buildKitchenTicketBuffer(receipt);
      final printedText = latin1.decode(buffer);

      expect(printedText, contains('2 x Cheeseburger [VOIDED]'));
    });

    test('4. Multiple Changes: 2 products voided and 4 new products added', () async {
      // 2 products voided
      final voidedLines = [
        {'product_id': 101, 'product_name': 'Cheeseburger', 'price': 12.00, 'quantity': 1},
        {'product_id': 102, 'product_name': 'French Fries', 'price': 4.50, 'quantity': 1},
      ];

      // 4 new products added
      final newLines = [
        {'product_id': 201, 'product_name': 'Margherita Pizza', 'price': 16.00, 'quantity': 1},
        {'product_id': 202, 'product_name': 'Caesar Salad', 'price': 9.00, 'quantity': 1},
        {'product_id': 203, 'product_name': 'Sparkling Water', 'price': 3.50, 'quantity': 2},
        {'product_id': 204, 'product_name': 'Chocolate Lava Cake', 'price': 8.00, 'quantity': 1},
      ];

      final delta = KitchenDelta.fromResponse({
        'batch_id': 4,
        'new_items': newLines,
        'void_items': voidedLines,
        'first_send': false,
      });

      expect(delta.voidItems.length, equals(2));
      expect(delta.newItems.length, equals(4));

      final receipt = ReceiptData(
        businessName: 'IQ Restaurant',
        order: ReceiptOrder(
          orderNumber: 'DI-261023-001',
          orderType: 'DineIn',
          tableName: 'Table 5',
          createdAt: DateTime(2026, 10, 23, 12, 15),
        ),
        items: delta.newItems.map((i) => ReceiptItem(
          cartItemId: i.productId ?? 0,
          name: i.productName,
          lineTotal: i.price * i.quantity,
          quantity: i.quantity,
        )).toList(),
        voidedItems: delta.voidItems.map((i) => ReceiptItem(
          cartItemId: i.productId ?? 0,
          name: i.productName,
          lineTotal: i.price * i.quantity,
          quantity: i.quantity,
        )).toList(),
        kitchenAmendment: true,
      );

      final buffer = await buildKitchenTicketBuffer(receipt);
      final printedText = latin1.decode(buffer);

      // Verify VOID section
      expect(printedText, contains(kitchenVoidHeading));
      expect(printedText, contains('1 x Cheeseburger [VOIDED]'));
      expect(printedText, contains('1 x French Fries [VOIDED]'));

      // Verify NEW PRODUCTS section
      expect(printedText, contains(kitchenNewItemsHeading));
      expect(printedText, contains('1 x Margherita Pizza'));
      expect(printedText, contains('1 x Caesar Salad'));
      expect(printedText, contains('2 x Sparkling Water'));
      expect(printedText, contains('1 x Chocolate Lava Cake'));
    });

    test('5. kitchenSentFromOrder accurately accounts for printed batches and void deductions', () {
      final orderWithBatches = {
        'id': 501,
        'order_status': 'KitchenIn',
        'kitchen_batches': [
          {
            'batch_id': 1,
            'printed': true,
            'new_items': [
              {'product_id': 101, 'product_name': 'Burger', 'price': 10.0, 'quantity': 2},
              {'product_id': 102, 'product_name': 'Fries', 'price': 5.0, 'quantity': 1},
            ],
            'void_items': [],
          },
          {
            'batch_id': 2,
            'printed': true,
            'new_items': [
              {'product_id': 103, 'product_name': 'Cola', 'price': 3.0, 'quantity': 1},
            ],
            'void_items': [
              {'product_id': 102, 'product_name': 'Fries', 'price': 5.0, 'quantity': 1},
            ],
          },
        ],
      };

      final sentMap = kitchenSentFromOrder(orderWithBatches);

      final burgerKey = kitchenItemKey(101, 'Burger', 10.0);
      final friesKey  = kitchenItemKey(102, 'Fries', 5.0);
      final colaKey   = kitchenItemKey(103, 'Cola', 3.0);

      expect(sentMap[burgerKey], equals(2));
      // Fries was voided, so it should not be in the sentMap (or <= 0)
      expect(sentMap[friesKey] ?? 0, equals(0));
      expect(sentMap[colaKey], equals(1));
    });

    test('6. SocketService exposes onTicketUpdated stream for live KDS/ODS updates', () async {
      final socketService = SocketService.instance;
      expect(socketService.onTicketUpdated, isNotNull);

      KitchenTicketEvent? receivedEvent;
      final sub = socketService.onTicketUpdated.listen((event) {
        receivedEvent = event;
      });

      final testEvent = KitchenTicketEvent.fromJson({
        'ticket_id': 701,
        'order_id': 501,
        'order_number': 'DI-261023-001',
        'order_type': 'DineIn',
        'table_id': 5,
        'table_name': 'Table 5',
        'kitchen_ticket_status': 'KitchenIn',
      });

      expect(testEvent.ticketId, equals(701));
      expect(testEvent.orderId, equals(501));
      expect(testEvent.isDineIn, isTrue);

      await sub.cancel();
      expect(receivedEvent, isNull);
    });
  });
}
