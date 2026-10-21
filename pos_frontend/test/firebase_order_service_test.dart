import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/utils/kitchen_delta.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4: OrderEvent Model Tests', () {
    test('OrderEvent deserializes snake_case payload correctly', () {
      final json = {
        'order_id': 1001,
        'order_number': 'DI-260315-001',
        'terminal_id': 2,
        'terminal_name': 'Floor Handheld 1',
        'terminal_type': 'Sub',
        'order_type': 'DineIn',
        'order_status': 'KitchenIn',
        'print_receipt': true,
        'table_id': 15,
        'table_name': 'Table 15',
        'customer_name': 'Alice Smith',
        'username': 'waiter1',
        'item_count': 4,
        'grand_total': 58.50,
      };

      final event = OrderEvent.fromJson(json);

      expect(event.orderId, equals(1001));
      expect(event.orderNumber, equals('DI-260315-001'));
      expect(event.terminalId, equals(2));
      expect(event.terminalName, equals('Floor Handheld 1'));
      expect(event.terminalType, equals('Sub'));
      expect(event.orderType, equals('DineIn'));
      expect(event.orderStatus, equals('KitchenIn'));
      expect(event.printReceipt, isTrue);
      expect(event.tableId, equals(15));
      expect(event.tableName, equals('Table 15'));
      expect(event.customerName, equals('Alice Smith'));
      expect(event.username, equals('waiter1'));
      expect(event.itemCount, equals(4));
      expect(event.grandTotal, equals(58.50));
      expect(event.isDineIn, isTrue);
      expect(event.isCompleted, isFalse);
      expect(event.isFromSubTerminal, isTrue);
      expect(event.subjectLabel, equals('Table 15'));
    });

    test('OrderEvent deserializes camelCase Firestore payload correctly', () {
      final json = {
        'orderId': 2002,
        'orderNumber': 'QS-260315-002',
        'terminalId': 1,
        'terminalName': 'Counter POS',
        'terminalType': 'Primary',
        'orderType': 'QuickSale',
        'orderStatus': 'Completed',
        'printReceipt': false,
        'tableId': null,
        'tableName': null,
        'customerName': 'Bob Jones',
        'username': 'cashier',
        'itemCount': 2,
        'grandTotal': 24.00,
      };

      final event = OrderEvent.fromJson(json);

      expect(event.orderId, equals(2002));
      expect(event.orderNumber, equals('QS-260315-002'));
      expect(event.terminalId, equals(1));
      expect(event.terminalName, equals('Counter POS'));
      expect(event.terminalType, equals('Primary'));
      expect(event.orderType, equals('QuickSale'));
      expect(event.orderStatus, equals('Completed'));
      expect(event.printReceipt, isFalse);
      expect(event.tableId, isNull);
      expect(event.tableName, isNull);
      expect(event.customerName, equals('Bob Jones'));
      expect(event.isDineIn, isFalse);
      expect(event.isCompleted, isTrue);
      expect(event.isFromSubTerminal, isFalse);
      expect(event.subjectLabel, equals('Bob Jones'));
    });

    test('OrderEvent subjectLabel falls back to orderNumber when table and customer are absent', () {
      final json = {
        'order_id': 3003,
        'order_number': 'QS-3003',
        'order_type': 'QuickSale',
        'order_status': 'Pending',
        'grand_total': 12.0,
      };

      final event = OrderEvent.fromJson(json);
      expect(event.subjectLabel, equals('QS-3003'));
    });
  });

  group('Phase 4: KitchenTicketEvent Model Tests', () {
    test('KitchenTicketEvent parses snake_case payload accurately', () {
      final json = {
        'ticket_id': 501,
        'order_id': 1001,
        'order_number': 'DI-260315-001',
        'order_type': 'DineIn',
        'table_id': 15,
        'table_name': 'Table 15',
        'customer_name': 'Alice Smith',
        'kitchen_ticket_status': 'KitchenIn',
      };

      final event = KitchenTicketEvent.fromJson(json);

      expect(event.ticketId, equals(501));
      expect(event.orderId, equals(1001));
      expect(event.orderNumber, equals('DI-260315-001'));
      expect(event.orderType, equals('DineIn'));
      expect(event.tableId, equals(15));
      expect(event.tableName, equals('Table 15'));
      expect(event.customerName, equals('Alice Smith'));
      expect(event.kitchenTicketStatus, equals('KitchenIn'));
      expect(event.isDineIn, isTrue);
    });

    test('KitchenTicketEvent parses camelCase payload accurately', () {
      final json = {
        'ticketId': 502,
        'orderId': 2002,
        'orderNumber': 'QS-260315-002',
        'orderType': 'QuickSale',
        'tableId': null,
        'tableName': null,
        'customerName': 'Bob Jones',
        'kitchenTicketStatus': 'Ready',
      };

      final event = KitchenTicketEvent.fromJson(json);

      expect(event.ticketId, equals(502));
      expect(event.orderId, equals(2002));
      expect(event.orderNumber, equals('QS-260315-002'));
      expect(event.orderType, equals('QuickSale'));
      expect(event.tableId, isNull);
      expect(event.tableName, isNull);
      expect(event.customerName, equals('Bob Jones'));
      expect(event.kitchenTicketStatus, equals('Ready'));
      expect(event.isDineIn, isFalse);
    });
  });

  group('Phase 4: KitchenBatch & KitchenDelta Model Tests', () {
    test('KitchenDelta parses response and reports item counts correctly', () {
      final delta = KitchenDelta.fromResponse({
        'batch_id': 88,
        'new_items': [
          {'product_name': 'Margherita Pizza', 'quantity': 2, 'price': 12.0},
          {'product_name': 'Diet Coke', 'quantity': 1, 'price': 3.0},
        ],
      });

      expect(delta.isNotEmpty, isTrue);
      expect(delta.newItems.length, equals(2));
      expect(delta.newItems[0].productName, equals('Margherita Pizza'));
      expect(delta.newItems[0].quantity, equals(2));
      expect(delta.newItems[1].productName, equals('Diet Coke'));
      expect(delta.newItems[1].quantity, equals(1));
    });

    test('KitchenDelta.empty represents zero pending lines', () {
      final empty = KitchenDelta.empty;
      expect(empty.isEmpty, isTrue);
      expect(empty.newItems, isEmpty);
      expect(empty.voidItems, isEmpty);
    });

    test('KitchenBatch binds orderId, batchId, and KitchenDelta together', () {
      final delta = KitchenDelta.fromResponse({
        'batch_id': 99,
        'new_items': [
          {'product_name': 'French Fries', 'quantity': 1, 'price': 4.5},
        ],
      });

      final batch = KitchenBatch(
        orderId: 1001,
        batchId: 99,
        delta: delta,
      );

      expect(batch.orderId, equals(1001));
      expect(batch.batchId, equals(99));
      expect(batch.delta.isNotEmpty, isTrue);
      expect(batch.delta.newItems.first.productName, equals('French Fries'));
    });
  });

  group('Phase 4: OrderService HTTP Fallback Integration Tests', () {
    late OrderService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      service = OrderService.instance;
    });

    test('placeOrder sends valid payload and handles response', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders'));
        expect(request.method, equals('POST'));

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['order_type'], equals(OrderService.typeQuickSale));
        expect(body['grand_total'], equals(35.0));

        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Order placed successfully',
            'order_id': 7701,
            'order_number': 'QS-260315-7701',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Burger', 'quantity': 2, 'unit_price': 15.0},
          {'product_id': 2, 'product_name': 'Drink', 'quantity': 1, 'unit_price': 5.0},
        ],
        subtotal: 35.0,
        discountType: 'percentage',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 0.0,
        taxAmount: 0.0,
        grandTotal: 35.0,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeQuickSale,
        paymentMethod: 'Cash',
      );
      expect(result['success'], isTrue);
      expect(result['order_id'], equals(7701));
      expect(result['order_number'], equals('QS-260315-7701'));
    });

    test('getOrders queries orders list with pagination', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders'));
        expect(request.url.queryParameters['page'], equals('1'));
        expect(request.url.queryParameters['limit'], equals('20'));
        expect(request.url.queryParameters['status'], equals('KitchenIn'));

        return http.Response(
          jsonEncode({
            'success': true,
            'orders': [
              {
                'id': 101,
                'order_number': 'QS-101',
                'order_type': 'QuickSale',
                'order_status': 'KitchenIn',
                'grand_total': 25.0,
              },
              {
                'id': 102,
                'order_number': 'DI-102',
                'order_type': 'DineIn',
                'table_name': 'Table 4',
                'order_status': 'KitchenIn',
                'grand_total': 48.0,
              },
            ],
            'pagination': {
              'total': 2,
              'page': 1,
              'limit': 20,
              'totalPages': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getOrders(page: 1, limit: 20, status: 'KitchenIn');
      expect(result['success'], isTrue);
      final orders = result['orders'] as List<dynamic>;
      expect(orders.length, equals(2));
      expect(orders.first['order_number'], equals('QS-101'));
    });

    test('getOrderById fetches specific order document', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders/101'));
        return http.Response(
          jsonEncode({
            'success': true,
            'order': {
              'id': 101,
              'order_number': 'QS-101',
              'grand_total': 25.0,
              'order_status': 'Completed',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getOrderById(101);
      expect(result['success'], isTrue);
      expect(result['order']['id'], equals(101));
      expect(result['order']['order_status'], equals('Completed'));
    });

    test('getOrderStats returns count statistics for all statuses', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders/stats'));
        return http.Response(
          jsonEncode({
            'success': true,
            'stats': {
              'all': 150,
              'completed': 120,
              'pending': 25,
              'cancelled': 5,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getOrderStats();
      expect(result['success'], isTrue);
      expect(result['stats']['all'], equals(150));
      expect(result['stats']['completed'], equals(120));
      expect(result['stats']['pending'], equals(25));
      expect(result['stats']['cancelled'], equals(5));
    });

    test('updateOrderStatus sends new status and terminal info', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders/101/status'));
        expect(request.method, equals('PUT'));

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['order_status'], equals('Completed'));

        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Order marked as Completed',
            'order_status': 'Completed',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.updateOrderStatus(101, 'Completed');
      expect(result['success'], isTrue);
      expect(result['order_status'], equals('Completed'));
    });

    test('getKitchenTickets retrieves list of active kitchen tickets', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/kitchen-tickets'));
        expect(request.url.queryParameters['status'], equals('KitchenIn'));

        return http.Response(
          jsonEncode({
            'success': true,
            'tickets': [
              {
                'ticket_id': 901,
                'order_id': 101,
                'kitchen_ticket_status': 'KitchenIn',
                'order_type': 'QuickSale',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getKitchenTickets(status: 'KitchenIn');
      expect(result['success'], isTrue);
      final tickets = result['tickets'] as List<dynamic>;
      expect(tickets.length, equals(1));
      expect(tickets.first['ticket_id'], equals(901));
    });

    test('markTicketReady and closeTicket transition ticket lifecycle', () async {
      service.client = MockClient((request) async {
        if (request.url.path.endsWith('/ready')) {
          return http.Response(
            jsonEncode({'success': true, 'message': 'Ticket marked as ready'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/close')) {
          return http.Response(
            jsonEncode({'success': true, 'message': 'Ticket closed'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final readyRes = await service.markTicketReady(901);
      expect(readyRes['success'], isTrue);

      final closeRes = await service.closeTicket(901);
      expect(closeRes['success'], isTrue);
    });

    test('settleKitchenBatch reports success when batch printing completes', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/orders/101/kitchen-batch/88/settle'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['printed'], isTrue);

        return http.Response(
          jsonEncode({'success': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.settleKitchenBatch(101, 88, printed: true);
      expect(result, isTrue);
    });
  });

  group('Phase 4: SocketService Real-Time Stream Architecture', () {
    test('SocketService maintains stream controllers and lifecycle', () async {
      final socketService = SocketService.instance;
      expect(socketService, isNotNull);
      expect(socketService.isConnected, isFalse);

      // Verify stream accessors do not throw
      expect(socketService.onOrderCreated, isNotNull);
      expect(socketService.onOrderChanged, isNotNull);
      expect(socketService.onConnectionChange, isNotNull);
      expect(socketService.onTicketCreated, isNotNull);
      expect(socketService.onTicketReady, isNotNull);
      expect(socketService.onTicketClosed, isNotNull);
      expect(socketService.onTableUpdated, isNotNull);
      expect(socketService.onTerminalUpdated, isNotNull);

      await socketService.disconnect();
      expect(socketService.isConnected, isFalse);
    });
  });
}
