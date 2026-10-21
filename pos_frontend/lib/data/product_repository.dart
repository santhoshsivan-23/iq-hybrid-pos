import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/category_model.dart';
import '../models/product_model.dart';
import '../services/category_service.dart';
import '../services/image_sync_service.dart';
import '../services/product_service.dart';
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
//                  Product ViewModel
//
//  Screens ask the ViewModel; the ViewModel asks this. Nothing above this line
//  decides when to hit the network, which is the whole point — that decision
//  used to live in `initState` on two different screens, which is why walking
//  from Quick Sale to Dine-In and back cost four downloads of the same menu.
// ══════════════════════════════════════════════════════

/// What a sync attempt produced.
///
/// A failure carries no products at all rather than an empty list, because the
/// two mean opposite things: "the shop sells nothing" would wipe a working till,
/// "the server did not answer" must leave it exactly as it was.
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
  /// 500 rather than the API's default 40: 5,000 products is 10 requests at
  /// this size and 125 at that one, and the response is small enough that the
  /// larger page is the cheaper of the two by a wide margin.
  static const int _pageSize = 500;

  /// Stops a malformed `totalPages` turning a sync into an endless loop.
  /// 200 pages is 100,000 products — far past anything this POS is sold into.
  static const int _maxPages = 200;

  /// Whether the server can answer "what changed since ...".
  ///
  /// False: `GET /api/products` takes no `updated_since`, so a Refresh pulls
  /// the whole catalogue. The delta path below is written and ready — flipping
  /// this once the endpoint supports the parameter is the entire change, and
  /// no screen or ViewModel is touched by it.
  static const bool deltaSyncEnabled = false;

  /// How long any one cache operation may take before it is abandoned.
  ///
  /// The cache is an optimisation, and an optimisation is never allowed to be
  /// the reason a till will not open. If local storage cannot answer inside
  /// this — a locked file, a data directory that is not there, a platform whose
  /// plugin never replies — the POS carries on as though the cache were empty
  /// and goes to the server, which is exactly what it did before this existed.
  ///
  /// Generous rather than tight: writing 5,000 rows is real work on a slow
  /// tablet, and cutting a healthy write short would leave the catalogue
  /// re-downloading on every launch.
  static const Duration _cacheBudget = Duration(seconds: 10);

  // ── Local ───────────────────────────────────────────────────

  /// Reads what this device already has for one business. No network, ever.
  ///
  /// This is what a cold start shows first: the catalogue that was on disk when
  /// the app last closed, on screen before any request has been made.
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

  /// Resolves a scanned code against what this device already has. No network.
  ///
  /// The first step of every scan: a till that has synced its catalogue holds
  /// the answer already, and going to the server for it would put a round trip
  /// — and, on a counter whose connection has dropped, a six-second timeout —
  /// between the item leaving the cashier's hand and reaching the bag.
  ///
  /// Null covers both "this business has no such code" and "the cache could not
  /// answer". Neither is a verdict: the caller falls through to the API, which
  /// is the only thing allowed to say a product does not exist.
  Future<ProductModel?> findCachedByScanCode(String businessId, String code) =>
      _guard<ProductModel?>(() => cache.findByScanCode(businessId, code), 'scan lookup');

  /// Whether the catalogue will survive a restart on this device.
  bool get isCachePersistent => cache.isPersistent;

  /// Forgets every business's stored catalogue — see [ProductCache.clear].
  Future<void> clearCache() => _guard(cache.clear, 'clear');

  // ── Local writes ────────────────────────────────────────────
  //
  // The write-through path. An Inventory edit already has the row the server
  // confirmed, so the cache is corrected from it directly — re-downloading
  // 5,000 products to learn about one price change would be absurd.

  Future<void> saveProduct(String businessId, ProductModel product) =>
      _guard(() => cache.upsertProducts(businessId, [product]), 'save product');

  Future<void> saveProducts(String businessId, List<ProductModel> products) =>
      _guard(() => cache.upsertProducts(businessId, products), 'save products');

  Future<void> deleteProduct(String businessId, int id) =>
      _guard(() => cache.removeProducts(businessId, [id]), 'delete product');

  Future<void> saveCategory(String businessId, CategoryModel category) => _guard(
    () => cache.upsertCategories(businessId, [category]),
    'save category',
  );

  /// Drops a category and rewrites the products that pointed at it.
  ///
  /// The server's `products.category_id` is `ON DELETE SET NULL`, so those
  /// products still exist and are still sellable — they simply have no category
  /// any more. Applying the same rule here keeps the till agreeing with the
  /// server without a full re-sync, and stops the category tabs offering a
  /// filter that would match nothing.
  Future<void> deleteCategory(
    String businessId,
    int id,
    List<ProductModel> orphaned,
  ) => _guard(() async {
    await cache.removeCategories(businessId, [id]);
    if (orphaned.isNotEmpty) {
      await cache.upsertProducts(businessId, orphaned);
    }
  }, 'delete category');

  /// Runs one cache operation under [_cacheBudget], returning null if it could
  /// not be completed.
  ///
  /// Nothing above here treats a null as an error worth showing anybody: a
  /// cache that did not answer is a slower start, not a broken POS.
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
  /// [since] is the moment the local copy was last known good. It is only acted
  /// on when [deltaSyncEnabled] is true; until then every sync is a full one.
  ///
  /// The cache is written only after *both* halves come back clean. A refresh
  /// that got the categories and then lost the connection must not leave a till
  /// holding new categories against yesterday's products.
  Future<SyncResult> sync({required String businessId, DateTime? since}) async {
    final categoryResult = await CategoryService.instance.getCategories(
      all: true,
    );
    if (categoryResult['success'] != true) {
      return SyncResult.failure(
        categoryResult['message']?.toString() ?? 'Could not load categories.',
      );
    }
    final categories =
        (categoryResult['categories'] as List<CategoryModel>?) ??
        const <CategoryModel>[];

    final useDelta = deltaSyncEnabled && since != null;
    final download = await _downloadProducts(
      updatedSince: useDelta ? since : null,
    );
    if (download.error != null) return SyncResult.failure(download.error!);

    final syncedAt = DateTime.now();

    final categoryMap = {for (final c in categories) c.id: c.name};
    final normalizedProducts = download.products.map((p) {
      if ((p.categoryName == null || p.categoryName!.trim().isEmpty) &&
          p.categoryId != null &&
          categoryMap.containsKey(p.categoryId)) {
        return ProductModel.fromJson({
          ...p.toJson(),
          'category_name': categoryMap[p.categoryId],
          'categoryName': categoryMap[p.categoryId],
        });
      }
      return p;
    }).toList();

    // Download product images and store them locally. The enriched list has
    // localImagePath filled for every product whose image was successfully
    // fetched. This runs after every sync — new images are downloaded, changed
    // ones replace the old file, removed ones delete the local copy.
    final enriched = await _guard(
      () => ImageSyncService.instance.syncImages(normalizedProducts),
      'image sync',
    ) ?? normalizedProducts;

    if (useDelta) {
      // Only the rows the server reported as changed are written; everything
      // else on disk is left alone. The catalogue that comes back is the merged
      // one, so the ViewModel is handed the same shape either way.
      final merged = await _guard(() async {
        await cache.upsertProducts(
          businessId,
          enriched,
          syncedAt: syncedAt,
        );
        return cache.read(businessId);
      }, 'delta write');

      return SyncResult.success(
        // A delta the cache could not merge is not a failed refresh — the
        // changed products are still in hand, and the till shows them. What is
        // lost is the copy on disk, which the next full sync rebuilds.
        products: merged?.products ?? enriched,
        categories: categories,
        syncedAt: syncedAt,
      );
    }

    await _guard(
      () => cache.replaceCatalog(
        businessId: businessId,
        products: enriched,
        categories: categories,
        syncedAt: syncedAt,
      ),
      'write',
    );

    return SyncResult.success(
      products: enriched,
      categories: categories,
      syncedAt: syncedAt,
    );
  }

  /// Pages the product list down in full.
  ///
  /// The screens used to ask for `limit: 100` and take whatever came back,
  /// which quietly meant a 5,000-product shop had 4,900 items that could not be
  /// found in Quick Sale at all. Paging to the end is what makes the local
  /// catalogue the complete one.
  Future<_Download> _downloadProducts({DateTime? updatedSince}) async {
    final products = <ProductModel>[];

    for (var page = 1; page <= _maxPages; page++) {
      final result = await ProductService.instance.getProducts(
        page: page,
        limit: _pageSize,
        updatedSince: updatedSince,
      );

      if (result['success'] != true) {
        return _Download.failed(
          result['message']?.toString() ?? 'Could not load products.',
        );
      }

      products.addAll(
        (result['products'] as List<ProductModel>?) ?? const <ProductModel>[],
      );

      final pagination = result['pagination'];
      final totalPages = pagination is Map
          ? (int.tryParse('${pagination['totalPages']}') ?? 1)
          : 1;
      if (page >= totalPages) break;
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
