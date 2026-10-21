import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_frontend/models/category_model.dart';
import 'package:flutter_frontend/models/product_model.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/services/category_service.dart';
import 'package:flutter_frontend/services/product_service.dart';
import 'package:flutter_frontend/services/floor_table_service.dart';
import 'package:flutter_frontend/services/product_lookup_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/upload_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3: CategoryModel Tests', () {
    test('CategoryModel deserializes Firestore camelCase data correctly', () {
      final firestoreData = {
        'id': '105',
        'name': 'Beverages',
        'description': 'Hot and cold drinks',
        'status': 'Active',
        'createdAt': '2026-03-01T12:00:00.000Z',
        'updatedAt': '2026-03-02T15:30:00.000Z',
      };

      final cat = CategoryModel.fromJson(firestoreData);
      expect(cat.id, equals(105));
      expect(cat.name, equals('Beverages'));
      expect(cat.description, equals('Hot and cold drinks'));
      expect(cat.status, equals('Active'));
      expect(cat.isActive, isTrue);
      expect(cat.createdAt, equals('2026-03-01T12:00:00.000Z'));
      expect(cat.updatedAt, equals('2026-03-02T15:30:00.000Z'));
    });

    test('CategoryModel copyWith updates specified properties', () {
      final cat = CategoryModel(
        id: 1,
        name: 'Desserts',
        status: 'Active',
      );

      final updated = cat.copyWith(name: 'Pastries & Desserts', description: 'Freshly baked');
      expect(updated.id, equals(1));
      expect(updated.name, equals('Pastries & Desserts'));
      expect(updated.description, equals('Freshly baked'));
      expect(updated.status, equals('Active'));
    });
  });

  group('Phase 3: ProductModel & InventoryStats Tests', () {
    test('ProductModel parses Firestore camelCase properties accurately', () {
      final firestoreData = {
        'id': '450',
        'name': 'Cheeseburger Combo',
        'subtitle': 'With fries and drink',
        'categoryId': '12',
        'categoryName': 'Combos',
        'sku': 'BURGER-CB-01',
        'price': 14.99,
        'status': 'Active',
        'stockStatus': 'InStock',
        'imageUrl': 'https://firebasestorage.googleapis.com/v0/b/app/o/burger.jpg',
        'productType': 'combo',
        'createdAt': '2026-03-10T10:00:00.000Z',
      };

      final product = ProductModel.fromJson(firestoreData);
      expect(product.id, equals(450));
      expect(product.name, equals('Cheeseburger Combo'));
      expect(product.categoryId, equals(12));
      expect(product.categoryName, equals('Combos'));
      expect(product.sku, equals('BURGER-CB-01'));
      expect(product.scanCode, equals('BURGER-CB-01'));
      expect(product.price, equals(14.99));
      expect(product.isActive, isTrue);
      expect(product.isInStock, isTrue);
      expect(product.isSellable, isTrue);
      expect(product.isCombo, isTrue);
    });

    test('ProductModel availability flags respond correctly to OutOfStock and Inactive', () {
      final outOfStock = ProductModel(
        id: 1,
        name: 'Salmon Fillet',
        price: 22.0,
        status: 'Active',
        stockStatus: 'OutOfStock',
      );
      expect(outOfStock.isInStock, isFalse);
      expect(outOfStock.isOutOfStock, isTrue);
      expect(outOfStock.isSellable, isFalse);

      final inactive = ProductModel(
        id: 2,
        name: 'Seasonal Pumpkin Pie',
        price: 7.5,
        status: 'Inactive',
        stockStatus: 'InStock',
      );
      expect(inactive.isActive, isFalse);
      expect(inactive.isSellable, isFalse);
    });

    test('InventoryStats calculates totals and active items properly', () {
      final stats = InventoryStats(
        totalProducts: 45,
        totalCategories: 6,
        activeItems: 42,
      );
      expect(stats.totalProducts, equals(45));
      expect(stats.totalCategories, equals(6));
      expect(stats.activeItems, equals(42));
    });
  });

  group('Phase 3: FloorModel & TableModel Tests', () {
    test('FloorModel and TableModel parse Firestore camelCase data', () {
      final floorJson = {
        'id': '2',
        'name': 'Mezzanine',
        'tableCount': 8,
        'createdAt': '2026-03-12T08:00:00.000Z',
      };
      final floor = FloorModel.fromJson(floorJson);
      expect(floor.id, equals(2));
      expect(floor.name, equals('Mezzanine'));
      expect(floor.tableCount, equals(8));

      final tableJson = {
        'id': '204',
        'floorId': '2',
        'floorName': 'Mezzanine',
        'tableName': 'T-04',
        'status': 'Available',
        'hasActiveOrder': false,
        'qrUrl': 'https://iqpos.app/qr/204',
      };
      final table = TableModel.fromJson(tableJson);
      expect(table.id, equals(204));
      expect(table.floorId, equals(2));
      expect(table.floorName, equals('Mezzanine'));
      expect(table.tableName, equals('T-04'));
      expect(table.isAvailable, isTrue);
      expect(table.isInKitchen, isFalse);
    });

    test('TableModel identifies in-kitchen and reserved states', () {
      final reserved = TableModel(
        id: 10,
        floorId: 1,
        tableName: 'T-10',
        status: 'Reserved',
      );
      expect(reserved.isReserved, isTrue);
      expect(reserved.isAvailable, isFalse);

      final active = TableModel(
        id: 11,
        floorId: 1,
        tableName: 'T-11',
        hasActiveOrder: true,
        activeOrderId: 902,
      );
      expect(active.isInKitchen, isTrue);
      expect(active.isAvailable, isFalse);
    });
  });

  group('Phase 3: CategoryService & ProductService Client Fallback Tests', () {
    test('CategoryService getCategories utilizes client and parses payload', () async {
      final service = CategoryService.instance;
      service.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'categories': [
              {'id': 1, 'name': 'Pizzas'},
              {'id': 2, 'name': 'Pasta'},
            ],
            'pagination': {'total': 2, 'page': 1},
          }),
          200,
        );
      });

      final result = await service.getCategories();
      expect(result['success'], isTrue);
      final categories = result['categories'] as List<CategoryModel>;
      expect(categories.length, equals(2));
      expect(categories.first.name, equals('Pizzas'));
    });

    test('ProductService getProducts utilizes client and parses payload', () async {
      final service = ProductService.instance;
      service.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'products': [
              {
                'id': 101,
                'name': 'Margherita Pizza',
                'price': 12.50,
                'status': 'Active',
                'stock_status': 'InStock',
              },
            ],
            'pagination': {'total': 1, 'page': 1},
            'stats': {
              'totalProducts': 1,
              'totalCategories': 1,
              'activeItems': 1,
            },
          }),
          200,
        );
      });

      final result = await service.getProducts();
      expect(result['success'], isTrue);
      final products = result['products'] as List<ProductModel>;
      expect(products.length, equals(1));
      expect(products.first.name, equals('Margherita Pizza'));
      final stats = result['stats'] as InventoryStats;
      expect(stats.totalProducts, equals(1));
    });

    test('ProductService addProduct forwards categoryName and category_id in request', () async {
      final service = ProductService.instance;
      String? sentBody;
      service.client = MockClient((request) async {
        sentBody = request.body;
        return http.Response(
          jsonEncode({
            'success': true,
            'product': {
              'id': 102,
              'name': 'Garlic Bread',
              'category_id': 1,
              'category_name': 'Starters',
              'price': 6.50,
            },
          }),
          201,
        );
      });

      final result = await service.addProduct(
        name: 'Garlic Bread',
        categoryId: 1,
        categoryName: 'Starters',
        price: 6.50,
      );

      expect(result['success'], isTrue);
      expect(sentBody, isNotNull);
      final decoded = jsonDecode(sentBody!) as Map<String, dynamic>;
      expect(decoded['category_id'], equals(1));
      expect(decoded['category_name'], equals('Starters'));
    });

    test('ProductService updateProduct forwards categoryName and category_id in request', () async {
      final service = ProductService.instance;
      String? sentBody;
      service.client = MockClient((request) async {
        sentBody = request.body;
        return http.Response(
          jsonEncode({
            'success': true,
            'product': {
              'id': 102,
              'name': 'Garlic Bread',
              'category_id': 1,
              'category_name': 'Starters',
              'price': 7.00,
            },
          }),
          200,
        );
      });

      final result = await service.updateProduct(
        id: 102,
        name: 'Garlic Bread',
        categoryId: 1,
        categoryName: 'Starters',
        price: 7.00,
      );

      expect(result['success'], isTrue);
      expect(sentBody, isNotNull);
      final decoded = jsonDecode(sentBody!) as Map<String, dynamic>;
      expect(decoded['category_id'], equals(1));
      expect(decoded['category_name'], equals('Starters'));
    });

    test('FloorTableService getFloors and getTables use client fallback', () async {
      final service = FloorTableService.instance;
      service.client = MockClient((request) async {
        if (request.url.path.contains('floors')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'floors': [
                {'id': 1, 'name': 'Patio'},
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'tables': [
              {'id': 11, 'floor_id': 1, 'table_name': 'Patio-1'},
            ],
          }),
          200,
        );
      });

      final floorsRes = await service.getFloors(forceApi: true);
      expect(floorsRes['success'], isTrue);
      final floors = floorsRes['floors'] as List<FloorModel>;
      expect(floors.first.name, equals('Patio'));

      final tablesRes = await service.getTables();
      expect(tablesRes['success'], isTrue);
      final tables = tablesRes['tables'] as List<TableModel>;
      expect(tables.first.tableName, equals('Patio-1'));
    });
  });

  group('Phase 3: UploadService Image Sniffing Tests', () {
    test('UploadService detects PNG magic bytes', () {
      final pngHeader = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00];
      final mediaType = UploadService.sniffImageType(pngHeader);
      expect(mediaType, isNotNull);
      expect(mediaType!.type, equals('image'));
      expect(mediaType.subtype, equals('png'));
    });

    test('UploadService detects JPEG magic bytes', () {
      final jpegHeader = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];
      final mediaType = UploadService.sniffImageType(jpegHeader);
      expect(mediaType, isNotNull);
      expect(mediaType!.type, equals('image'));
      expect(mediaType.subtype, equals('jpeg'));
    });

    test('UploadService rejects non-image file formats', () {
      final textBytes = utf8.encode('Hello World, this is not an image');
      final mediaType = UploadService.sniffImageType(textBytes);
      expect(mediaType, isNull);
    });

    test('UploadService uploadBytes rejects invalid media types immediately', () async {
      final invalidBytes = [1, 2, 3, 4, 5];
      final result = await UploadService.instance.uploadBytes(invalidBytes, 'test.txt');
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('not a PNG, JPG, WEBP or GIF'));
    });
  });

  group('Phase 3: ProductLookupService & SettingsService Client Fallback Tests', () {
    test('ProductLookupService findByBarcode resolves product via client', () async {
      final service = ProductLookupService.instance;
      service.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'found': true,
            'product': {
              'id': 42,
              'name': 'Cold Coffee',
              'sku': 'CC-042',
              'price': 4.50,
              'status': 'Active',
            },
          }),
          200,
        );
      });

      final result = await service.findByBarcode('CC-042');
      expect(result.isFound, isTrue);
      expect(result.product?.id, equals(42));
      expect(result.product?.name, equals('Cold Coffee'));
    });

    test('SettingsService getPaymentMethods and togglePaymentMethod use client fallback', () async {
      final service = SettingsService.instance;
      service.client = MockClient((request) async {
        if (request.method == 'PUT') {
          return http.Response(jsonEncode({'success': true}), 200);
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'payment_methods': [
              {'id': 1, 'name': 'Cash', 'is_enabled': 1},
              {'id': 2, 'name': 'Card', 'is_enabled': 0},
            ],
          }),
          200,
        );
      });

      final methods = await service.getPaymentMethods();
      expect(methods.length, equals(2));
      expect(methods.first['name'], equals('Cash'));

      final toggled = await service.togglePaymentMethod(2, true);
      expect(toggled, isTrue);
    });
  });
}
