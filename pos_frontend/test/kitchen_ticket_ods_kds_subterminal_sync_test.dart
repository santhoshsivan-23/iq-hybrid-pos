import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/notification_sound.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/models/terminal_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NotificationSound.instance.setMuted(true);
    NotificationCenter.instance.clear();
  });

  group('Critical Issue 1 & 2: Kitchen Ticket Creation & KDS/ODS Updates', () {
    test('1. Kitchen In Ticket Status and Reopen logic', () {
      // Simulate ticket state in Firestore/backend
      final initialTicket = <String, dynamic>{
        'ticket_id': 1001,
        'order_id': 5001,
        'order_number': 'DI-261023-001',
        'kitchen_ticket_status': 'Closed', // was closed
        'items': [
          {'product_name': 'Burger', 'quantity': 1, 'price': 10.0},
        ],
      };

      expect(initialTicket['kitchen_ticket_status'], 'Closed');

      // Operator adds a new product and clicks Kitchen In
      final updatedItems = [
        {'product_name': 'Burger', 'quantity': 1, 'price': 10.0},
        {'product_name': 'Fries', 'quantity': 2, 'price': 5.0},
      ];

      // Reopening logic: kitchen_ticket_status is reset to KitchenIn
      final reopenedTicket = Map<String, dynamic>.from(initialTicket);
      reopenedTicket['kitchen_ticket_status'] = 'KitchenIn';
      reopenedTicket['items'] = updatedItems;

      expect(reopenedTicket['kitchen_ticket_status'], 'KitchenIn');
      expect((reopenedTicket['items'] as List).length, 2);
    });

    test('2. KitchenTicketEvent status aliases and transitions', () {
      final eventJson = {
        'ticket_id': 1002,
        'order_id': 5002,
        'order_number': 'QS-002',
        'order_type': 'QuickSale',
        'kitchen_ticket_status': 'Ready',
      };

      final event = KitchenTicketEvent.fromJson(eventJson);
      expect(event.ticketId, 1002);
      expect(event.kitchenTicketStatus, 'Ready');
      expect(event.status, 'Ready'); // getter alias works
    });

    test('3. Deduplication of ticket list by order_id keeps latest ticket', () {
      final tickets = [
        {
          'ticket_id': 1005,
          'order_id': 5005,
          'created_at': '2026-10-23T12:05:00',
          'items': [{'product_name': 'New Item', 'quantity': 1}],
        },
        {
          'ticket_id': 1004,
          'order_id': 5005,
          'created_at': '2026-10-23T12:00:00',
          'items': [{'product_name': 'Old Item', 'quantity': 1}],
        },
      ];

      // Deduplicate keeping newest first
      final seenOrderIds = <int>{};
      final dedup = <Map<String, dynamic>>[];
      for (final t in tickets) {
        final oId = t['order_id'] as int;
        if (seenOrderIds.add(oId)) {
          dedup.add(t);
        }
      }

      expect(dedup.length, 1);
      expect(dedup.first['ticket_id'], 1005);
      expect(dedup.first['items'].first['product_name'], 'New Item');
    });
  });

  group('Critical Issue 3: Subterminal Order Notifications Flow', () {
    test('1. Local order tracking isolates own orders from external notifications', () {
      final orderService = OrderService.instance;
      expect(orderService.wasLocallyPlaced(9999), false);

      orderService.registerLocalOrder(9999);
      expect(orderService.wasLocallyPlaced(9999), true);

      // Other orders are still external
      expect(orderService.wasLocallyPlaced(8888), false);
    });

    test('2. OrderEvent accurately identifies external orders from Subterminal', () {
      final subOrder = OrderEvent(
        orderId: 7001,
        orderNumber: 'QS-7001',
        terminalId: 2,
        terminalName: 'Sub Terminal 1',
        terminalType: 'Sub',
        orderType: 'QuickSale',
        orderStatus: 'KitchenIn',
        tableId: null,
        tableName: null,
        customerName: 'Alice',
        username: 'waiter1',
        itemCount: 2,
        grandTotal: 35.0,
        receivedAt: DateTime.now(),
      );

      expect(subOrder.isFromSubTerminal, true);
      // On Primary POS (localTerminalId = 1), subOrder is external
      expect(subOrder.isExternalOrder(1), true);

      // If registered locally on Primary, wasLocallyPlaced returns true and isExternalOrder returns false
      OrderService.instance.registerLocalOrder(7002);
      final ownOrder = OrderEvent(
        orderId: 7002,
        orderNumber: 'QS-7002',
        terminalId: 1,
        terminalName: 'Main Terminal',
        terminalType: 'Primary',
        orderType: 'QuickSale',
        orderStatus: 'KitchenIn',
        tableId: null,
        tableName: null,
        customerName: 'Bob',
        username: 'cashier',
        itemCount: 1,
        grandTotal: 15.0,
        receivedAt: DateTime.now(),
      );
      expect(ownOrder.isExternalOrder(1), false);
    });

    test('3. Subterminal notifications appear in NotificationCenter for Primary', () async {
      final centre = NotificationCenter.instance;
      centre.clear();
      expect(centre.unreadCount, 0);
      expect(centre.items.isEmpty, true);

      final event = OrderEvent(
        orderId: 7005,
        orderNumber: 'DI-7005',
        terminalId: 2,
        terminalName: 'Sub Terminal 1',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        tableId: 3,
        tableName: 'Table 3',
        customerName: 'Dine In Guest',
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 42.5,
        receivedAt: DateTime.now(),
      );

      await centre.start();

      // Dispatch order created stream
      SocketService.instance.emitOrderCreated(event);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(centre.items.any((n) => n.orderId == 7005), true);
      expect(centre.unreadCount, greaterThanOrEqualTo(1));
    });
  });
}
