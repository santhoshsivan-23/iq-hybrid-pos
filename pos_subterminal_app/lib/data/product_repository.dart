import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/image_sync_service.dart';
import '../services/pos_service.dart';
import 'product_cache.dart';
import 'product_cache_unsupported.dart'
    if (dart.library.io) 'product_cache_sqlite.dart';

class SyncResult {
  final bool success;
  final String? message;
  final List<ProductModel> products;
  final List<CategoryModel> categories;
  final List<ModifierModel> modifiers;
  final List<ModifierSetModel> modifierSets;
  final DateTime? syncedAt;

  const SyncResult._({
    required this.success,
    this.message,
    this.products = const [],
    this.categories = const [],
    this.modifiers = const [],
    this.modifierSets = const [],
    this.syncedAt,
  });

  const SyncResult.success({
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
    List<ModifierModel> modifiers = const [],
    List<ModifierSetModel> modifierSets = const [],
  }) : this._(
          success: true,
          products: products,
          categories: categories,
          modifiers: modifiers,
          modifierSets: modifierSets,
          syncedAt: syncedAt,
        );

  const SyncResult.failure(String message)
      : this._(success: false, message: message);
}

class ProductRepository {
  ProductRepository._();
  static final ProductRepository instance = ProductRepository._();

  @visibleForTesting
  ProductCache cache = createProductCache();

  static const int _pageSize = 500;
  static const int _maxPages = 200;
  static const Duration _cacheBudget = Duration(seconds: 20);
  static const bool deltaSyncEnabled = false;

  Future<CachedCatalog> loadFromCache(String businessId) async {
    final read = await _guard(() async {
      await ImageSyncService.instance.initialize();
      await cache.open();
      if (businessId.trim().isNotEmpty) {
        await cache.retainOnly(businessId);
      }
      return cache.read(businessId);
    }, 'read');
    return read ?? const CachedCatalog.empty();
  }

  bool get isCachePersistent => cache.isPersistent;

  Future<void> clearCache() async {
    await _guard(cache.clear, 'clear');
    try {
      await ImageSyncService.instance.clearAllImages();
    } catch (_) {}
  }

  Future<void> saveProducts(String businessId, List<ProductModel> products) =>
      _guard(() => cache.upsertProducts(businessId, products), 'save products');

  Future<void> saveModifier(String businessId, ModifierModel modifier) =>
      _guard(() => cache.upsertModifiers(businessId, [modifier]), 'save modifier');

  Future<void> saveModifierSet(String businessId, ModifierSetModel modifierSet) =>
      _guard(
        () => cache.upsertModifierSets(businessId, [modifierSet]),
        'save modifier set',
      );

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

  /// Complete full synchronization matching POS Front-End (`ProductRepository.sync`):
  /// fetches all categories, all active products (paged 500/request), and full
  /// modifier sync bundle; downloads & swaps product images; atomically replaces
  /// SQLite catalogue; and acknowledges sync ONLY after SQLite write succeeds.
  Future<SyncResult> sync({required String businessId, DateTime? since}) async {
    final categoryFuture =
        PosService.instance.fetchCategories(businessId: businessId);
    final modifierBundleFuture =
        PosService.instance.getModifierSyncBundle(businessId: businessId);

    final categoryResult = await categoryFuture;
    if (categoryResult.failed) {
      return SyncResult.failure(categoryResult.error!);
    }

    final useDelta = deltaSyncEnabled && since != null;
    final download = await _downloadProducts(
      updatedSince: useDelta ? since : null,
      businessId: businessId,
    );
    if (download.error != null) return SyncResult.failure(download.error!);

    final modifierBundle = await modifierBundleFuture;
    final modifiers = modifierBundle?.modifiers ?? const <ModifierModel>[];
    final modifierSets =
        modifierBundle?.modifierSets ?? const <ModifierSetModel>[];

    final uniqueById = <int, ProductModel>{};
    for (final product in download.products) {
      uniqueById[product.id] = product;
    }
    final uniqueProducts = uniqueById.values.toList(growable: false);

    final syncedAt = DateTime.now();

    if (useDelta) {
      final merged = await _guard(() async {
        await cache.upsertProducts(
          businessId,
          uniqueProducts,
          syncedAt: syncedAt,
        );
        return cache.read(businessId);
      }, 'delta write');

      return SyncResult.success(
        products: merged?.products ?? uniqueProducts,
        categories: categoryResult.categories,
        modifiers: modifiers,
        modifierSets: modifierSets,
        syncedAt: syncedAt,
      );
    }

    List<ProductModel> enriched;
    try {
      enriched = await ImageSyncService.instance.replaceAllImages(uniqueProducts);
    } catch (error) {
      debugPrint('Product image sync failed: $error');
      enriched = uniqueProducts;
    }

    final wrote = await _guard(() async {
      await cache.replaceCatalog(
        businessId: businessId,
        products: enriched,
        categories: categoryResult.categories,
        modifiers: modifiers,
        modifierSets: modifierSets,
        syncedAt: syncedAt,
      );
      return true;
    }, 'write');

    if (wrote == true) {
      await PosService.instance.acknowledgeSync(businessId: businessId);
    }

    return SyncResult.success(
      products: enriched,
      categories: categoryResult.categories,
      modifiers: modifiers,
      modifierSets: modifierSets,
      syncedAt: syncedAt,
    );
  }

  /// Incremental delta synchronization for pending product, modifier,
  /// modifier-set, category, and image changes.
  Future<SyncResult> syncDelta({required String businessId}) async {
    final existing = await loadFromCache(businessId);
    if (existing.isEmpty) {
      return sync(businessId: businessId);
    }

    final delta = await PosService.instance.fetchSyncDelta(businessId: businessId);
    if (delta.unsupported) {
      return sync(businessId: businessId);
    }
    if (!delta.success) {
      return SyncResult.failure(
        delta.error ?? 'Could not synchronize product updates.',
      );
    }

    final syncedAt = DateTime.now();

    if (!delta.hasChanges) {
      return SyncResult.success(
        products: existing.products,
        categories: existing.categories,
        modifiers: existing.modifiers,
        modifierSets: existing.modifierSets,
        syncedAt: syncedAt,
      );
    }

    final activeUpsertsById = <int, ProductModel>{};
    final inactiveIds = <int>[];
    for (final p in delta.upsertedProducts) {
      if (p.isActive) {
        activeUpsertsById[p.id] = p;
      } else {
        inactiveIds.add(p.id);
      }
    }

    final activeUpserts = activeUpsertsById.values.toList(growable: false);
    final allRemoveIds =
        <int>{...delta.deletedProductIds, ...inactiveIds}.toList(growable: false);
    final existingById = {for (final p in existing.products) p.id: p};

    List<ProductModel> enrichedUpserts;
    try {
      enrichedUpserts = await ImageSyncService.instance.syncDeltaImages(
        upsertedProducts: activeUpserts,
        deletedProductIds: allRemoveIds,
        existingById: existingById,
      );
    } catch (error) {
      debugPrint('Delta product image sync failed: $error');
      enrichedUpserts = activeUpserts;
    }

    final merged = await _guard<CachedCatalog>(() async {
      if (enrichedUpserts.isNotEmpty) {
        await cache.upsertProducts(
          businessId,
          enrichedUpserts,
          syncedAt: syncedAt,
        );
      }
      if (allRemoveIds.isNotEmpty) {
        await cache.removeProducts(businessId, allRemoveIds);
      }
      if (delta.categories.isNotEmpty) {
        await cache.upsertCategories(businessId, delta.categories);
      }
      if (delta.upsertedModifiers.isNotEmpty) {
        await cache.upsertModifiers(businessId, delta.upsertedModifiers);
      }
      if (delta.deletedModifierIds.isNotEmpty) {
        await cache.removeModifiers(businessId, delta.deletedModifierIds);
      }
      if (delta.upsertedModifierSets.isNotEmpty) {
        await cache.upsertModifierSets(businessId, delta.upsertedModifierSets);
      }
      if (delta.deletedModifierSetIds.isNotEmpty) {
        await cache.removeModifierSets(businessId, delta.deletedModifierSetIds);
      }
      return cache.read(businessId);
    }, 'delta write');

    if (merged == null) {
      return const SyncResult.failure(
        'Could not update local product database. Please try again.',
      );
    }

    await PosService.instance.acknowledgeSync(
      productIds: delta.syncedProductIds,
      modifierIds: delta.syncedModifierIds,
      modifierSetIds: delta.syncedModifierSetIds,
      syncedBefore: delta.serverTime,
      businessId: businessId,
    );

    return SyncResult.success(
      products: merged.products,
      categories: merged.categories.isNotEmpty
          ? merged.categories
          : (delta.categories.isNotEmpty
              ? delta.categories
              : existing.categories),
      modifiers: merged.modifiers,
      modifierSets: merged.modifierSets,
      syncedAt: syncedAt,
    );
  }

  Future<_Download> _downloadProducts({
    DateTime? updatedSince,
    String? businessId,
  }) async {
    final products = <ProductModel>[];

    for (var page = 1; page <= _maxPages; page++) {
      final result = await PosService.instance.fetchProductPage(
        page: page,
        limit: _pageSize,
        updatedSince: updatedSince,
        businessId: businessId,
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
