import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/data/printer_sqlite.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/printer_service.dart';
import 'package:flutter_frontend/services/receipt_auto_print.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/state/product_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PrinterSqlite.useInMemoryOnlyForTests = true;
  const bizA = '988';
  const bizB = '989';

  const primaryTerminalA = TerminalModel(
    id: 1,
    businessId: bizA,
    terminalName: 'POS A Main',
    terminalCode: 'A-01',
    terminalType: 'Primary',
    status: 'Active',
    printReceipt: true,
  );

  const subTerminalB = TerminalModel(
    id: 2,
    businessId: bizB,
    terminalName: 'Sub B Handheld',
    terminalCode: 'B-02',
    terminalType: 'Sub',
    status: 'Active',
    printReceipt: true,
  );

  String buildUserJson(String businessId, {int id = 10, String username = 'cashier'}) {
    return jsonEncode({
      'id': id,
      'business_id': businessId,
      'customer_id': 'CUST-$businessId',
      'company_name': 'Biz $businessId',
      'owner_name': 'Owner $businessId',
      'username': username,
      'email': '$username@example.com',
      'phone': '9999999999',
      'industry': 'Restaurant',
      'role': 'Admin',
      'status': 'Active',
    });
  }

  Future<void> loginAs(String businessId) async {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'jwt-$businessId',
      AppConstants.prefUser: buildUserJson(businessId),
      AppConstants.prefEnableSendEmail: false,
    });
    SocketService.instance.skipConnectionForTest = true;
    await SocketService.instance.connect();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SettingsService.setMockSqliteDb(null);
    await PrinterSqlite.instance.resetForTests();
    PrinterService.instance.resetMigrationCache();
    PrinterService.instance.resetPrinterGroupsCache();
    SocketService.instance.skipConnectionForTest = false;
    await SocketService.instance.disconnect();
    ReceiptAutoPrint.instance.stop();
    ReceiptAutoPrint.instance.clearPrintedHistory();
    await NotificationCenter.instance.stop();
    NotificationCenter.instance.clear();
    await TerminalService.instance.clearTerminal();
    await ProductCatalog.instance.resetForTests();
    ProductCatalog.instance.resolveBusinessId = () async => bizA;
  });

  tearDown(() async {
    PrinterService.instance.sendReceiptOverride = null;
    PrinterService.instance.resetMigrationCache();
    OrderService.instance.client = http.Client();
    SocketService.instance.skipConnectionForTest = false;
    await SocketService.instance.disconnect();
    ReceiptAutoPrint.instance.stop();
    await NotificationCenter.instance.stop();
    await ProductCatalog.instance.resetForTests();
  });

  group('Multi-Business SocketService Isolation', () {
    test('rejects missing or empty business_id across ALL Socket.IO event categories', () async {
      await loginAs(bizA);

      int eventsDelivered = 0;
      final subs = <StreamSubscription<dynamic>>[
        SocketService.instance.onOrderCreated.listen((_) => eventsDelivered++),
        SocketService.instance.onOrderChanged.listen((_) => eventsDelivered++),
        SocketService.instance.onTicketCreated.listen((_) => eventsDelivered++),
        SocketService.instance.onTicketUpdated.listen((_) => eventsDelivered++),
        SocketService.instance.onTicketReady.listen((_) => eventsDelivered++),
        SocketService.instance.onTicketClosed.listen((_) => eventsDelivered++),
        SocketService.instance.onTableUpdated.listen((_) => eventsDelivered++),
        SocketService.instance.onTerminalUpdated.listen((_) => eventsDelivered++),
        SocketService.instance.onCashFloatEvent.listen((_) => eventsDelivered++),
      ];

      final allEventPayloads = <String, Map<String, dynamic>>{
        'order.created': {'order_id': 1, 'order_number': 'ORD-1', 'order_type': 'DineIn'},
        'order.updated': {'order_id': 1, 'order_number': 'ORD-1', 'order_status': 'Completed'},
        'order.refunded': {'order_id': 1, 'order_number': 'ORD-1', 'refund_id': 2},
        'kitchen_ticket_created': {'ticket_id': 1, 'order_id': 1, 'order_number': 'ORD-1'},
        'kitchen_ticket_updated': {'ticket_id': 1, 'order_id': 1, 'order_number': 'ORD-1'},
        'kitchen_ticket_ready': {'ticket_id': 1, 'order_id': 1, 'order_number': 'ORD-1'},
        'kitchen_ticket_closed': {'ticket_id': 1, 'order_id': 1, 'order_number': 'ORD-1'},
        'table.updated': {'table_id': 5, 'status': 'Reserved'},
        'terminal.updated': {'id': 2, 'terminal_name': 'T2', 'print_receipt': true},
        'cash_float:opened': {'shift_id': 10, 'opening_float': 100.0},
        'cash_float:transaction': {'shift_id': 10, 'amount': 20.0},
        'cash_float:closed': {'shift_id': 10, 'actual_cash': 120.0},
        'stock.updated': {
          'updates': [
            {'product_id': 1, 'stock': 5, 'track_stock': true, 'stock_status': 'InStock'}
          ]
        },
        'product.created': {'id': 99, 'name': 'Unscoped Dish', 'price': 10.0},
        'product.updated': {'id': 99, 'name': 'Unscoped Dish 2', 'price': 12.0},
        'product.deleted': {'product_id': 99},
        'products.bulk_imported': {'imported_count': 40},
        'modifier.created': {'modifier_id': 1},
        'modifier.updated': {'modifier_id': 1},
        'modifier.deleted': {'modifier_id': 1},
        'modifier_set.created': {'modifier_set_id': 2},
        'modifier_set.updated': {'modifier_set_id': 2},
        'modifier_set.deleted': {'modifier_set_id': 2},
      };

      for (final entry in allEventPayloads.entries) {
        final acceptedMissing = await SocketService.instance.handleIncomingEventForTest(
          entry.key,
          Map<String, dynamic>.from(entry.value),
        );
        expect(acceptedMissing, isFalse, reason: '${entry.key} without business_id must be rejected');

        final acceptedEmpty = await SocketService.instance.handleIncomingEventForTest(
          entry.key,
          <String, dynamic>{...entry.value, 'business_id': '   '},
        );
        expect(acceptedEmpty, isFalse, reason: '${entry.key} with empty business_id must be rejected');
      }

      // Also check empty string via legacy test seam
      SocketService.instance.emitTicketCreatedForTest(
        KitchenTicketEvent(
          ticketId: 10,
          orderId: 10,
          orderNumber: 'T-10',
          orderType: 'DineIn',
          businessId: '',
          tableId: 1,
          tableName: 'T1',
          customerName: null,
          kitchenTicketStatus: 'KitchenIn',
          receivedAt: DateTime.now(),
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(eventsDelivered, 0);
      expect(ProductCatalog.instance.products, isEmpty);

      for (final s in subs) {
        await s.cancel();
      }
    });

    test('isolates cross-business events, notifications, catalog sync, and auto-print HTTP calls', () async {
      await loginAs(bizA);
      await TerminalService.instance.selectTerminal(primaryTerminalA);
      await NotificationCenter.instance.start();

      int httpRequestsMade = 0;
      final printedOrders = <ReceiptData>[];
      PrinterService.instance.sendReceiptOverride = (printer, data) async {
        printedOrders.add(data);
      };
      OrderService.instance.client = MockClient((req) async {
        httpRequestsMade++;
        return http.Response(jsonEncode({'success': true}), 200);
      });
      await PrinterService.instance.create(
        printerName: 'Counter Receipt Printer A',
        connectionType: 'usb',
        usbDeviceKey: 'Counter Receipt Printer A',
      );
      ReceiptAutoPrint.instance.start();

      final receivedOrdersA = <OrderEvent>[];
      final receivedTicketsA = <KitchenTicketEvent>[];
      final receivedTablesA = <Map<String, dynamic>>[];
      final receivedTerminalsA = <Map<String, dynamic>>[];
      final receivedFloatA = <Map<String, dynamic>>[];

      final s1 = SocketService.instance.onOrderChanged.listen(receivedOrdersA.add);
      final s2 = SocketService.instance.onTicketCreated.listen(receivedTicketsA.add);
      final s3 = SocketService.instance.onTableUpdated.listen(receivedTablesA.add);
      final s4 = SocketService.instance.onTerminalUpdated.listen(receivedTerminalsA.add);
      final s5 = SocketService.instance.onCashFloatEvent.listen(receivedFloatA.add);

      // 1. Cross-business events from bizB MUST all be ignored without triggering HTTP/printing/notifications
      expect(
        await SocketService.instance.handleIncomingEventForTest('order.created', {
          'business_id': bizB,
          'order_id': 701,
          'order_number': 'B-701',
          'terminal_id': subTerminalB.id,
          'terminal_name': subTerminalB.terminalName,
          'terminal_type': 'Sub',
          'order_type': 'QuickSale',
          'order_status': 'Completed',
          'print_receipt': true,
          'item_count': 1,
          'grand_total': 100.0,
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('kitchen_ticket_created', {
          'business_id': bizB,
          'ticket_id': 701,
          'order_id': 701,
          'order_number': 'B-701',
          'order_type': 'DineIn',
          'table_id': 9,
          'kitchen_ticket_status': 'KitchenIn',
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('table.updated', {
          'business_id': bizB,
          'table_id': 9,
          'status': 'Reserved',
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('terminal.updated', {
          'business_id': bizB,
          'id': 2,
          'terminal_name': 'Other Biz Terminal',
          'print_receipt': false,
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('cash_float:opened', {
          'business_id': bizB,
          'shift_id': 88,
          'opening_float': 500.0,
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('product.created', {
          'business_id': bizB,
          'id': 5001,
          'name': 'Secret B Item',
          'price': 99.0,
          'status': 'Active',
        }),
        isFalse,
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(receivedOrdersA, isEmpty);
      expect(receivedTicketsA, isEmpty);
      expect(receivedTablesA, isEmpty);
      expect(receivedTerminalsA, isEmpty);
      expect(receivedFloatA, isEmpty);
      expect(NotificationCenter.instance.items, isEmpty);
      expect(printedOrders, isEmpty);
      expect(httpRequestsMade, 0);
      expect(ProductCatalog.instance.products, isEmpty);

      // 2. Same-business events from bizA MUST pass through and populate OrderEvent.businessId
      expect(
        await SocketService.instance.handleIncomingEventForTest('order.created', {
          'business_id': bizA,
          'order_id': 801,
          'order_number': 'A-801',
          'terminal_id': 99,
          'terminal_name': 'Sub A',
          'terminal_type': 'Sub',
          'order_type': 'DineIn',
          'order_status': 'KitchenIn',
          'table_id': 1,
          'table_name': 'Table 1',
          'item_count': 2,
          'grand_total': 45.5,
        }),
        isTrue,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('kitchen_ticket_created', {
          'business_id': bizA,
          'ticket_id': 801,
          'order_id': 801,
          'order_number': 'A-801',
          'order_type': 'DineIn',
          'table_id': 1,
          'kitchen_ticket_status': 'KitchenIn',
        }),
        isTrue,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('table.updated', {
          'business_id': bizA,
          'table_id': 1,
          'status': 'Reserved',
        }),
        isTrue,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('terminal.updated', {
          'business_id': bizA,
          'id': 1,
          'terminal_name': 'POS A Main',
          'print_receipt': true,
        }),
        isTrue,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('cash_float:opened', {
          'business_id': bizA,
          'shift_id': 90,
          'opening_float': 250.0,
        }),
        isTrue,
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(receivedOrdersA.length, 1);
      expect(receivedOrdersA.single.businessId, bizA);
      expect(receivedTicketsA.length, 1);
      expect(receivedTicketsA.single.businessId, bizA);
      expect(receivedTablesA.length, 1);
      expect(receivedTablesA.single['business_id'], bizA);
      expect(receivedTerminalsA.length, 1);
      expect(receivedTerminalsA.single['business_id'], bizA);
      expect(receivedFloatA.length, 1);
      expect(NotificationCenter.instance.items.length, 1);
      expect(NotificationCenter.instance.items.single.orderNumber, 'A-801');

      await s1.cancel();
      await s2.cancel();
      await s3.cancel();
      await s4.cancel();
      await s5.cancel();
    });

    test('logout clears authorized business and switching businesses drops access to previous business', () async {
      await loginAs(bizA);

      // Logout clears _connectedBusinessId immediately
      await SocketService.instance.disconnect();
      expect(
        await SocketService.instance.handleIncomingEventForTest('order.created', {
          'business_id': bizA,
          'order_id': 1,
          'order_number': 'A-1',
        }),
        isFalse,
      );

      // Switch business to bizB
      await loginAs(bizB);

      expect(
        await SocketService.instance.handleIncomingEventForTest('order.created', {
          'business_id': bizA,
          'order_id': 2,
          'order_number': 'A-2',
        }),
        isFalse,
      );
      expect(
        await SocketService.instance.handleIncomingEventForTest('order.created', {
          'business_id': bizB,
          'order_id': 3,
          'order_number': 'B-3',
        }),
        isTrue,
      );
    });
  });
}
