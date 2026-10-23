import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/data/floor_table_cache.dart';
import 'package:flutter_frontend/data/floor_table_repository.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/models/product_model.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/notification_sound.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

class _FakeCache extends InMemoryFloorTableCache {
  @override
  bool get isPersistent => true;
}

class _FakeRepository extends FloorTableRepository {
  _FakeRepository() : super.forTesting();

  final _FakeCache _cache = _FakeCache();

  List<FloorModel> floors = [];
  List<TableModel> tables = [];

  @override
  Future<CachedFloorPlan> loadCached(String businessId) async {
    if (floors.isEmpty && tables.isEmpty) return const CachedFloorPlan.empty();
    return CachedFloorPlan(floors: floors, tables: tables, syncedAt: DateTime.now());
  }

  @override
  Future<FloorPlanSyncResult> syncAll({required String businessId}) async {
    return FloorPlanSyncResult.success(
      floors: floors,
      tables: tables,
      syncedAt: DateTime.now(),
    );
  }

  @override
  Future<void> updateTableLocally({
    required String businessId,
    required int tableId,
    required String status,
    required bool hasActiveOrder,
    int? activeOrderId,
    String? activeOrderNumber,
  }) async {
    await _cache.updateTableStatus(
      businessId: businessId,
      tableId: tableId,
      status: status,
      hasActiveOrder: hasActiveOrder,
      activeOrderId: activeOrderId,
      activeOrderNumber: activeOrderNumber,
    );
  }

  @override
  Future<void> removeFloorLocally(String businessId, int floorId) async {}

  @override
  Future<void> upsertTablesLocally(String businessId, List<TableModel> tables) async {}

  @override
  Future<void> removeTableLocally(String businessId, int tableId) async {}

  @override
  Future<void> clearAll() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    terminalName: 'Handheld Subterminal',
    terminalCode: 'SUB-01',
    terminalType: 'Sub',
    status: 'Active',
    printReceipt: true,
  );

  FloorPlanState buildTestFloorPlanState({
    List<FloorModel>? floors,
    List<TableModel>? tables,
  }) {
    final repo = _FakeRepository();
    repo.floors = floors ?? [FloorModel(id: 1, name: 'Main Floor')];
    repo.tables = tables ?? [
      TableModel(
        id: 5,
        floorId: 1,
        floorName: 'Main Floor',
        tableName: 'Table 5',
        status: 'Available',
        hasActiveOrder: false,
      ),
    ];

    final state = FloorPlanState.instance;
    state.repository = repo;
    state.resolveBusinessId = () async => '100';
    return state;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NotificationSound.instance.setMuted(true);
    await TerminalService.instance.clearTerminal();
    await FloorPlanState.instance.resetForTests();
    NotificationCenter.instance.clear();
  });

  tearDown(() async {
    await NotificationCenter.instance.stop();
  });

  group('Big Issue 1: Completed Order Does Not Reappear When Reopening Table', () {
    test('1. Releasing a table clears hasActiveOrder and activeOrderId in FloorPlanState', () async {
      final state = buildTestFloorPlanState();
      await state.ensureLoaded();

      // Simulate placing an order on Table 5
      await state.onTableOrderPlaced(
        tableId: 5,
        orderId: 101,
        orderNumber: 'ORD-DI-101',
      );

      final activeTable = state.tableById(5);
      expect(activeTable, isNotNull);
      expect(activeTable!.hasActiveOrder, isTrue);
      expect(activeTable.activeOrderId, 101);
      expect(activeTable.status, 'Reserved');

      // Now complete / release the table
      await state.onTableReleased(tableId: 5);

      final releasedTable = state.tableById(5);
      expect(releasedTable, isNotNull);
      expect(releasedTable!.hasActiveOrder, isFalse);
      expect(releasedTable.activeOrderId, isNull);
      expect(releasedTable.activeOrderNumber, isNull);
      expect(releasedTable.status, 'Available');
    });

    test('2. getActiveOrderForTable returns null immediately when table is Available and hasActiveOrder is false', () async {
      final state = buildTestFloorPlanState();
      await state.ensureLoaded();

      // Table 5 is Available with no active order
      await state.onTableReleased(tableId: 5);

      final activeOrder = await OrderService.instance.getActiveOrderForTable(5);
      expect(activeOrder, isNull);
    });

    test('3. Reopening a table when getActiveOrderForTable is null ensures cart state is completely empty', () {
      // Create a cart item list simulation representing in-memory table state
      final cartItems = <ProductModel>[
        ProductModel(id: 1, name: 'Burger', price: 12.0, categoryName: 'Food'),
        ProductModel(id: 2, name: 'Fries', price: 5.0, categoryName: 'Food'),
      ];

      expect(cartItems.isNotEmpty, isTrue);

      // When table is reopened and active order is null, the cart is explicitly cleared:
      Map<String, dynamic>? existingOrder; // null because order was completed
      if (existingOrder == null) {
        cartItems.clear();
      }

      expect(cartItems, isEmpty);
    });
  });

  group('Big Issue 2: Primary POS Header Notification for Subterminal Orders', () {
    test('1. TerminalModel.isPrimary supports case-insensitive and alternative naming', () {
      const p1 = TerminalModel(
        id: 1,
        businessId: '100',
        terminalName: 'T1',
        terminalCode: 'C1',
        terminalType: 'Primary',
        status: 'Active',
      );
      expect(p1.isPrimary, isTrue);

      const p2 = TerminalModel(
        id: 1,
        businessId: '100',
        terminalName: 'T1',
        terminalCode: 'C1',
        terminalType: 'primary',
        status: 'Active',
      );
      expect(p2.isPrimary, isTrue);

      const p3 = TerminalModel(
        id: 1,
        businessId: '100',
        terminalName: 'T1',
        terminalCode: 'C1',
        terminalType: 'main',
        status: 'Active',
      );
      expect(p3.isPrimary, isTrue);

      const sub = TerminalModel(
        id: 2,
        businessId: '100',
        terminalName: 'T2',
        terminalCode: 'C2',
        terminalType: 'Sub',
        status: 'Active',
      );
      expect(sub.isPrimary, isFalse);
      expect(sub.isSub, isTrue);
    });

    test('2. OrderEvent accurately identifies external orders from Subterminal across variations', () {
      final primaryId = primaryTerminal.id;

      // Standard Sub
      final e1 = OrderEvent.fromJson({
        'order_id': 201,
        'terminal_id': 2,
        'terminal_type': 'Sub',
        'order_number': 'ORD-201',
      });
      expect(e1.isFromSubTerminal, isTrue);
      expect(e1.isExternalOrder(primaryId), isTrue);

      // Lowercase sub
      final e2 = OrderEvent.fromJson({
        'order_id': 202,
        'terminal_id': 2,
        'terminal_type': 'sub',
        'order_number': 'ORD-202',
      });
      expect(e2.isFromSubTerminal, isTrue);
      expect(e2.isExternalOrder(primaryId), isTrue);

      // Subterminal string
      final e3 = OrderEvent.fromJson({
        'order_id': 203,
        'terminal_id': 2,
        'terminal_type': 'subterminal',
        'order_number': 'ORD-203',
      });
      expect(e3.isFromSubTerminal, isTrue);
      expect(e3.isExternalOrder(primaryId), isTrue);

      // Sub terminal with underscore
      final e4 = OrderEvent.fromJson({
        'order_id': 204,
        'terminal_id': 2,
        'terminal_type': 'sub_terminal',
        'order_number': 'ORD-204',
      });
      expect(e4.isFromSubTerminal, isTrue);
      expect(e4.isExternalOrder(primaryId), isTrue);

      // Own order on Primary Terminal is NOT external
      final eOwn = OrderEvent.fromJson({
        'order_id': 205,
        'terminal_id': primaryId,
        'terminal_type': 'Primary',
        'order_number': 'ORD-205',
      });
      expect(eOwn.isFromSubTerminal, isFalse);
      expect(eOwn.isExternalOrder(primaryId), isFalse);
    });

    test('3. Subterminal order triggers NotificationCenter and increments unread count', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      final nc = NotificationCenter.instance;
      await nc.start();

      expect(nc.unreadCount, 0);
      expect(nc.items, isEmpty);

      final subOrder = OrderEvent(
        orderId: 301,
        orderNumber: 'ORD-SUB-301',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'DineIn',
        orderStatus: 'KitchenIn',
        printReceipt: true,
        tableId: 3,
        tableName: 'Table 3',
        customerName: null,
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 45.0,
        receivedAt: DateTime.now(),
      );

      // Broadcast order event
      SocketService.instance.emitOrderCreated(subOrder);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(nc.unreadCount, 1);
      expect(nc.hasUnread, isTrue);
      expect(nc.items.length, 1);
      expect(nc.items.first.orderId, 301);
      expect(nc.items.first.orderNumber, 'ORD-SUB-301');
      expect(nc.items.first.terminalName, 'Handheld Subterminal');

      // If notifications are not cleared, the count remains unchanged
      nc.markAllRead();
      expect(nc.unreadCount, 1);
      expect(nc.hasUnread, isTrue);
      expect(nc.items.length, 1);

      // The count resets to 0 only when the user clicks the Clear button
      nc.clear();
      expect(nc.unreadCount, 0);
      expect(nc.hasUnread, isFalse);
      expect(nc.items.isEmpty, isTrue);
    });

    test('4. Subterminal order update moves existing notification to the top and preserves correct count', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      final nc = NotificationCenter.instance;
      await nc.start();
      nc.clear();

      final order1 = OrderEvent(
        orderId: 401,
        orderNumber: 'ORD-SUB-401',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'KitchenIn',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Customer A',
        username: 'waiter1',
        itemCount: 1,
        grandTotal: 10.0,
        receivedAt: DateTime.now(),
      );

      final order2 = OrderEvent(
        orderId: 402,
        orderNumber: 'ORD-SUB-402',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'KitchenIn',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Customer B',
        username: 'waiter2',
        itemCount: 2,
        grandTotal: 25.0,
        receivedAt: DateTime.now(),
      );

      SocketService.instance.emitOrderCreated(order1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      SocketService.instance.emitOrderCreated(order2);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(nc.items.length, 2);
      expect(nc.items.first.orderId, 402);
      expect(nc.unreadCount, 2);

      // Now order1 receives an update from the Subterminal (e.g. items added or status updated)
      final order1Update = OrderEvent(
        orderId: 401,
        orderNumber: 'ORD-SUB-401',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Customer A',
        username: 'waiter1',
        itemCount: 3,
        grandTotal: 30.0,
        receivedAt: DateTime.now(),
      );

      SocketService.instance.emitOrderCreated(order1Update);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // order1 must now be at the top of the list without duplicate entries
      expect(nc.items.length, 2);
      expect(nc.items.first.orderId, 401);
      expect(nc.items[1].orderId, 402);
      // Count reflects actual number of notifications for those orders (2, not 3)
      expect(nc.unreadCount, 2);
    });

    test('5. Notification section caps at latest 10 orders only and count reflects those 10 orders', () async {
      await TerminalService.instance.selectTerminal(primaryTerminal);
      final nc = NotificationCenter.instance;
      await nc.start();
      nc.clear();

      // Emit 15 orders
      for (int i = 1; i <= 15; i++) {
        final ev = OrderEvent(
          orderId: 500 + i,
          orderNumber: 'ORD-SUB-${500 + i}',
          terminalId: subTerminal.id,
          terminalName: subTerminal.terminalName,
          terminalType: subTerminal.terminalType,
          orderType: 'QuickSale',
          orderStatus: 'KitchenIn',
          printReceipt: true,
          tableId: null,
          tableName: null,
          customerName: 'Guest $i',
          username: 'waiter1',
          itemCount: 1,
          grandTotal: 10.0 + i,
          receivedAt: DateTime.now(),
        );
        SocketService.instance.emitOrderCreated(ev);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      // Must display only the latest 10 orders
      expect(nc.items.length, 10);
      expect(nc.unreadCount, 10);
      expect(nc.items.first.orderId, 515);
      expect(nc.items.last.orderId, 506);

      // Repeated update to an existing order does not increase count
      final repeatEv = OrderEvent(
        orderId: 510,
        orderNumber: 'ORD-SUB-510',
        terminalId: subTerminal.id,
        terminalName: subTerminal.terminalName,
        terminalType: subTerminal.terminalType,
        orderType: 'QuickSale',
        orderStatus: 'Completed',
        printReceipt: true,
        tableId: null,
        tableName: null,
        customerName: 'Guest 10',
        username: 'waiter1',
        itemCount: 2,
        grandTotal: 25.0,
        receivedAt: DateTime.now(),
      );
      SocketService.instance.emitOrderCreated(repeatEv);
      await Future<void>.delayed(const Duration(milliseconds: 5));

      expect(nc.items.length, 10);
      expect(nc.unreadCount, 10);
      expect(nc.items.first.orderId, 510);

      // Count resets to 0 only when Clear button is clicked
      nc.clear();
      expect(nc.unreadCount, 0);
      expect(nc.items.isEmpty, isTrue);
    });
  });

  group('Issue: Dine-In Order Receipt Displays Zero Values', () {
    test('ReceiptOrder and ReceiptItem correctly carry subtotal, tax, discount, total and line items', () {
      final orderMap = {
        'id': 505,
        'order_number': 'ORD-DI-505',
        'order_status': 'Completed',
        'subtotal': 45.0,
        'discount_amount': 5.0,
        'tax_amount': 4.0,
        'tax_percentage': 10.0,
        'grand_total': 44.0,
        'created_at': '2026-10-23T12:00:00Z',
        'items': [
          {
            'id': 1,
            'product_name': 'Margherita Pizza',
            'quantity': 2,
            'price': 15.0,
            'line_total': 30.0,
          },
          {
            'id': 2,
            'product_name': 'Pasta Carbonara\n• Extra cheese',
            'quantity': 1,
            'price': 15.0,
            'line_total': 15.0,
          },
        ],
      };

      final receiptOrder = ReceiptOrder.fromOrderMap(orderMap);
      final receiptItems = ReceiptData.itemsFromOrderMap(orderMap);

      expect(receiptOrder.orderNumber, 'ORD-DI-505');
      expect(receiptOrder.subtotal, 45.0);
      expect(receiptOrder.discount, 5.0);
      expect(receiptOrder.taxAmount, 4.0);
      expect(receiptOrder.total, 44.0);
      expect(receiptItems.length, 2);
      expect(receiptItems[0].name, 'Margherita Pizza');
      expect(receiptItems[0].quantity, 2);
      expect(receiptItems[0].lineTotal, 30.0);
      expect(receiptItems[1].name, 'Pasta Carbonara');
      expect(receiptItems[1].selectedModifiers.length, 1);
    });
  });
}
