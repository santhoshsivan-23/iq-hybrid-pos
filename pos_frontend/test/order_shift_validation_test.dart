import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/data/floor_table_cache.dart';
import 'package:flutter_frontend/data/floor_table_repository.dart';
import 'package:flutter_frontend/data/product_cache.dart';
import 'package:flutter_frontend/data/product_repository.dart';
import 'package:flutter_frontend/models/category_model.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/models/product_model.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/dine_in_screen.dart';
import 'package:flutter_frontend/screens/quick_sale_screen.dart';
import 'package:flutter_frontend/services/cash_float_service.dart';
import 'package:flutter_frontend/services/category_service.dart';
import 'package:flutter_frontend/services/floor_table_service.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/product_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';
import 'package:flutter_frontend/state/product_catalog.dart';
import 'package:flutter_frontend/widgets/cash_float/open_shift_dialog.dart';
import 'package:flutter_frontend/widgets/cash_float/register_closed_dialog.dart';

const _user = UserModel(
  id: 1,
  businessId: '100',
  companyName: 'Test Restaurant',
  username: 'Admin',
  email: 'admin@test.com',
  phone: '1234567890',
  industry: 'Restaurant',
  role: 'Admin',
);

const _primaryTerminal = TerminalModel(
  id: 1,
  businessId: '100',
  terminalName: 'Front Counter',
  terminalCode: 'POS-01',
  terminalType: 'Primary',
  status: 'Active',
  printReceipt: true,
);

const _subTerminal = TerminalModel(
  id: 2,
  businessId: '100',
  terminalName: 'Waiter Tablet',
  terminalCode: 'SUB-01',
  terminalType: 'Sub',
  status: 'Active',
  printReceipt: true,
);

class _MockFloorTableRepository extends FloorTableRepository {
  _MockFloorTableRepository() : super.forTesting();

  @override
  Future<CachedFloorPlan> loadCached(String businessId) async {
    return CachedFloorPlan(
      floors: [FloorModel(id: 1, name: 'Main Hall', tableCount: 1)],
      tables: [TableModel(id: 1, floorId: 1, tableName: 'Table 1', status: 'Available')],
      syncedAt: DateTime.now(),
    );
  }

  @override
  Future<FloorPlanSyncResult> syncAll({required String businessId}) async {
    return FloorPlanSyncResult.success(
      floors: [FloorModel(id: 1, name: 'Main Hall', tableCount: 1)],
      tables: [TableModel(id: 1, floorId: 1, tableName: 'Table 1', status: 'Available')],
      syncedAt: DateTime.now(),
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _setupPosState({
  required TerminalModel terminal,
  required MockClient client,
  bool initialShiftOpen = true,
}) async {
  SettingsService.setMockSqliteDb(null);
  ProductService.instance.client = client;
  CategoryService.instance.client = client;
  SettingsService.instance.client = client;
  FloorTableService.instance.client = client;
  OrderService.instance.client = client;
  CashFloatService.instance.client = client;
  TerminalService.instance.client = client;

  SharedPreferences.setMockInitialValues({
    AppConstants.prefToken: 'test-token',
    AppConstants.prefUser: _user.toJsonString(),
    AppConstants.prefTerminal: terminal.toJsonString(),
    SettingsService.prefGridColumnsKey: 4,
    SettingsService.prefTaxKey: 5.0,
    SettingsService.prefShowProductImagesKey: true,
  });

  await TerminalService.instance.loadStoredTerminal();
  CashFloatService.instance.isOpen.value = initialShiftOpen;

  final productCache = InMemoryProductCache();
  await productCache.replaceCatalog(
    businessId: '100',
    categories: [CategoryModel(id: 1, name: 'Starters')],
    products: [ProductModel(id: 1, name: 'Paneer Tikka', price: 150.0, categoryName: 'Starters')],
    syncedAt: DateTime.now(),
  );
  ProductRepository.instance.cache = productCache;
  ProductCatalog.instance.resolveBusinessId = () async => '100';
  await ProductCatalog.instance.resetForTests();
  await productCache.replaceCatalog(
    businessId: '100',
    categories: [CategoryModel(id: 1, name: 'Starters')],
    products: [ProductModel(id: 1, name: 'Paneer Tikka', price: 150.0, categoryName: 'Starters')],
    syncedAt: DateTime.now(),
  );
  await ProductCatalog.instance.ensureLoaded();

  final floorState = FloorPlanState.instance;
  floorState.repository = _MockFloorTableRepository();
  floorState.resolveBusinessId = () async => '100';
  await floorState.resetForTests();
  await floorState.ensureLoaded();
}

MockClient _closedShiftOrderClient({
  required String terminalType,
  required List<Map<String, dynamic>> postedOrders,
}) {
  return MockClient((request) async {
    final path = request.url.path;

    if (path.startsWith('/api/payment-methods')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'payment_methods': [
            {'id': 1, 'name': 'Cash', 'code': 'cash', 'available_in': 'Both', 'is_enabled': 1},
            {'id': 2, 'name': 'Credit / Debit Card', 'code': 'card', 'available_in': 'POS', 'is_enabled': 1},
          ],
        }),
        200,
      );
    }

    if (path.startsWith('/api/settings')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'settings': {'tax_percentage': '5.0', 'product_grid_columns': 4, 'show_product_images': true},
        }),
        200,
      );
    }

    if (path.endsWith('/api/orders') && request.method == 'POST') {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      postedOrders.add(payload);
      return http.Response(
        jsonEncode({
          'success': false,
          'register_closed': true,
          'terminal_type': terminalType,
          'message': terminalType == 'Sub'
              ? 'Cash Register is not opened for today. Please open the Cash Register from the Primary Terminal before placing or completing orders.'
              : 'Cash Register shift is closed. Please open the Cash Register before placing or completing orders.',
        }),
        400,
      );
    }

    if (path.startsWith('/api/orders/active-table/')) {
      return http.Response(jsonEncode({'success': true, 'order': null}), 200);
    }

    return http.Response(jsonEncode({'success': true, 'orders': []}), 200);
  });
}

void main() {
  tearDown(() async {
    ProductService.instance.client = http.Client();
    CategoryService.instance.client = http.Client();
    SettingsService.instance.client = http.Client();
    FloorTableService.instance.client = http.Client();
    OrderService.instance.client = http.Client();
    CashFloatService.instance.client = http.Client();
    TerminalService.instance.client = http.Client();
    await TerminalService.instance.clearTerminal();
    CashFloatService.instance.isOpen.value = false;
  });

  testWidgets(
      'Dine-In Kitchen In and Complete Order show OpenShiftDialog and preserve table cart on Primary when controller rejects closed shift',
      (tester) async {
    final postedOrders = <Map<String, dynamic>>[];
    await _setupPosState(
      terminal: _primaryTerminal,
      client: _closedShiftOrderClient(terminalType: 'Primary', postedOrders: postedOrders),
      initialShiftOpen: true,
    );

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DineInScreen())),
    );
    await _settle(tester);

    // Open Table 1 and add Paneer Tikka to the cart
    await tester.tap(find.text('Table 1'));
    await _settle(tester);
    await tester.tap(find.text('Paneer Tikka').first);
    await _settle(tester);

    // 1. Action 1: Dine-In -> Kitchen In
    await tester.tap(find.text('Kitchen In'));
    await _settle(tester);

    expect(postedOrders.length, 1);
    expect(postedOrders.last['order_type'], 'DineIn');
    expect(postedOrders.last['order_status'], 'KitchenIn');
    expect(CashFloatService.instance.isOpen.value, isFalse);
    expect(find.byType(OpenShiftDialog), findsOneWidget);
    expect(find.text('Open Cash Register'), findsOneWidget);

    // Cancel OpenShiftDialog -> table & cart item stay intact
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await _settle(tester);
    expect(find.byType(OpenShiftDialog), findsNothing);
    expect(find.text('Paneer Tikka'), findsWidgets);

    // 2. Action 2: Dine-In -> Complete -> Payment Selection (Card)
    await tester.tap(find.text('Complete'));
    await _settle(tester);
    await tester.tap(find.text('Credit / Debit Card'));
    await _settle(tester);
    await tester.tap(find.text('Confirm & Complete'));
    await _settle(tester);

    expect(postedOrders.length, 2);
    expect(postedOrders.last['order_type'], 'DineIn');
    expect(postedOrders.last['payment_method'], 'Credit / Debit Card');
    expect(find.byType(OpenShiftDialog), findsOneWidget);
    expect(CashFloatService.instance.isOpen.value, isFalse);
  });

  testWidgets(
      'Quick Sale Pending Orders and Complete Order show RegisterClosedDialog and preserve cart on Subterminal when controller rejects closed shift',
      (tester) async {
    final postedOrders = <Map<String, dynamic>>[];
    await _setupPosState(
      terminal: _subTerminal,
      client: _closedShiftOrderClient(terminalType: 'Sub', postedOrders: postedOrders),
      initialShiftOpen: true,
    );

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: QuickSaleScreen())),
    );
    await _settle(tester);

    // Add Paneer Tikka to Quick Sale cart
    await tester.tap(find.text('Paneer Tikka').first);
    await _settle(tester);

    // 3. Action 3: Quick Sale -> Pending Orders (local isOpen stale true -> controller rejects)
    await tester.tap(find.text('Place Order'));
    await _settle(tester);
    await tester.tap(find.text('Pending Order'));
    await _settle(tester);

    expect(postedOrders.length, 1);
    expect(postedOrders.last['order_type'], 'QuickSale');
    expect(postedOrders.last['order_status'], 'Pending');
    expect(CashFloatService.instance.isOpen.value, isFalse);
    expect(find.byType(RegisterClosedDialog), findsOneWidget);
    expect(find.text('Cash Register Closed'), findsOneWidget);

    await tester.tap(find.text('Understood'));
    await _settle(tester);
    expect(find.byType(RegisterClosedDialog), findsNothing);
    // Cart must remain intact after rejection
    expect(find.text('Place Order'), findsOneWidget);

    // 4. Action 4: Quick Sale -> Complete Order -> Payment Selection (Card)
    await tester.tap(find.text('Place Order'));
    await _settle(tester);
    await tester.tap(find.text('Complete Order'));
    await _settle(tester);
    await tester.tap(find.text('Credit / Debit Card'));
    await _settle(tester);
    await tester.tap(find.text('Confirm & Complete'));
    await _settle(tester);

    expect(postedOrders.length, 2);
    expect(postedOrders.last['order_type'], 'QuickSale');
    expect(postedOrders.last['order_status'], 'Completed');
    expect(postedOrders.last['payment_method'], 'Credit / Debit Card');
    expect(find.byType(RegisterClosedDialog), findsOneWidget);
    expect(CashFloatService.instance.isOpen.value, isFalse);
  });
}
