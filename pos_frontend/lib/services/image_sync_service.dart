import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../models/product_model.dart';

// ══════════════════════════════════════════════════════
//  IMAGE SYNC SERVICE
//
//  Downloads product images during a sync and stores them in
//  the app-specific private storage so the POS can display them
//  without any network connection.
//
//  Storage layout:
//    getApplicationSupportDirectory()/product_images/
//      product_<id>_<urlHash>.<ext>
//
//  The filename encodes both the product id and a hash of the
//  remote URL. When the URL changes the hash changes, the old
//  file is deleted and a fresh one is downloaded. When the URL
//  is cleared the file is deleted and localImagePath becomes null.
//
//  Concurrency is capped at [_maxConcurrent] so a full sync of
//  5,000 images does not open 5,000 HTTP connections at once.
// ══════════════════════════════════════════════════════

class ImageSyncService {
  ImageSyncService._();
  static final ImageSyncService instance = ImageSyncService._();

  /// Overridable for tests.
  @visibleForTesting
  http.Client client = http.Client();

  /// Maximum parallel image downloads during a sync.
  static const int _maxConcurrent = 8;

  /// Per-image download timeout.
  static const Duration _downloadTimeout = Duration(seconds: 20);

  static String? _cachedImagesDirPath;

  /// Cached images directory path if already resolved.
  static String? get cachedImagesDirPath => _cachedImagesDirPath;

  /// Explicitly sets the images directory path (useful for testing or early startup).
  static void setImagesDirPath(String path) {
    _cachedImagesDirPath = p.normalize(path);
  }

  /// Ensures the image storage directory is initialized and cached in memory.
  /// Resolves the platform directory (AppData on Windows, private storage on Android)
  /// and creates it if it doesn't exist yet. Safe to call multiple times.
  Future<String> initialize() async {
    final dir = await _imagesDir();
    return dir.path;
  }

  /// Opens the images directory in the platform's file explorer.
  /// On Windows, this opens Windows File Explorer directly at the `product_images` folder.
  Future<bool> openImagesFolder() async {
    try {
      final dir = await _imagesDir();
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir.path]);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('ImageSync: failed to open images folder: $e');
      return false;
    }
  }

  /// Returns diagnostic statistics about local cached product images.
  Future<Map<String, dynamic>> getCacheStats() async {
    try {
      final dir = await _imagesDir();
      var count = 0;
      var totalBytes = 0;
      if (dir.existsSync()) {
        final entities = dir.listSync();
        for (final entity in entities) {
          if (entity is File && p.basename(entity.path).startsWith('product_')) {
            count++;
            totalBytes += entity.lengthSync();
          }
        }
      }
      return {
        'path': dir.path,
        'count': count,
        'sizeBytes': totalBytes,
      };
    } catch (_) {
      return {
        'path': _cachedImagesDirPath ?? '',
        'count': 0,
        'sizeBytes': 0,
      };
    }
  }

  /// Synchronously checks if a cached image file for [productId] and [imageUrl] exists on disk.
  static String? getCachedLocalPath(int productId, String? imageUrl) {
    final dirPath = _cachedImagesDirPath;
    if (dirPath == null) return null;
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;

    if (imageUrl != null && imageUrl.trim().isNotEmpty) {
      final remoteUrl = imageUrl.trim();
      final urlHash = _hashUrl(remoteUrl);
      final ext = _extensionFromUrl(remoteUrl);
      final filename = 'product_${productId}_$urlHash$ext';
      final exactFile = File(p.normalize(p.join(dirPath, filename)));
      if (exactFile.existsSync()) {
        return exactFile.path;
      }
    }

    final prefix = 'product_${productId}_';
    try {
      final entities = dir.listSync();
      for (final entity in entities) {
        if (entity is File && p.basename(entity.path).startsWith(prefix)) {
          return p.normalize(entity.path);
        }
      }
    } catch (_) {}
    return null;
  }

  // ── Public API ─────────────────────────────────────────────

  /// Downloads missing/changed images for every product in [products] and
  /// returns the same list with [ProductModel.localImagePath] filled in.
  ///
  /// Products whose image has not changed since the last sync reuse the file
  /// already on disk — no request is made. Products whose [imageUrl] was
  /// cleared have their local file deleted.
  ///
  /// Failures are silent at the product level: a product whose download fails
  /// keeps [localImagePath] null, and the UI falls back to [imageUrl] over
  /// the network (or the emoji placeholder if that fails too).
  Future<List<ProductModel>> syncImages(List<ProductModel> products) async {
    if (products.isEmpty) return products;

    final dir = await _imagesDir();

    // Build a Set of filenames that the incoming catalogue wants to keep, so
    // we can delete anything that is no longer referenced at the end.
    final wantedFiles = <String>{};

    // Process in batches of [_maxConcurrent].
    final results = List<ProductModel>.filled(products.length, products.first);
    for (var start = 0; start < products.length; start += _maxConcurrent) {
      final end = (start + _maxConcurrent).clamp(0, products.length);
      final batch = products.sublist(start, end);

      final enriched = await Future.wait(
        batch.map((product) => _processProduct(product, dir)),
      );

      for (var i = 0; i < enriched.length; i++) {
        results[start + i] = enriched[i];
        final path = enriched[i].localImagePath;
        if (path != null) wantedFiles.add(p.basename(path));
      }
    }

    // Clean up any leftover image files that are no longer needed.
    unawaited(_pruneUnwanted(dir, wantedFiles));

    return results;
  }

  /// Deletes the local image file for a single product, if one exists.
  ///
  /// Called when a product is deleted from the catalogue so the image
  /// does not accumulate in storage indefinitely.
  Future<void> deleteLocalImage(int productId) async {
    try {
      final dir = await _imagesDir();
      final prefix = 'product_${productId}_';
      final entities = dir.listSync();
      for (final entity in entities) {
        if (entity is File && p.basename(entity.path).startsWith(prefix)) {
          await entity.delete();
          debugPrint('ImageSync: deleted image for product $productId');
        }
      }
    } catch (e) {
      debugPrint('ImageSync: could not delete image for product $productId: $e');
    }
  }

  // ── Internals ──────────────────────────────────────────────

  /// Resolves the directory where images are stored, creating it if needed.
  Future<Directory> _imagesDir() async {
    if (_cachedImagesDirPath != null) {
      final dir = Directory(_cachedImagesDirPath!);
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    // In unit/widget tests without path_provider mocks, use systemTemp directly
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test') ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      final fallback = Directory(
        p.normalize(p.join(Directory.systemTemp.path, 'pos_product_images')),
      );
      if (!fallback.existsSync()) {
        await fallback.create(recursive: true);
      }
      _cachedImagesDirPath = fallback.path;
      return fallback;
    }

    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.normalize(p.join(base.path, 'product_images')));
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _cachedImagesDirPath = dir.path;
      return dir;
    } catch (e) {
      debugPrint('ImageSync: getApplicationSupportDirectory unavailable: $e');
      final fallback = Directory(
        p.normalize(p.join(Directory.systemTemp.path, 'pos_product_images')),
      );
      if (!fallback.existsSync()) {
        await fallback.create(recursive: true);
      }
      _cachedImagesDirPath = fallback.path;
      return fallback;
    }
  }

  /// Processes a single product: downloads a new image if needed, deletes
  /// a stale one, and returns the product with [localImagePath] set.
  Future<ProductModel> _processProduct(ProductModel product, Directory dir) async {
    final remoteUrl = product.resolvedImageUrl?.trim();

    // No image → delete any existing local file and return with null path.
    if (remoteUrl == null || remoteUrl.isEmpty) {
      await deleteLocalImage(product.id);
      return _withLocalPath(product, null);
    }

    final urlHash = _hashUrl(remoteUrl);
    final ext = _extensionFromUrl(remoteUrl);
    final filename = 'product_${product.id}_$urlHash$ext';
    final file = File(p.normalize(p.join(dir.path, filename)));

    // File already exists for this URL → nothing to do.
    if (file.existsSync()) {
      return _withLocalPath(product, file.path);
    }

    // URL changed (or first sync) → delete any old file for this product.
    await deleteLocalImage(product.id);

    // Download and save.
    try {
      final response = await client
          .get(
            Uri.parse(remoteUrl),
            headers: AppConstants.apiHeaders,
          )
          .timeout(_downloadTimeout);

      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        await file.writeAsBytes(response.bodyBytes);
        debugPrint('ImageSync: saved ${file.path}');
        return _withLocalPath(product, file.path);
      } else {
        debugPrint(
          'ImageSync: download failed for product ${product.id} '
          '(status ${response.statusCode})',
        );
      }
    } catch (e) {
      debugPrint('ImageSync: error downloading image for product ${product.id}: $e');
    }

    // Download failed — keep remote URL as the fallback but no local path.
    return _withLocalPath(product, null);
  }

  /// Deletes any file in [dir] whose name is not in [wantedFiles].
  ///
  /// This removes images for products that were deleted from the catalogue on
  /// the server, so storage does not grow without bound across many syncs.
  Future<void> _pruneUnwanted(Directory dir, Set<String> wantedFiles) async {
    try {
      final entities = dir.listSync();
      for (final entity in entities) {
        if (entity is File) {
          final name = p.basename(entity.path);
          if (name.startsWith('product_') && !wantedFiles.contains(name)) {
            await entity.delete();
            debugPrint('ImageSync: pruned stale image $name');
          }
        }
      }
    } catch (e) {
      debugPrint('ImageSync: prune failed: $e');
    }
  }

  /// Returns a short, stable hash of [url] safe for use in filenames.
  static String _hashUrl(String url) {
    final bytes = utf8.encode(url);
    final digest = md5.convert(bytes);
    // First 8 hex chars is 4 bytes — more than enough to distinguish URLs.
    return digest.toString().substring(0, 8);
  }

  /// Extracts a file extension from [url], defaulting to `.jpg`.
  static String _extensionFromUrl(String url) {
    try {
      final path = Uri.parse(url).path;
      final ext = p.extension(path).toLowerCase();
      const valid = {'.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp'};
      return valid.contains(ext) ? ext : '.jpg';
    } catch (_) {
      return '.jpg';
    }
  }

  /// Returns [product] with [localImagePath] replaced by [path].
  ///
  /// Uses toJson/fromJson so no copyWith is needed and no field is missed when
  /// the model grows.
  static ProductModel _withLocalPath(ProductModel product, String? path) {
    return ProductModel.fromJson({
      ...product.toJson(),
      'local_image_path': path,
    });
  }
}
