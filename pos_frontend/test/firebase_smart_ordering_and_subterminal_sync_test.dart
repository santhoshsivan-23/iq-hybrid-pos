import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/notification_sound.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NotificationSound.instance.setMuted(true);
    NotificationCenter.instance.clear();
  });

  group('Firebase Real-Time Synchronization - Smart Ordering', () {
    test('1. Inactive/omitted order_type is inferred as DineIn when table_id is present', () {
      final smartOrderingJson = {
        'id': 'firestore_doc_12345',
        'order_number': 'ORD-10023',
        'table_id': 12,
        'table_name': 'Table 12',
        'customer_name': 'Alice',
        'order_status': 'Placed',
        'terminal_name': 'Smart Ordering',
        'items': [
          {'product_name': 'Burger', 'quantity': 2, 'price': 15.0},
          {'product_name': 'Soda', 'quantity': 1, 'price': 3.0},
        ],
        'grand_total': 33.0,
      };

      final event = OrderEvent.fromJson(smartOrderingJson);

      expect(event.isDineIn, isTrue);
      expect(event.orderType, 'DineIn');
      expect(event.tableId, 12);
      expect(event.tableName, 'Table 12');
      expect(event.isSmartOrdering, isTrue);
      expect(event.isExternalOrder(), isTrue);
      expect(event.orderStatus, 'Placed');
      expect(event.itemCount, 3); // 2 burgers + 1 soda
      expect(event.grandTotal, 33.0);
      expect(event.orderId, greaterThan(0));
    });

    test('2. Alphanumeric doc ID does not crash order event parsing', () {
      final json = {
        'id': 'abc-xyz-789',
        'order_number': '9090',
        'terminal_type': 'SmartOrdering',
        'order_status': 'Processing',
      };

      final event = OrderEvent.fromJson(json);
      expect(event.orderId, 9090);
      expect(event.isSmartOrdering, isTrue);
      expect(event.isExternalOrder(), isTrue);
      expect(event.orderStatus, 'Processing');
    });

    test('3. TableModel handles Occupied status and alphanumeric active_order_id', () {
      final tableJson = {
        'id': 15,
        'floor_id': 1,
        'table_name': 'Table 15',
        'status': 'Occupied',
        'active_order_id': 'firebase_order_doc_777',
        'active_order_number': 'ORD-777',
      };

      final table = TableModel.fromJson(tableJson);

      expect(table.hasActiveOrder, isTrue);
      expect(table.isOccupied, isTrue);
      expect(table.isAvailable, isFalse);
      expect(table.activeOrderId, isNotNull);
      expect(table.activeOrderId, greaterThan(0));
      expect(table.activeOrderNumber, 'ORD-777');
    });
  });

  group('Firebase Real-Time Synchronization - Subterminal App', () {
    test('1. Subterminal order payload is accurately parsed and identified', () {
      final subterminalJson = {
        'id': 5055,
        'order_number': 'SUB-5055',
        'terminal_id': 2,
        'terminal_name': 'Handheld Waiter 1',
        'terminal_type': 'Sub',
        'order_type': 'DineIn',
        'order_status': 'KitchenIn',
        'table_id': 8,
        'table_name': 'Table 8',
        'customer_name': 'Bob',
        'item_count': 4,
        'grand_total': 54.50,
        'print_receipt': false,
      };

      final event = OrderEvent.fromJson(subterminalJson);

      expect(event.orderId, 5055);
      expect(event.orderNumber, 'SUB-5055');
      expect(event.isFromSubTerminal, isTrue);
      expect(event.isExternalOrder(), isTrue);
      expect(event.isDineIn, isTrue);
      expect(event.tableId, 8);
      expect(event.printReceipt, isFalse);
      expect(event.itemCount, 4);
      expect(event.grandTotal, 54.50);
    });

    test('2. OrderService status classifier correctly categorizes active vs closed statuses', () {
      expect(OrderService.isActiveStatus('Placed'), isTrue);
      expect(OrderService.isActiveStatus('Processing'), isTrue);
      expect(OrderService.isActiveStatus('KitchenIn'), isTrue);
      expect(OrderService.isActiveStatus('Pending'), isTrue);
      expect(OrderService.isActiveStatus('Completed'), isFalse);
      expect(OrderService.isActiveStatus('Cancelled'), isFalse);

      expect(OrderService.isClosedStatus('Completed'), isTrue);
      expect(OrderService.isClosedStatus('Cancelled'), isTrue);
      expect(OrderService.isClosedStatus('Canceled'), isTrue);
      expect(OrderService.isClosedStatus('Closed'), isTrue);
      expect(OrderService.isClosedStatus('KitchenIn'), isFalse);
      expect(OrderService.isClosedStatus('Placed'), isFalse);
    });
  });

  group('FloorPlanState Real-Time Live Order Updates', () {
    test('1. Incoming live order from Smart Ordering reserves table with active order', () {
      final state = FloorPlanState.instance;

      // Seed floor and table
      final floor = FloorModel(id: 1, name: 'Ground Floor');
      final table = TableModel(
        id: 20,
        floorId: 1,
        tableName: 'Table 20',
        status: 'Available',
        hasActiveOrder: false,
      );

      state.setFloorPlanForTesting(floors: [floor], tables: [table]);

      expect(state.tables.first.hasActiveOrder, isFalse);
      expect(state.tables.first.status, 'Available');

      // Live order event arrives for Table 20 from Smart Ordering
      final event = OrderEvent(
        orderId: 601,
        orderNumber: 'SO-601',
        terminalId: null,
        terminalName: 'Smart Ordering',
        terminalType: 'SmartOrdering',
        orderType: 'DineIn',
        orderStatus: 'Placed',
        printReceipt: false,
        tableId: 20,
        tableName: 'Table 20',
        customerName: 'Sam',
        username: null,
        itemCount: 2,
        grandTotal: 25.0,
        receivedAt: DateTime.now(),
      );

      state.handleLiveOrderEvent(event);

      final updatedTable = state.tables.firstWhere((t) => t.id == 20);
      expect(updatedTable.hasActiveOrder, isTrue);
      expect(updatedTable.status, 'Reserved');
      expect(updatedTable.activeOrderId, 601);
      expect(updatedTable.activeOrderNumber, 'SO-601');
    });

    test('2. Completed order event frees table to Available', () {
      final state = FloorPlanState.instance;

      final completedEvent = OrderEvent(
        orderId: 601,
        orderNumber: 'SO-601',
        terminalId: null,
        terminalName: 'Primary Terminal',
        terminalType: 'Primary',
        orderType: 'DineIn',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: 20,
        tableName: 'Table 20',
        customerName: 'Sam',
        username: null,
        itemCount: 2,
        grandTotal: 25.0,
        receivedAt: DateTime.now(),
      );

      state.handleLiveOrderEvent(completedEvent);

      final freedTable = state.tables.firstWhere((t) => t.id == 20);
      expect(freedTable.hasActiveOrder, isFalse);
      expect(freedTable.status, 'Available');
      expect(freedTable.activeOrderId, isNull);
    });
  });

  group('Real-Time Notification Synchronization', () {
    test('1. External orders from Smart Ordering and Subterminal populate notifications', () {
      final nc = NotificationCenter.instance;
      expect(nc.items.length, 0);
      expect(nc.unreadCount, 0);

      // Subterminal order
      final subEvent = OrderEvent(
        orderId: 701,
        orderNumber: 'SUB-701',
        terminalId: 2,
        terminalName: 'Subterminal 1',
        terminalType: 'Sub',
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        printReceipt: false,
        tableId: 5,
        tableName: 'Table 5',
        customerName: 'Diana',
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 42.0,
        receivedAt: DateTime.now(),
      );
      nc.handleOrderForTesting(subEvent);

      expect(nc.unreadCount, 1);
      expect(nc.items.first.terminalName, contains('Subterminal'));

      // Smart Ordering order
      final smartEvent = OrderEvent(
        orderId: 702,
        orderNumber: 'SO-702',
        terminalId: null,
        terminalName: 'Smart Ordering',
        terminalType: 'SmartOrdering',
        orderType: 'DineIn',
        orderStatus: 'Placed',
        printReceipt: false,
        tableId: 6,
        tableName: 'Table 6',
        customerName: 'Edward',
        username: null,
        itemCount: 1,
        grandTotal: 18.0,
        receivedAt: DateTime.now(),
      );
      nc.handleOrderForTesting(smartEvent);

      expect(nc.unreadCount, 2);
      expect(nc.items.first.terminalName, contains('Smart Ordering'));

      // Clear resets count to 0
      nc.clear();
      expect(nc.unreadCount, 0);
      expect(nc.items.isEmpty, isTrue);
    });

    test('2. Notifications section maintains max 10 latest orders only', () {
      final nc = NotificationCenter.instance;

      for (int i = 1; i <= 15; i++) {
        final event = OrderEvent(
          orderId: 800 + i,
          orderNumber: 'ORD-${800 + i}',
          terminalId: 3,
          terminalName: 'Subterminal Handheld',
          terminalType: 'Sub',
          orderType: 'QuickSale',
          orderStatus: 'KitchenIn',
          printReceipt: false,
          tableId: null,
          tableName: null,
          customerName: 'Customer $i',
          username: null,
          itemCount: 1,
          grandTotal: 10.0,
          receivedAt: DateTime.now(),
        );
        nc.handleOrderForTesting(event);
      }

      // Max capped at 10
      expect(nc.items.length, 10);
      expect(nc.unreadCount, 10);
      expect(nc.items.first.orderId, 815);
      expect(nc.items.last.orderId, 806);
    });
  });
}
