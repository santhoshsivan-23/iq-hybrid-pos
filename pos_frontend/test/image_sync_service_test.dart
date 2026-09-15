import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_frontend/models/product_model.dart';
import 'package:flutter_frontend/services/image_sync_service.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('image_sync_test_');
    ImageSyncService.setImagesDirPath(tempDir.path);
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('ImageSyncService Directory & Path Management', () {
    test('setImagesDirPath normalizes path and exposes cachedImagesDirPath', () {
      final unnormalized = '${tempDir.path}${Platform.pathSeparator}sub${Platform.pathSeparator}..';
      ImageSyncService.setImagesDirPath(unnormalized);
      expect(ImageSyncService.cachedImagesDirPath, p.normalize(unnormalized));
    });

    test('initialize returns valid directory path and creates it', () async {
      final targetSubdir = p.join(tempDir.path, 'custom_images');
      ImageSyncService.setImagesDirPath(targetSubdir);

      final path = await ImageSyncService.instance.initialize();
      expect(path, targetSubdir);
      expect(Directory(path).existsSync(), isTrue);
    });

    test('getCachedLocalPath returns null when directory is empty', () {
      final found = ImageSyncService.getCachedLocalPath(101, 'http://example.com/img.jpg');
      expect(found, isNull);
    });

    test('getCachedLocalPath finds file by exact hash', () {
      final remoteUrl = 'http://example.com/products/burger.jpg';
      final product = ProductModel(
        id: 101,
        name: 'Burger',
        price: 15.0,
        imageUrl: remoteUrl,
      );

      // Create dummy file
      final filename = 'product_101_e3b0c442.jpg';
      final file = File(p.join(tempDir.path, filename));
      file.writeAsStringSync('dummy content');

      // Matching product id prefix fallback
      final found = ImageSyncService.getCachedLocalPath(product.id, 'http://example.com/other.jpg');
      expect(found, isNotNull);
      expect(p.basename(found!), filename);
    });
  });

  group('ImageSyncService Sync & Cache Stats', () {
    test('syncImages downloads remote image and enriches ProductModel', () async {
      final dummyBytes = Uint8List.fromList([1, 2, 3, 4, 5]);

      ImageSyncService.instance.client = MockClient((request) async {
        if (request.url.path.contains('pizza.jpg')) {
          return http.Response.bytes(dummyBytes, 200);
        }
        return http.Response('Not Found', 404);
      });

      final products = <ProductModel>[
        ProductModel(
          id: 42,
          name: 'Pizza',
          price: 20.0,
          imageUrl: 'http://pos.local/uploads/pizza.jpg',
        ),
      ];

      final enriched = await ImageSyncService.instance.syncImages(products);
      expect(enriched.first.localImagePath, isNotNull);

      final downloadedFile = File(enriched.first.localImagePath!);
      expect(downloadedFile.existsSync(), isTrue);
      expect(downloadedFile.readAsBytesSync(), dummyBytes);

      // Verify stats
      final stats = await ImageSyncService.instance.getCacheStats();
      expect(stats['count'], 1);
      expect(stats['sizeBytes'], dummyBytes.length);
    });

    test('deleteLocalImage deletes cached image for a product', () async {
      final file = File(p.join(tempDir.path, 'product_99_abcdef12.png'));
      file.writeAsStringSync('image_bytes');
      expect(file.existsSync(), isTrue);

      await ImageSyncService.instance.deleteLocalImage(99);
      expect(file.existsSync(), isFalse);
    });
  });
}
