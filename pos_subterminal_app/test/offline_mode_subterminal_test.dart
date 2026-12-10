import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'package:pos_subterminal_app/constants/app_constants.dart';
import 'package:pos_subterminal_app/data/floor_table_cache.dart';
import 'package:pos_subterminal_app/data/floor_table_repository.dart';
import 'package:pos_subterminal_app/data/offline_order_sqlite.dart';
import 'package:pos_subterminal_app/models/models.dart';
import 'package:pos_subterminal_app/screens/dining_screen.dart';
import 'package:pos_subterminal_app/services/app_mode_controller.dart';
import 'package:pos_subterminal_app/services/pos_service.dart';
import 'package:pos_subterminal_app/state/floor_plan_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    ffi.sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('sub_offline_mode_test_');
    OfflineOrderSqlite.directoryOverride = tempDir.path;
    FloorTableRepository.instance.cache = InMemoryFloorTableCache();
    FloorPlanState.instance.resolveBusinessId = () async => '100';
    FloorPlanState.instance.resolveLocationId = () async => 10;
    await FloorPlanState.instance.resetForTests();

    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'sub-token',
      AppConstants.prefUser: jsonEncode({
        'id': 8,
        'username': 'waiter1',
        'email': 'waiter@test.com',
        'business_id': '100',
        'role': 'Staff',
      }),
      AppConstants.prefTerminal: jsonEncode({
        'id': 3,
        'business_id': '100',
        'terminal_name': 'Waiter 1',
        'terminal_code': 'SUB-1',
        'terminal_type': 'Sub',
        'status': 'Active',
        'location_id': 10,
      }),
      AppConstants.prefLocationId: 10,
    });
    await OfflineOrderSqlite.instance.clear();
    await PosService.instance.loadStoredTerminal();
    await AppModeController.instance.init();
    await AppModeController.instance.setOfflineMode();
  });

  tearDown(() async {
    await AppModeController.instance.setOnlineMode();
    await FloorPlanState.instance.resetForTests();
    FloorTableRepository.instance.cache = InMemoryFloorTableCache();
    await OfflineOrderSqlite.instance.clear();
    await OfflineOrderSqlite.instance.close();
    OfflineOrderSqlite.directoryOverride = null;
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  test('Sub-Terminal Offline Mode saves Quick Sale to SQLite and blocks Dine-In API calls', () async {
    PosService.instance.client = MockClient((_) async => throw StateError('No HTTP allowed offline'));

    final cashRes = await PosService.instance.checkCashRegisterStatus(terminalId: 3, locationId: 10);
    expect(cashRes['requestSucceeded'], true);
    expect(cashRes['isOpen'], true);

    final quickRes = await PosService.instance.placeOrder(
      items: [
        CartItem(
          product: ProductModel(
            id: 42,
            name: 'Iced Coffee',
            price: 6.5,
            categoryId: 1,
            categoryName: 'Drinks',
          ),
          quantity: 2,
        ),
      ],
      orderType: PosService.typeQuickSale,
      orderStatus: PosService.statusPending,
      customerName: 'Alex',
    );
    expect(quickRes['success'], true);
    expect(quickRes['offline'], true);
    expect(quickRes['order_number'].toString(), startsWith('OFF-S3-'));

    final history = await OfflineOrderSqlite.instance.getOfflineOrdersHistory(businessId: '100');
    expect(history['total'], 1);

    final dineRes = await PosService.instance.placeOrder(
      items: [
        CartItem(
          product: ProductModel(
            id: 42,
            name: 'Iced Coffee',
            price: 6.5,
            categoryId: 1,
            categoryName: 'Drinks',
          ),
          quantity: 1,
        ),
      ],
      orderType: PosService.typeDineIn,
      orderStatus: PosService.statusKitchenIn,
      tableId: 5,
      tableName: 'Table 5',
    );
    expect(dineRes['success'], false);
  });

  testWidgets('Clicking a Dine-In table in Sub-Terminal Offline Mode shows Dine-In Not Available dialog', (tester) async {
    await FloorPlanState.instance.applySyncedFloorPlan(
      floors: [
        const FloorModel(id: 1, name: 'Main Hall'),
      ],
      tables: [
        TableModel(
          id: 1,
          floorId: 1,
          floorName: 'Main Hall',
          tableName: 'Table 1',
          status: 'Available',
          businessId: '100',
        ),
      ],
    );

    await tester.pumpWidget(const MaterialApp(home: DiningScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Table 1'));
    await tester.pumpAndSettle();

    expect(find.text('Dine-In Not Available'), findsOneWidget);
    expect(
      find.textContaining('Primary POS Offline Mode does not support Dine-In ordering from Sub-Terminals.'),
      findsOneWidget,
    );
    expect(find.textContaining('Please switch to Online Mode to use Dine-In functionality.'), findsOneWidget);
  });
}
