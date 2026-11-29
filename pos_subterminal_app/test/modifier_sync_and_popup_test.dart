import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_subterminal_app/constants/app_constants.dart';
import 'package:pos_subterminal_app/data/product_cache.dart';
import 'package:pos_subterminal_app/data/product_cache_sqlite.dart';
import 'package:pos_subterminal_app/data/product_repository.dart';
import 'package:pos_subterminal_app/models/models.dart';
import 'package:pos_subterminal_app/screens/order_composer_screen.dart';
import 'package:pos_subterminal_app/services/image_sync_service.dart';
import 'package:pos_subterminal_app/services/pos_service.dart';
import 'package:pos_subterminal_app/services/settings_service.dart';
import 'package:pos_subterminal_app/state/product_catalog.dart';
import 'package:pos_subterminal_app/widgets/product_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const _kTransparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory imagesDir;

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

    tempDir = Directory.systemTemp.createTempSync('sub_mod_sync_test_');
    imagesDir = Directory('${tempDir.path}/product_images');
    imagesDir.createSync(recursive: true);
    ImageSyncService.setImagesDirPath(imagesDir.path);

    ProductRepository.instance.cache = InMemoryProductCache();
    SqliteProductCache.directoryOverride = null;
    ProductCatalog.instance.resolveBusinessId = () async => '100';
    await ProductCatalog.instance.resetForTests();

    SettingsService.setMockSqliteDb(null);
    await SettingsService.instance.resetForTests();

    await PosService.instance.selectTerminal(
      const TerminalModel(
        id: 12,
        businessId: '100',
        terminalName: 'Sub-1',
        terminalCode: 'SUB-1',
        terminalType: TerminalModel.typeSub,
        status: 'Active',
      ),
    );
  });

  tearDown(() async {
    await ProductCatalog.instance.resetForTests();
    ProductRepository.instance.cache = InMemoryProductCache();
    SqliteProductCache.directoryOverride = null;
    ImageSyncService.setImagesDirPath(null);
    PosService.instance.client = http.Client();
    await PosService.instance.clearTerminal();
    await SettingsService.instance.resetForTests();
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test(
    'SqliteProductCache v7 stores modifiers, modifier sets, and local images without duplicates and syncDelta updates targeted items cleanly',
    () async {
      ffi.sqfliteFfiInit();
      SqliteProductCache.directoryOverride = tempDir.path;
      ProductRepository.instance.cache = SqliteProductCache();
      await ProductCatalog.instance.resetForTests();

      var modPrice = 30.0;
      var syncDeltaPhase = false;
      var imageFetchCount = 0;
      var fullProductsFetchCount = 0;

      PosService.instance.client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/uploads/burger.png') {
          imageFetchCount++;
          return http.Response.bytes(_kTransparentPng, 200);
        }
        if (path == '/api/categories') {
          return http.Response(
            jsonEncode({
              'success': true,
              'categories': [
                {'id': 1, 'name': 'Burgers', 'status': 'Active'},
              ],
            }),
            200,
          );
        }
        if (path == '/api/products') {
          fullProductsFetchCount++;
          return http.Response(
            jsonEncode({
              'success': true,
              'products': [
                {
                  'id': 10,
                  'name': 'Classic Burger',
                  'category_id': 1,
                  'category_name': 'Burgers',
                  'price': 150.0,
                  'status': 'Active',
                  'stock_status': 'InStock',
                  'product_type': 'normal',
                  'image_url': '/uploads/burger.png',
                },
                {
                  'id': 20,
                  'name': 'Unchanged Fries',
                  'category_id': 1,
                  'category_name': 'Burgers',
                  'price': 80.0,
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
        if (path == '/api/modifiers/sync-bundle') {
          return http.Response(
            jsonEncode({
              'success': true,
              'modifiers': [
                {
                  'id': 101,
                  'name': 'Cheddar',
                  'price': modPrice,
                  'status': 'Active',
                },
                {
                  'id': 102,
                  'name': 'Jalapeno',
                  'price': 15.0,
                  'status': 'Active',
                },
              ],
              'modifier_sets': [
                {
                  'id': 201,
                  'name': 'Cheese Choice',
                  'min_selection': 1,
                  'max_selection': 1,
                  'status': 'Active',
                  'display_order': 1,
                  'product_ids': [10],
                  'modifier_ids': [101, 102],
                },
              ],
            }),
            200,
          );
        }
        if (path == '/api/products/sync-delta') {
          expect(syncDeltaPhase, isTrue);
          return http.Response(
            jsonEncode({
              'success': true,
              'has_changes': true,
              'server_time': '2026-01-01T12:00:00.000Z',
              'upserted_products': const [],
              'deleted_product_ids': const [],
              'synced_product_ids': const [],
              'upserted_modifiers': [
                {
                  'id': 101,
                  'name': 'Aged Cheddar',
                  'price': 45.0,
                  'status': 'Active',
                },
              ],
              'deleted_modifier_ids': [102],
              'synced_modifier_ids': [101, 102],
              'upserted_modifier_sets': [
                {
                  'id': 201,
                  'name': 'Cheese Choice',
                  'min_selection': 1,
                  'max_selection': 1,
                  'status': 'Active',
                  'display_order': 1,
                  'product_ids': [10],
                  'modifier_ids': [101],
                },
              ],
              'deleted_modifier_set_ids': const [],
              'synced_modifier_set_ids': [201],
            }),
            200,
          );
        }
        if (path == '/api/products/sync-ack') {
          return http.Response(jsonEncode({'success': true}), 200);
        }
        return http.Response('{}', 404);
      });

      final loaded = await ProductCatalog.instance.refresh(forceFull: true);
      expect(loaded, isTrue);
      expect(fullProductsFetchCount, 1);
      expect(imageFetchCount, 1);

      final burger = ProductCatalog.instance.productById(10)!;
      expect(burger.localImagePath, isNotNull);
      expect(File(burger.localImagePath!).existsSync(), isTrue);

      final resolvedSets = ProductCatalog.instance.getModifierSetsForProduct(burger);
      expect(resolvedSets, hasLength(1));
      expect(resolvedSets.single.modifiers.map((m) => m.name), ['Cheddar', 'Jalapeno']);

      // Run delta sync -> must NOT refetch /api/products or image!
      syncDeltaPhase = true;
      final deltaOk = await ProductCatalog.instance.syncPendingUpdates();
      expect(deltaOk, isTrue);
      expect(fullProductsFetchCount, 1);
      expect(imageFetchCount, 1);

      // Reopen cold from SQLite to confirm zero duplicate rows and durable modifier update.
      ProductCatalog.instance.endSession();
      ProductRepository.instance.cache = SqliteProductCache();
      await ProductCatalog.instance.ensureLoaded();

      final reopenedBurger = ProductCatalog.instance.productById(10)!;
      final reopenedSets = ProductCatalog.instance.getModifierSetsForProduct(reopenedBurger);
      expect(reopenedSets, hasLength(1));
      expect(reopenedSets.single.modifiers.map((m) => '${m.name}:${m.price}'), [
        'Aged Cheddar:45.0',
      ]);

      // Confirm SQLite join tables have zero duplicate mappings.
      final db = await ffi.databaseFactoryFfi.openDatabase(
        '${tempDir.path}/pos_product_catalog.db',
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      final modSetProdRows = await db.query('modifier_set_products');
      final modSetModRows = await db.query('modifier_set_modifiers');
      await db.close();
      expect(modSetProdRows, hasLength(1));
      expect(modSetModRows, hasLength(1));
    },
  );

  testWidgets(
    'ProductModifierSelectionDialog, ComboModifierSelectionDialog, local ProductImage, and 409 PRODUCT_SYNC_REQUIRED cart recovery work end to end',
    (tester) async {
      var modUpdated = false;
      var syncRequiredOnNextOrder = false;
      Map<String, dynamic>? finalSubmittedOrder;

      // Also verify ProductImage renders offline local file cleanly without network calls.
      final localTestImg = File('${imagesDir.path}/local_card.png');
      localTestImg.writeAsBytesSync(_kTransparentPng);

      PosService.instance.client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/categories') {
          return http.Response(
            jsonEncode({
              'success': true,
              'categories': [
                {'id': 1, 'name': 'Mains', 'status': 'Active'},
              ],
            }),
            200,
          );
        }
        if (path == '/api/products') {
          return http.Response(
            jsonEncode({
              'success': true,
              'products': [
                {
                  'id': 1,
                  'name': 'Custom Pizza',
                  'category_id': 1,
                  'category_name': 'Mains',
                  'price': 200.0,
                  'status': 'Active',
                  'stock_status': 'InStock',
                  'product_type': 'normal',
                },
                {
                  'id': 2,
                  'name': 'Cola',
                  'category_id': 1,
                  'category_name': 'Mains',
                  'price': 50.0,
                  'status': 'Active',
                  'stock_status': 'InStock',
                  'product_type': 'normal',
                },
                {
                  'id': 3,
                  'name': 'Pizza Meal',
                  'category_id': 1,
                  'category_name': 'Mains',
                  'price': 230.0,
                  'status': 'Active',
                  'stock_status': 'InStock',
                  'product_type': 'combo',
                  'combo_items': [
                    {
                      'id': 1,
                      'name': 'Custom Pizza',
                      'price': 200.0,
                      'status': 'Active',
                      'stock_status': 'InStock',
                      'product_type': 'normal',
                    },
                    {
                      'id': 2,
                      'name': 'Cola',
                      'price': 50.0,
                      'status': 'Active',
                      'stock_status': 'InStock',
                      'product_type': 'normal',
                    },
                  ],
                },
              ],
              'pagination': {'page': 1, 'totalPages': 1},
            }),
            200,
          );
        }
        if (path == '/uploads/pizza.png') {
          return http.Response.bytes(_kTransparentPng, 200);
        }
        if (path == '/api/modifiers/sync-bundle') {
          return http.Response(
            jsonEncode({
              'success': true,
              'modifiers': [
                {'id': 11, 'name': 'Thin Crust', 'price': 0.0, 'status': 'Active'},
                {'id': 12, 'name': 'Pan Crust', 'price': 25.0, 'status': 'Active'},
                {'id': 13, 'name': 'Olives', 'price': modUpdated ? 35.0 : 20.0, 'status': 'Active'},
              ],
              'modifier_sets': [
                {
                  'id': 31,
                  'name': 'Crust Style',
                  'min_selection': 1,
                  'max_selection': 1,
                  'status': 'Active',
                  'display_order': 1,
                  'product_ids': [1],
                  'modifier_ids': [11, 12],
                },
                {
                  'id': 32,
                  'name': 'Extra Toppings',
                  'min_selection': 0,
                  'max_selection': 2,
                  'status': 'Active',
                  'display_order': 2,
                  'product_ids': [1],
                  'modifier_ids': [13],
                },
              ],
            }),
            200,
          );
        }
        if (path == '/api/products/sync-status') {
          return http.Response(
            jsonEncode({'success': true, 'sync_required': false}),
            200,
          );
        }
        if (path == '/api/products/sync-delta') {
          return http.Response(
            jsonEncode({
              'success': true,
              'has_changes': true,
              'server_time': '2026-01-01T12:05:00.000Z',
              'upserted_products': const [],
              'deleted_product_ids': const [],
              'synced_product_ids': const [],
              'upserted_modifiers': [
                {'id': 13, 'name': 'Olives', 'price': 35.0, 'status': 'Active'},
              ],
              'deleted_modifier_ids': const [],
              'synced_modifier_ids': [13],
              'upserted_modifier_sets': const [],
              'deleted_modifier_set_ids': const [],
              'synced_modifier_set_ids': const [],
            }),
            200,
          );
        }
        if (path == '/api/products/sync-ack') {
          return http.Response(jsonEncode({'success': true}), 200);
        }
        if (path == '/api/orders') {
          if (syncRequiredOnNextOrder) {
            syncRequiredOnNextOrder = false;
            modUpdated = true;
            return http.Response(
              jsonEncode({
                'success': false,
                'sync_required': true,
                'code': 'PRODUCT_SYNC_REQUIRED',
                'pending_modifier_ids': [13],
                'pending_count': 1,
                'message': 'Modifier Olives was updated.',
              }),
              409,
            );
          }
          finalSubmittedOrder = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'success': true, 'order_number': 'QS-500'}),
            200,
          );
        }
        return http.Response('{"success": true}', 200);
      });

      await tester.runAsync(() => ProductCatalog.instance.ensureLoaded());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 100,
              height: 100,
              child: ProductImage(
                product: ProductModel(
                  id: 99,
                  name: 'OfflineImg',
                  price: 10,
                  imageUrl: '/uploads/local_card.png',
                  localImagePath: localTestImg.path,
                ),
                fallback: const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: OrderComposerScreen(
            title: 'Quick Sale',
            subtitle: 'Walk-in order',
            submitLabel: 'Place Order',
            onSubmit: (items, customer) => PosService.instance.placeOrder(
              items: items,
              orderType: PosService.typeQuickSale,
              orderStatus: PosService.statusPending,
              customerName: customer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Local ProductImage renders offline placeholder/card cleanly inside grid tiles.
      expect(find.byType(ProductImage), findsWidgets);

      // 1) Customize Custom Pizza via ProductModifierSelectionDialog.
      await tester.tap(find.text('Custom Pizza'));
      await tester.pumpAndSettle();

      expect(find.text('Crust Style'), findsOneWidget);
      expect(find.text('Extra Toppings'), findsOneWidget);
      // Required single-select not chosen yet -> Add to Cart button disabled.
      final addBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Add to Cart'),
      );
      expect(addBtn.onPressed, isNull);

      await tester.tap(find.text('Pan Crust'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Olives'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add to Cart'));
      await tester.pumpAndSettle();

      // 2) Scroll GridView cleanly so Pizza Meal is fully inside the viewport, then customize it.
      await tester.drag(find.byType(GridView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pizza Meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pizza Meal'));
      await tester.pumpAndSettle();

      expect(find.text('Combo Qty'), findsOneWidget);
      await tester.tap(find.text('Thin Crust'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Combo'));
      await tester.pumpAndSettle();

      // Simulate server returning 409 PRODUCT_SYNC_REQUIRED when Place Order is tapped.
      syncRequiredOnNextOrder = true;
      await tester.tap(find.text('Place Order'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('subterminal_sync_update_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('subterminal_sync_update_btn')));
      await tester.pumpAndSettle();

      // Success confirmation shown -> Continue.
      expect(find.text('Menu Updated'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Re-submit order -> now succeeds with updated Olives price (35 instead of 20 -> Pizza 200+25+35 = 260).
      await tester.tap(find.text('Place Order'));
      await tester.pumpAndSettle();

      expect(finalSubmittedOrder, isNotNull);
      expect(finalSubmittedOrder!['order_status'], 'Pending');
      final orderItems = finalSubmittedOrder!['items'] as List;
      expect(orderItems, hasLength(2));
      expect(orderItems[0]['price'], 260.0);
      expect(orderItems[0]['modifiers'], hasLength(2));
      expect(orderItems[1]['combo_selections'], hasLength(2));
      expect(orderItems[1]['preserve_snapshot'], isTrue);
    },
  );
}
