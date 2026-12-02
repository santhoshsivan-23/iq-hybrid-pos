import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_subterminal_app/constants/app_constants.dart';
import 'package:pos_subterminal_app/data/floor_table_cache.dart';
import 'package:pos_subterminal_app/data/floor_table_cache_sqlite.dart';
import 'package:pos_subterminal_app/data/floor_table_repository.dart';
import 'package:pos_subterminal_app/data/product_cache.dart';
import 'package:pos_subterminal_app/data/product_repository.dart';
import 'package:pos_subterminal_app/models/models.dart';
import 'package:pos_subterminal_app/models/tax_model.dart';
import 'package:pos_subterminal_app/screens/order_composer_screen.dart';
import 'package:pos_subterminal_app/services/pos_service.dart';
import 'package:pos_subterminal_app/services/settings_service.dart';
import 'package:pos_subterminal_app/state/floor_plan_state.dart';
import 'package:pos_subterminal_app/state/product_catalog.dart';
import 'package:pos_subterminal_app/utils/order_pricing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Database settingsDb;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: jsonEncode({
        'id': 7,
        'name': 'Waiter',
        'email': 'waiter@test.com',
        'business_id': '100',
        'role': 'staff',
      }),
    });

    tempDir = await Directory.systemTemp.createTemp('sub_settings_test_');
    ffi.sqfliteFfiInit();
    settingsDb = await ffi.databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
    );
    await settingsDb.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    SettingsService.setMockSqliteDb(settingsDb);
    await SettingsService.instance.resetForTests();

    SqliteFloorTableCache.directoryOverride = tempDir.path;
    FloorTableRepository.instance.cache = SqliteFloorTableCache();
    FloorPlanState.instance.resolveBusinessId = () async => '100';
    await FloorPlanState.instance.resetForTests();

    ProductRepository.instance.cache = InMemoryProductCache();
    ProductCatalog.instance.resolveBusinessId = () async => '100';
    await ProductCatalog.instance.resetForTests();
  });

  tearDown(() async {
    await SettingsService.instance.resetForTests();
    SettingsService.setMockSqliteDb(null);
    await settingsDb.close();
    await FloorPlanState.instance.resetForTests();
    FloorTableRepository.instance.cache = InMemoryFloorTableCache();
    SqliteFloorTableCache.directoryOverride = null;
    await ProductCatalog.instance.resetForTests();
    PosService.instance.client = http.Client();
    await PosService.instance.clearTerminal();
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test(
    'SettingsService.syncSettings persists multi-tax, round-off, grid, and floors to SQLite without hitting /api/floors',
    () async {
      final requestedPaths = <String>[];
      PosService.instance.client = MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path == '/api/settings/sync') {
          return http.Response(
            jsonEncode({
              'success': true,
              'tax_percentage': 5.0,
              'round_off_enabled': true,
              'round_off_type': 'Round Up',
              'round_off_value': 0.50,
              'show_product_images': false,
              'product_grid_columns': 3,
              'active_tax_group_id': 11,
              'taxes': [
                {'id': 1, 'name': 'CGST', 'percentage': 2.5, 'status': 'Active'},
                {'id': 2, 'name': 'SGST', 'percentage': 2.5, 'status': 'Active'},
              ],
              'tax_groups': [
                {
                  'id': 11,
                  'name': 'GST 5%',
                  'status': 'Active',
                  'total_percentage': 5.0,
                  'taxes': [
                    {'id': 1, 'name': 'CGST', 'percentage': 2.5},
                    {'id': 2, 'name': 'SGST', 'percentage': 2.5},
                  ],
                },
              ],
              'floors': [
                {'id': 1, 'name': 'Main Hall', 'table_count': 2},
              ],
              'tables': [
                {
                  'id': 10,
                  'floor_id': 1,
                  'table_name': 'T1',
                  'status': 'Available',
                },
                {
                  'id': 11,
                  'floor_id': 1,
                  'table_name': 'T2',
                  'status': 'Reserved',
                  'has_active_order': true,
                  'active_order_id': 88,
                  'active_order_number': 'ORD-88',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final res = await SettingsService.instance.syncSettings();
      expect(res['success'], isTrue);
      expect(requestedPaths, ['/api/settings/sync']);

      // Reload strictly from SQLite in memory reset state to verify durable storage.
      await SettingsService.instance.resetForTests();
      expect(await SettingsService.instance.getLocalTax(), 5.0);
      final ro = await SettingsService.instance.getRoundOffSettings();
      expect(ro.enabled, isTrue);
      expect(ro.type, 'Round Up');
      expect(ro.value, 0.50);
      expect(await SettingsService.instance.getShowProductImages(), isFalse);
      expect(await SettingsService.instance.getProductGridColumns(), 3);

      final taxes = await SettingsService.instance.getLocalTaxes();
      expect(taxes.map((t) => '${t.name}:${t.percentage}'), ['CGST:2.5', 'SGST:2.5']);
      final group = await SettingsService.instance.getLocalActiveTaxGroup();
      expect(group, isNotNull);
      expect(group!.name, 'GST 5%');
      expect(group.taxes, hasLength(2));

      // Verify floors/tables were persisted to SQLite without any extra API call.
      FloorPlanState.instance.endSession();
      await FloorPlanState.instance.ensureLoaded();
      expect(requestedPaths, ['/api/settings/sync']);
      expect(FloorPlanState.instance.floors.single.name, 'Main Hall');
      expect(FloorPlanState.instance.tableById(11)?.activeOrderNumber, 'ORD-88');
    },
  );

  test(
    'OrderPricing computes multi-tax breakdown and exact round-off, and placeOrder omits all discount/coupon fields',
    () async {
      final taxGroup = TaxGroupModel(
        id: 11,
        name: 'GST 5%',
        totalPercentage: 5.0,
        taxes: const [
          TaxItemModel(id: 1, name: 'CGST', percentage: 2.5),
          TaxItemModel(id: 2, name: 'SGST', percentage: 2.5),
        ],
      );

      final breakdown = OrderPricing.computeTotals(
        subtotal: 100.10,
        taxPercentage: 5.0,
        taxGroup: taxGroup,
        roundOffEnabled: true,
        roundOffType: 'Round Up',
        roundOffValue: 0.50,
        items: const [OrderPricingItem(productId: 1, lineSubtotal: 100.10)],
      );

      expect(breakdown.subtotal, 100.10);
      expect(breakdown.taxBreakdown, hasLength(2));
      expect(breakdown.taxBreakdown[0].name, 'CGST');
      expect(breakdown.taxBreakdown[0].taxAmount, 2.50);
      expect(breakdown.taxBreakdown[1].name, 'SGST');
      expect(breakdown.taxBreakdown[1].taxAmount, 2.50);
      expect(breakdown.taxAmount, 5.00);
      expect(breakdown.totalIncludingGst, 105.10);
      expect(breakdown.roundOffAmount, closeTo(0.40, 0.0001));
      expect(breakdown.payableAmount, 105.50);

      Map<String, dynamic>? sentPayload;
      PosService.instance.client = MockClient((request) async {
        if (request.url.path == '/api/orders') {
          sentPayload = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'success': true, 'order_number': 'QS-101'}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final cart = [
        CartItem(
          product: const ProductModel(id: 1, name: 'Pasta', price: 100.10),
        ),
      ];
      final res = await PosService.instance.placeOrder(
        items: cart,
        orderType: PosService.typeQuickSale,
        orderStatus: PosService.statusPending,
        pricingBreakdown: breakdown,
      );

      expect(res['success'], isTrue);
      expect(sentPayload, isNotNull);
      expect(sentPayload!['discount_type'], 'none');
      expect(sentPayload!['discount_value'], 0.0);
      expect(sentPayload!['discount_amount'], 0.0);
      expect(sentPayload!.containsKey('coupon_code'), isFalse);
      expect(sentPayload!.containsKey('coupon_id'), isFalse);
      expect(sentPayload!['tax_group_id'], 11);
      expect(sentPayload!['tax_amount'], 5.00);
      expect(sentPayload!['grand_total'], 105.50);
      expect((sentPayload!['tax_breakdown'] as List).length, 2);
    },
  );

  testWidgets(
    'OrderComposerScreen renders synced multi-tax + round-off breakdown in cart sheet with zero discount/coupon controls',
    (tester) async {
      SettingsService.setMockSqliteDb(null);
      await SettingsService.instance.resetForTests();
      await SettingsService.instance.saveLocalTaxes(const [
        TaxItemModel(id: 1, name: 'CGST', percentage: 2.5),
        TaxItemModel(id: 2, name: 'SGST', percentage: 2.5),
      ]);
      const group = TaxGroupModel(
        id: 5,
        name: 'Dining GST',
        totalPercentage: 5.0,
        taxes: [
          TaxItemModel(id: 1, name: 'CGST', percentage: 2.5),
          TaxItemModel(id: 2, name: 'SGST', percentage: 2.5),
        ],
      );
      await SettingsService.instance.saveLocalTaxGroups(const [group]);
      await SettingsService.instance.saveLocalActiveTaxGroup(group);

      PosService.instance.client = MockClient((request) async {
        if (request.url.path == '/api/settings/sync') {
          return http.Response(
            jsonEncode({
              'success': true,
              'tax_percentage': 5.0,
              'round_off_enabled': true,
              'round_off_type': 'Round Up',
              'round_off_value': 1.00,
              'active_tax_group_id': 5,
              'taxes': [
                {'id': 1, 'name': 'CGST', 'percentage': 2.5, 'status': 'Active'},
                {'id': 2, 'name': 'SGST', 'percentage': 2.5, 'status': 'Active'},
              ],
              'tax_groups': [group.toJson()],
            }),
            200,
          );
        }
        if (request.url.path == '/api/categories') {
          return http.Response(jsonEncode({'success': true, 'categories': []}), 200);
        }
        if (request.url.path == '/api/products') {
          return http.Response(
            jsonEncode({
              'success': true,
              'products': [
                {
                  'id': 1,
                  'name': 'Espresso',
                  'price': 100.0,
                  'status': 'Active',
                  'stock_status': 'InStock',
                  'product_type': 'normal',
                },
              ],
              'pagination': {'page': 1, 'totalPages': 1},
            }),
            200,
          );
        }
        return http.Response('{"success": true}', 200);
      });

      await SettingsService.instance.syncSettings(includeFloorTableFallback: false);
      await ProductCatalog.instance.ensureLoaded();

      await tester.pumpWidget(
        MaterialApp(
          home: OrderComposerScreen(
            title: 'Quick Sale',
            subtitle: 'Walk-in order',
            submitLabel: 'Place Order',
            onSubmit: (_, _) async => {'success': true, 'order_number': 'QS-1'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Espresso'));
      await tester.pumpAndSettle();

      // Subtotal 100 + 2.5% CGST (2.50) + 2.5% SGST (2.50) = 105.00
      await tester.tap(find.text('1 item'));
      await tester.pumpAndSettle();

      expect(find.text('CGST (2.5%)'), findsOneWidget);
      expect(find.text('SGST (2.5%)'), findsOneWidget);
      expect(find.textContaining('Discount'), findsNothing);
      expect(find.textContaining('Coupon'), findsNothing);
    },
  );
}
