import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/app_constants.dart';
import '../models/models.dart';
import 'pos_service.dart';

/// Downloads and caches product images on local app storage matching POS Front-End.
class ImageSyncService {
  ImageSyncService._();
  static final ImageSyncService instance = ImageSyncService._();

  http.Client? _clientOverride;

  @visibleForTesting
  http.Client get client => _clientOverride ?? PosService.instance.client;

  @visibleForTesting
  set client(http.Client value) => _clientOverride = value;

  static const int _maxConcurrent = 6;
  static const Duration _downloadTimeout = Duration(seconds: 20);
  static const String _stagingPrefix = '.staging_';

  static String? _cachedImagesDirPath;
  static int _tokenCounter = 0;

  Future<void>? _activeOp;

  static String? get cachedImagesDirPath => _cachedImagesDirPath;

  @visibleForTesting
  static void setImagesDirPath(String? path) {
    _cachedImagesDirPath = path == null ? null : p.normalize(path);
  }

  Future<String> initialize() async {
    final dir = await _imagesDir();
    return dir.path;
  }

  static String? canonicalImageKey(String? rawOrResolvedUrl) {
    final trimmed = rawOrResolvedUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uploadsMatch = RegExp(r'/uploads/[^?#\s]+').firstMatch(trimmed);
    if (uploadsMatch != null) {
      return uploadsMatch.group(0)!;
    }
    return trimmed;
  }

  static Set<String> _candidateUrlHashes(String imageUrl) {
    final trimmed = imageUrl.trim();
    final hashes = <String>{};
    final canonical = canonicalImageKey(trimmed);
    if (canonical != null && canonical.isNotEmpty) {
      hashes.add(_hashUrl(canonical));
    }
    if (trimmed.isNotEmpty) {
      hashes.add(_hashUrl(trimmed));
    }
    return hashes;
  }

  static String? getCachedLocalPath(int productId, String? imageUrl) {
    final dirPath = _cachedImagesDirPath;
    if (dirPath == null) return null;

    final remoteUrl = imageUrl?.trim();
    if (remoteUrl == null || remoteUrl.isEmpty) return null;

    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;

    final hashes = _candidateUrlHashes(remoteUrl);
    final ext = _extensionFromUrl(remoteUrl);

    for (final urlHash in hashes) {
      final legacyFile = File(
        p.normalize(p.join(dirPath, 'product_${productId}_$urlHash$ext')),
      );
      if (legacyFile.existsSync() && legacyFile.lengthSync() > 0) {
        return legacyFile.path;
      }
    }

    final prefix = 'product_${productId}_';
    try {
      final entities = dir.listSync();
      for (final entity in entities) {
        if (entity is File) {
          final name = p.basename(entity.path);
          if (!name.startsWith(prefix)) continue;
          for (final urlHash in hashes) {
            if ((name.contains('_$urlHash.') ||
                    name.startsWith('url_$urlHash.')) &&
                entity.lengthSync() > 0) {
              return p.normalize(entity.path);
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  final Map<String, Future<String?>> _inFlightDownloads = {};
  final Set<String> _permanentlyFailedKeys = {};

  Future<String?> ensureCachedLocally(ProductModel product) async {
    final remoteUrl = product.resolvedImageUrl?.trim();
    if (remoteUrl == null || remoteUrl.isEmpty) return null;

    final key = canonicalImageKey(remoteUrl) ?? remoteUrl;
    if (_permanentlyFailedKeys.contains(key)) return null;

    final cached = getCachedLocalPath(product.id, remoteUrl);
    if (cached != null && cached.isNotEmpty && File(cached).existsSync()) {
      return cached;
    }

    if (_inFlightDownloads.containsKey(key)) {
      return _inFlightDownloads[key];
    }

    final future = () async {
      try {
        final dir = await _imagesDir();
        final syncToken = _nextSyncToken();
        final filename = await _downloadProductToDir(
          product,
          dir,
          syncToken: syncToken,
        );
        if (filename != null) {
          return p.normalize(p.join(dir.path, filename));
        } else {
          _permanentlyFailedKeys.add(key);
          return null;
        }
      } catch (e) {
        debugPrint(
            'ImageSync: ensureCachedLocally failed for product ${product.id}: $e');
        return null;
      } finally {
        _inFlightDownloads.remove(key);
      }
    }();

    _inFlightDownloads[key] = future;
    return future;
  }

  /// Complete image synchronization on full refresh (stage -> delete old -> swap).
  Future<List<ProductModel>> replaceAllImages(List<ProductModel> products) {
    return _runExclusive(() async {
      _permanentlyFailedKeys.clear();
      final dir = await _imagesDir();
      _cleanupStaleStagingDirs(dir);

      final hasAnyRemoteImage = products.any(
        (prod) => (prod.resolvedImageUrl?.trim().isNotEmpty ?? false),
      );
      if (products.isEmpty || !hasAnyRemoteImage) {
        _deleteAllImageFiles(dir);
        if (products.isEmpty) return const <ProductModel>[];
        return products
            .map((prod) => _withLocalPath(prod, null))
            .toList(growable: false);
      }

      final syncToken = _nextSyncToken();
      final stagingDir = Directory(
        p.normalize(p.join(dir.path, '$_stagingPrefix$syncToken')),
      );
      stagingDir.createSync(recursive: true);

      final stagedFilenames = List<String?>.filled(products.length, null);

      try {
        for (var start = 0; start < products.length; start += _maxConcurrent) {
          final end = (start + _maxConcurrent).clamp(0, products.length);
          final batchIndices = List<int>.generate(end - start, (i) => start + i);

          final downloadedNames = await Future.wait(
            batchIndices.map(
              (idx) => _downloadProductToDir(
                products[idx],
                stagingDir,
                syncToken: syncToken,
              ),
            ),
          );

          for (var i = 0; i < batchIndices.length; i++) {
            stagedFilenames[batchIndices[i]] = downloadedNames[i];
          }
        }

        _deleteAllImageFiles(dir);

        final pathByProductId = <int, String?>{};
        final enriched = List<ProductModel>.generate(
          products.length,
          (i) => products[i],
        );

        for (var i = 0; i < products.length; i++) {
          final product = products[i];
          final filename = stagedFilenames[i];
          String? finalPath;

          if (filename != null) {
            final stagedFile =
                File(p.normalize(p.join(stagingDir.path, filename)));
            final destPath = p.normalize(p.join(dir.path, filename));
            if (stagedFile.existsSync() && _moveFileSync(stagedFile, destPath)) {
              finalPath = destPath;
            }
          }

          pathByProductId[product.id] = finalPath;
          enriched[i] = _withLocalPath(product, finalPath);
        }

        for (var i = 0; i < enriched.length; i++) {
          final product = enriched[i];
          if (product.comboItems.isEmpty) continue;
          final updatedComboItems = product.comboItems.map((item) {
            if (pathByProductId.containsKey(item.id)) {
              return _withLocalPath(item, pathByProductId[item.id]);
            }
            return item;
          }).toList(growable: false);
          enriched[i] = product.copyWith(comboItems: updatedComboItems);
        }

        return enriched;
      } finally {
        _safeDeleteDirectory(stagingDir);
      }
    });
  }

  /// Incremental image synchronization for changed/deleted products ONLY.
  Future<List<ProductModel>> syncDeltaImages({
    required List<ProductModel> upsertedProducts,
    required List<int> deletedProductIds,
    required Map<int, ProductModel> existingById,
  }) {
    return _runExclusive(() async {
      final dir = await _imagesDir();

      for (final deletedId in deletedProductIds) {
        final prevPath = existingById[deletedId]?.localImagePath;
        _deleteProductImagesInternal(dir, deletedId, extraPath: prevPath);
      }

      if (upsertedProducts.isEmpty) {
        return const <ProductModel>[];
      }

      final results = List<ProductModel>.generate(
        upsertedProducts.length,
        (i) => upsertedProducts[i],
      );

      for (var start = 0;
          start < upsertedProducts.length;
          start += _maxConcurrent) {
        final end = (start + _maxConcurrent).clamp(0, upsertedProducts.length);
        final batchIndices = List<int>.generate(end - start, (i) => start + i);

        final processed = await Future.wait(
          batchIndices.map((idx) async {
            final product = upsertedProducts[idx];
            final existing = existingById[product.id];
            final prevKey = canonicalImageKey(
              existing?.imageUrl ?? existing?.resolvedImageUrl,
            );
            final nextKey = canonicalImageKey(
              product.imageUrl ?? product.resolvedImageUrl,
            );
            final nextUrl = product.resolvedImageUrl?.trim();
            final prevPath = existing?.localImagePath;

            if (nextUrl == null || nextUrl.isEmpty || nextKey == null) {
              _deleteProductImagesInternal(dir, product.id, extraPath: prevPath);
              return _withLocalPath(product, null);
            }

            if (prevKey == nextKey &&
                prevPath != null &&
                prevPath.isNotEmpty) {
              final existingFile = File(prevPath);
              if (existingFile.existsSync() && existingFile.lengthSync() > 0) {
                return _withLocalPath(product, p.normalize(existingFile.path));
              }
            }

            final diskMatch = getCachedLocalPath(product.id, nextUrl);
            if (diskMatch != null && diskMatch.isNotEmpty) {
              final diskFile = File(diskMatch);
              if (diskFile.existsSync() && diskFile.lengthSync() > 0) {
                _deleteProductImagesInternal(
                  dir,
                  product.id,
                  keepFilename: p.basename(diskFile.path),
                );
                return _withLocalPath(product, p.normalize(diskFile.path));
              }
            }

            _permanentlyFailedKeys.remove(nextKey);
            final syncToken = _nextSyncToken();
            final newFilename = await _downloadProductToDir(
              product,
              dir,
              syncToken: syncToken,
            );
            final newPath = newFilename != null
                ? p.normalize(p.join(dir.path, newFilename))
                : null;

            _deleteProductImagesInternal(
              dir,
              product.id,
              keepFilename: newFilename,
              extraPath: prevPath != null && p.normalize(prevPath) != newPath
                  ? prevPath
                  : null,
            );

            return _withLocalPath(product, newPath);
          }),
        );

        for (var i = 0; i < batchIndices.length; i++) {
          results[batchIndices[i]] = processed[i];
        }
      }

      return results;
    });
  }

  Future<void> clearAllImages() {
    return _runExclusive(() async {
      _permanentlyFailedKeys.clear();
      final dir = await _imagesDir();
      _deleteAllImageFiles(dir);
      _cleanupStaleStagingDirs(dir);
    });
  }

  Future<T> _runExclusive<T>(Future<T> Function() action) async {
    final prev = _activeOp;
    final completer = Completer<void>();
    _activeOp = completer.future;
    if (prev != null) {
      await prev;
    }
    try {
      return await action();
    } finally {
      if (identical(_activeOp, completer.future)) {
        _activeOp = null;
      }
      completer.complete();
    }
  }

  static String _nextSyncToken() {
    _tokenCounter++;
    return '${DateTime.now().microsecondsSinceEpoch}_$_tokenCounter';
  }

  Future<Directory> _imagesDir() async {
    if (_cachedImagesDirPath != null) {
      final dir = Directory(_cachedImagesDirPath!);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir;
    }

    if (Platform.environment.containsKey('FLUTTER_TEST') ||
        _isTestBindingActive()) {
      final fallback = Directory(
        p.normalize(p.join(Directory.systemTemp.path, 'pos_sub_product_images')),
      );
      if (!fallback.existsSync()) {
        fallback.createSync(recursive: true);
      }
      _cachedImagesDirPath = fallback.path;
      return fallback;
    }

    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.normalize(p.join(base.path, 'product_images')));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _cachedImagesDirPath = dir.path;
      return dir;
    } catch (e) {
      debugPrint('ImageSync: getApplicationSupportDirectory unavailable: $e');
      final fallback = Directory(
        p.normalize(p.join(Directory.systemTemp.path, 'pos_sub_product_images')),
      );
      if (!fallback.existsSync()) {
        fallback.createSync(recursive: true);
      }
      _cachedImagesDirPath = fallback.path;
      return fallback;
    }
  }

  static bool _isTestBindingActive() {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  Future<String?> _downloadProductToDir(
    ProductModel product,
    Directory targetDir, {
    required String syncToken,
  }) async {
    final remoteUrl = product.resolvedImageUrl?.trim();
    if (remoteUrl == null || remoteUrl.isEmpty) return null;

    final uri = Uri.tryParse(remoteUrl);
    if (uri == null || !uri.hasScheme) return null;

    final urlHash = _hashUrl(canonicalImageKey(remoteUrl) ?? remoteUrl);

    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final response = await client
            .get(uri, headers: AppConstants.apiHeaders)
            .timeout(_downloadTimeout);

        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final contentType =
              (response.headers['content-type'] ?? '').toLowerCase();
          if (contentType.contains('text/html') ||
              contentType.contains('application/json') ||
              contentType.contains('text/plain')) {
            return null;
          }

          final ext = _extensionFromContentType(contentType) ??
              _extensionFromUrl(remoteUrl);
          final filename = 'product_${product.id}_${syncToken}_$urlHash$ext';
          final file = File(p.normalize(p.join(targetDir.path, filename)));
          file.writeAsBytesSync(response.bodyBytes, flush: true);
          return filename;
        }

        if (response.statusCode >= 400 && response.statusCode < 500) {
          return null;
        }
      } catch (e) {
        debugPrint(
            'ImageSync: error downloading image for product ${product.id}: $e');
      }

      if (attempt < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    return null;
  }

  void _deleteAllImageFiles(Directory dir) {
    try {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is File && p.basename(entity.path).startsWith('product_')) {
          _deleteFileAndEvict(entity);
        }
      }
    } catch (_) {}
  }

  void _deleteProductImagesInternal(
    Directory dir,
    int productId, {
    String? keepFilename,
    String? extraPath,
  }) {
    try {
      if (dir.existsSync()) {
        final prefix = 'product_${productId}_';
        for (final entity in dir.listSync()) {
          if (entity is File) {
            final name = p.basename(entity.path);
            if (name.startsWith(prefix) && name != keepFilename) {
              _deleteFileAndEvict(entity);
            }
          }
        }
      }

      if (extraPath != null && extraPath.isNotEmpty) {
        final extraFile = File(p.normalize(extraPath));
        if (extraFile.existsSync()) {
          _deleteFileAndEvict(extraFile);
        }
      }
    } catch (_) {}
  }

  void _deleteFileAndEvict(File file) {
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
    try {
      PaintingBinding.instance.imageCache.evict(FileImage(file));
    } catch (_) {}
  }

  bool _moveFileSync(File source, String destPath) {
    try {
      source.renameSync(destPath);
      return true;
    } catch (_) {
      try {
        source.copySync(destPath);
        if (source.existsSync()) source.deleteSync();
        return true;
      } catch (_) {
        return false;
      }
    }
  }

  void _cleanupStaleStagingDirs(Directory dir) {
    try {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is Directory &&
            p.basename(entity.path).startsWith(_stagingPrefix)) {
          _safeDeleteDirectory(entity);
        }
      }
    } catch (_) {}
  }

  void _safeDeleteDirectory(Directory dir) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  }

  static String _hashUrl(String url) {
    final digest = md5.convert(utf8.encode(url));
    return digest.toString().substring(0, 8);
  }

  static String? _extensionFromContentType(String contentType) {
    if (contentType.contains('image/png')) return '.png';
    if (contentType.contains('image/webp')) return '.webp';
    if (contentType.contains('image/gif')) return '.gif';
    if (contentType.contains('image/bmp')) return '.bmp';
    if (contentType.contains('image/jfif')) return '.jfif';
    if (contentType.contains('image/jpeg') ||
        contentType.contains('image/jpg')) {
      return '.jpg';
    }
    return null;
  }

  static String _extensionFromUrl(String url) {
    try {
      final path = Uri.parse(url).path;
      final ext = p.extension(path).toLowerCase();
      const valid = {'.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.jfif'};
      return valid.contains(ext) ? ext : '.jpg';
    } catch (_) {
      return '.jpg';
    }
  }

  static ProductModel _withLocalPath(ProductModel product, String? path) {
    return product.copyWith(
      localImagePath: path,
      clearLocalImagePath: path == null,
    );
  }
}
