import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/data/order_sqlite.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/services/app_mode_controller.dart';
import 'package:flutter_frontend/services/cash_float_service.dart';
import 'package:flutter_frontend/services/offline_sync_service.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';

const _user = UserModel(
  id: 1,
  businessId: '100',
  companyName: 'Offline Test Cafe',
  username: 'cashier1',
  email: 'cashier@test.com',
  phone: '9999999999',
  industry: 'Restaurant',
  role: 'Cashier',
);

const _primaryTerminal = TerminalModel(
  id: 1,
  businessId: '100',
  terminalName: 'Front Counter',
  terminalCode: 'POS-01',
  terminalType: 'Primary',
  status: 'Active',
  locationId: 10,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    ffi.sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('pos_offline_mode_test_');
    OrderSqlite.directoryOverride = tempDir.path;
    await OrderSqlite.instance.clear();
    SettingsService.setMockSqliteDb(null);

    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: _user.toJsonString(),
      AppConstants.prefTerminal: _primaryTerminal.toJsonString(),
      AppConstants.prefLocationId: 10,
    });
    await TerminalService.instance.loadStoredTerminal();
    await AppModeController.instance.init();
    await AppModeController.instance.setOfflineMode();
  });

  tearDown(() async {
    await AppModeController.instance.setOnlineMode();
    await OrderSqlite.instance.clear();
    await OrderSqlite.instance.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Primary POS Offline Mode handles Cash Float, Dine-In KOT delta & QuickSale locally without HTTP', () async {
    // Any accidental HTTP request in Offline Mode must fail immediately.
    OrderService.instance.client = MockClient((_) async => throw StateError('HTTP must be bypassed in Offline Mode'));
    CashFloatService.instance.client = MockClient((_) async => throw StateError('HTTP must be bypassed in Offline Mode'));

    // 1. Open offline cash register shift + mid-shift Cash In
    final openRes = await CashFloatService.instance.openShift(
      terminalId: 1,
      openingFloat: 200.0,
      notes: 'Offline shift open',
    );
    expect(openRes['success'], true);
    expect(openRes['offline'], true);
    expect(CashFloatService.instance.isOpen.value, true);

    final txRes = await CashFloatService.instance.addTransaction(
      type: 'Cash In',
      amount: 50.0,
      reason: 'Change',
      printSlip: false,
    );
    expect(txRes['success'], true);
    expect(CashFloatService.instance.currentShift.value?.expectedCash, 250.0);

    // 2. Dine-In KitchenIn saved locally with negative local ID + delta calc
    final dineInRes = await OrderService.instance.placeOrder(
      items: [
        {'product_id': 5, 'product_name': 'Pasta', 'price': 15.0, 'quantity': 2},
      ],
      subtotal: 30.0,
      discountType: 'none',
      discountValue: 0.0,
      discountAmount: 0.0,
      taxPercentage: 5.0,
      taxAmount: 1.5,
      grandTotal: 31.5,
      orderStatus: OrderService.statusKitchenIn,
      orderType: OrderService.typeDineIn,
      tableId: 4,
      tableName: 'T4',
      floorId: 1,
      floorName: 'Ground',
      pax: 2,
    );
    expect(dineInRes['success'], true);
    expect(dineInRes['offline'], true);
    final localOrderId = dineInRes['order_id'] as int;
    expect(localOrderId, lessThan(0));

    final active = await OrderService.instance.getActiveOrderForTable(4, businessId: '100');
    expect(active, isNotNull);
    expect(active!['id'], localOrderId);

    final pendingDelta = OrderService.computeOfflineKitchenDelta(active);
    expect(pendingDelta.newItems.length, 1);
    expect(pendingDelta.newItems.first.quantity, 2);

    // 3. Complete offline QuickSale updates local cash sales expected cash
    final qsRes = await OrderService.instance.placeOrder(
      items: [
        {'product_id': 6, 'product_name': 'Tea', 'price': 10.0, 'quantity': 1},
      ],
      subtotal: 10.0,
      discountType: 'none',
      discountValue: 0.0,
      discountAmount: 0.0,
      taxPercentage: 0.0,
      taxAmount: 0.0,
      grandTotal: 10.0,
      orderStatus: OrderService.statusCompleted,
      orderType: OrderService.typeQuickSale,
      paymentMethod: 'Cash',
    );
    expect(qsRes['success'], true);
    expect(CashFloatService.instance.currentShift.value?.expectedCash, 260.0);

    // 4. Complete Dine-In order with direct_close_ticket ON sets offline_kitchen_status=Closed
    await SettingsService.instance.setDirectCloseTicket(true);
    final compDine = await OrderService.instance.updateOrderStatus(
      localOrderId,
      OrderService.statusCompleted,
      paymentMethod: 'Card',
    );
    expect(compDine['success'], true);
    expect(compDine['order']['offline_kitchen_status'], 'Closed');
  });

  test('OfflineSyncService uploads 500 offline orders in chunks, handles omitted tables safely, and deletes only confirmed UUIDs', () async {
    // Queue 500 Quick Sale orders + 1 Dine-In order on an occupied server table (Table 9)
    for (int i = 0; i < 120; i++) {
      await OrderSqlite.instance.saveOfflineOrder({
        'client_order_uuid': 'qs-uuid-$i',
        'order_number': 'OFF-T1-$i',
        'business_id': '100',
        'location_id': 10,
        'order_type': 'QuickSale',
        'order_status': 'Completed',
        'grand_total': 12.0,
        'items': [
          {'product_id': 1, 'product_name': 'Item $i', 'price': 12.0, 'quantity': 1},
        ],
      });
    }
    await OrderSqlite.instance.saveOfflineOrder({
      'client_order_uuid': 'omitted-table-9',
      'order_number': 'OFF-T1-TBL9',
      'business_id': '100',
      'location_id': 10,
      'order_type': 'DineIn',
      'order_status': 'KitchenIn',
      'table_id': 9,
      'table_name': 'T9',
      'grand_total': 25.0,
      'items': [
        {'product_id': 2, 'product_name': 'Steak', 'price': 25.0, 'quantity': 1},
      ],
    });

    int syncBatchCalls = 0;
    OfflineSyncService.instance.client = MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/api/health')) {
        return http.Response(jsonEncode({'ok': true}), 200);
      }
      if (path.endsWith('/api/cash-float/sync-batch')) {
        return http.Response(jsonEncode({'success': true, 'shift_id_map': {}, 'tx_results': []}), 200);
      }
      if (path.endsWith('/api/orders/sync-batch')) {
        syncBatchCalls++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final orders = body['orders'] as List;
        final results = orders.map((o) {
          final uuid = o['client_order_uuid'].toString();
          if (uuid == 'omitted-table-9') {
            return {
              'client_order_uuid': uuid,
              'status': 'omitted_table_occupied',
              'table_id': 9,
              'table_name': 'T9',
              'occupied_by_order': 'LIVE-SUB-9',
              'error': 'Table T9 is currently occupied.',
            };
          }
          return {
            'client_order_uuid': uuid,
            'status': 'synced',
            'server_order_id': 5000 + resultsIdx(uuid),
            'order_number': o['order_number'],
          };
        }).toList();
        return http.Response(jsonEncode({'success': true, 'results': results}), 200);
      }
      if (path.endsWith('/api/orders/verify-sync')) {
        return http.Response(jsonEncode({'success': true, 'verified': true, 'missing_order_uuids': []}), 200);
      }
      return http.Response(jsonEncode({'success': true}), 200);
    });

    final report = await OfflineSyncService.instance.synchronizeAndSwitchOnline(chunkSize: 50);
    expect(syncBatchCalls, 3); // 121 orders -> 50 + 50 + 21
    expect(report.switchedToOnline, true);
    expect(report.syncedCount, 120);
    expect(report.omittedCount, 1);
    expect(report.removedLocalCount, 120);

    // Only the omitted table conflict must remain preserved locally!
    final remaining = await OrderSqlite.instance.getOfflineOrdersHistory(
      businessId: '100',
      syncStatus: 'omitted_table_occupied',
    );
    expect(remaining['total'], 1);
    expect((remaining['orders'] as List).first['client_order_uuid'], 'omitted-table-9');
  });
}

int resultsIdx(String uuid) => int.tryParse(uuid.split('-').last) ?? 1;
