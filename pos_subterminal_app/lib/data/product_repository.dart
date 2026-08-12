import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/pos_service.dart';
import 'product_cache.dart';
import 'product_cache_unsupported.dart'
    if (dart.library.io) 'product_cache_sqlite.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT REPOSITORY
//
//  The only thing in the app that knows the catalogue has two sources.
//
//      ┌──────────────┐        ┌──────────────────┐
//      │  Product API │        │ Local Product DB │
//      └──────┬───────┘        └────────┬─────────┘
//             └────────────┬────────────┘
//                          ▼
//                  ProductRepository
//                          ▼
//                  ProductCatalog
//
//  Screens ask the catalogue; the catalogue asks this. Nothing above this line
//  decides when to hit the network — which used to be decided in the order
//  composer's `initState`, so every table a waiter opened, and every quick sale
//  they started, downloaded the whole menu again.
// ══════════════════════════════════════════════════════

/// What a sync attempt produced.
///
/// A failure carries no products at all rather than an empty list, because the
/// two mean opposite things: "the shop sells nothing" would wipe a working
/// handset, "the server did not answer" must leave it exactly as it was.
class SyncResult {
  final bool success;
  final String? message;
  final List<ProductModel> products;
  final List<CategoryModel> categories;
  final DateTime? syncedAt;

  const SyncResult._({
    required this.success,
    this.message,
    this.products = const [],
    this.categories = const [],
    this.syncedAt,
  });

  const SyncResult.success({
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
  }) : this._(
          success: true,
          products: products,
          categories: categories,
          syncedAt: syncedAt,
        );

  const SyncResult.failure(String message)
      : this._(success: false, message: message);
}

class ProductRepository {
  ProductRepository._();
  static final ProductRepository instance = ProductRepository._();

  /// Overridable so tests can run against a cache that is not a real file.
  @visibleForTesting
  ProductCache cache = createProductCache();

  /// Products per request while paging the catalogue down.
  ///
  /// 500 rather than the old 200-and-stop: 5,000 products is 10 requests at
  /// this size, and the response is small enough that fewer, larger pages are
  /// the cheaper option on a phone's connection.
  static const int _pageSize = 500;

  /// Stops a malformed `totalPages` turning a sync into an endless loop.
  static const int _maxPages = 200;

  /// How long any one cache operation may take before it is abandoned.
  ///
  /// The cache is an optimisation, and an optimisation is never allowed to be
  /// the reason a waiter cannot take an order. If local storage does not answer
  /// inside this, the app carries on as though the cache were empty and goes to
  /// the server — which is exactly what it did before this layer existed.
  static const Duration _cacheBudget = Duration(seconds: 10);

  /// Whether the server can answer "what changed since ...".
  ///
  /// False: `GET /api/products` takes no `updated_since`, so a Refresh pulls
  /// the whole catalogue. The delta path below is written and ready — flipping
  /// this once the endpoint supports the parameter is the entire change.
  static const bool deltaSyncEnabled = false;

  // ── Local ───────────────────────────────────────────────────

  /// Reads what this handset already has for one business. No network, ever.
  ///
  /// Any other business's rows are dropped on the way past. That is where
  /// "signed in as someone else" is enforced — not by trusting the read filter
  /// alone, but by the previous restaurant's menu no longer being on the
  /// device. Signing back in as the same business skips all of it and reads.
  Future<CachedCatalog> loadFromCache(String businessId) async {
    final read = await _guard(() async {
      await cache.open();
      await cache.retainOnly(businessId);
      return cache.read(businessId);
    }, 'read');
    return read ?? const CachedCatalog.empty();
  }

  /// Whether the catalogue will survive a restart on this device.
  bool get isCachePersistent => cache.isPersistent;

  /// Forgets the stored catalogue — see [ProductCache.clear].
  Future<void> clearCache() => _guard(cache.clear, 'clear');

  /// Runs one cache operation under [_cacheBudget], returning null if it could
  /// not be completed. A null is a slower start, not an error worth showing.
  Future<T?> _guard<T>(Future<T> Function() operation, String label) async {
    try {
      return await operation().timeout(_cacheBudget);
    } on TimeoutException {
      debugPrint('Product cache $label timed out; continuing without it.');
      return null;
    } catch (error) {
      debugPrint('Product cache $label failed: $error');
      return null;
    }
  }

  // ── Server ──────────────────────────────────────────────────

  /// Pulls the catalogue from the server and writes it to the cache.
  ///
  /// The cache is written only after *both* halves come back clean. A refresh
  /// that got the categories and then lost the connection must not leave a
  /// handset holding new categories against yesterday's products.
  Future<SyncResult> sync({required String businessId, DateTime? since}) async {
    final categoryResult = await PosService.instance.fetchCategories();
    if (categoryResult.failed) {
      return SyncResult.failure(categoryResult.error!);
    }

    final useDelta = deltaSyncEnabled && since != null;
    final download = await _downloadProducts(
      updatedSince: useDelta ? since : null,
    );
    if (download.error != null) return SyncResult.failure(download.error!);

    final syncedAt = DateTime.now();

    if (useDelta) {
      // Only the rows the server reported as changed are written; everything
      // else on disk is left alone. The catalogue that comes back is the merged
      // one, so the ViewModel is handed the same shape either way.
      final merged = await _guard(() async {
        await cache.upsertProducts(
          businessId,
          download.products,
          syncedAt: syncedAt,
        );
        return cache.read(businessId);
      }, 'delta write');

      return SyncResult.success(
        // A delta the cache could not merge is not a failed refresh — the
        // changed products are in hand and the handset shows them. What is lost
        // is the copy on disk, which the next full sync rebuilds.
        products: merged?.products ?? download.products,
        categories: categoryResult.categories,
        syncedAt: syncedAt,
      );
    }

    await _guard(
      () => cache.replaceCatalog(
        businessId: businessId,
        products: download.products,
        categories: categoryResult.categories,
        syncedAt: syncedAt,
      ),
      'write',
    );

    return SyncResult.success(
      products: download.products,
      categories: categoryResult.categories,
      syncedAt: syncedAt,
    );
  }

  /// Pages the product list down in full.
  Future<_Download> _downloadProducts({DateTime? updatedSince}) async {
    final products = <ProductModel>[];

    for (var page = 1; page <= _maxPages; page++) {
      final result = await PosService.instance.fetchProductPage(
        page: page,
        limit: _pageSize,
        updatedSince: updatedSince,
      );

      if (result.failed) return _Download.failed(result.error!);

      products.addAll(result.products);
      if (page >= result.totalPages) break;
    }

    return _Download.ok(products);
  }
}

class _Download {
  final List<ProductModel> products;
  final String? error;

  const _Download.ok(this.products) : error = null;
  const _Download.failed(this.error) : products = const [];
}
