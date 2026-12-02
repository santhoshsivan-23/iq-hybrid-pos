import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/product_cache.dart';
import '../data/product_repository.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/image_sync_service.dart';
import '../services/pos_service.dart';
import '../utils/serving_schedule_helper.dart';

const int? kAllCategories = null;

enum ProductCatalogStatus {
  idle,
  loading,
  ready,
}

class ProductCatalog extends ChangeNotifier {
  ProductCatalog._();
  static final ProductCatalog instance = ProductCatalog._();

  @visibleForTesting
  ProductRepository repository = ProductRepository.instance;

  @visibleForTesting
  Future<String> Function() resolveBusinessId = () async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      return '';
    }
  };

  @visibleForTesting
  DateTime Function() clock = () => DateTime.now();

  String _businessId = '';
  List<ProductModel> _products = const [];
  List<ProductModel> _menu = const [];
  List<CategoryModel> _categories = const [];
  List<ModifierModel> _modifiers = const [];
  List<ModifierSetModel> _modifierSets = const [];
  Map<int, ModifierModel> _modifiersById = const {};
  Map<int, List<ResolvedModifierSet>> _modifierSetsByProductId = const {};
  bool _hasModifierCatalogData = false;
  Map<int, ProductModel> _byId = const {};
  List<String> _haystacks = const [];
  bool _hasScheduledProducts = false;

  String? _menuEvalKey;
  List<ProductModel> _evaluatedMenu = const [];
  List<String> _evaluatedHaystacks = const [];

  ProductCatalogStatus _status = ProductCatalogStatus.idle;
  bool _isRefreshing = false;
  String? _lastError;
  DateTime? _lastSyncedAt;

  Future<void>? _initialLoad;
  bool _insideInitialLoad = false;
  Future<void>? _pendingWipe;

  List<ProductModel> get products => _products;
  List<ProductModel> get menuProducts => _resolveAvailableMenu().menu;
  List<CategoryModel> get categories => _categories;
  List<ModifierModel> get modifiers => _modifiers;
  List<ModifierSetModel> get modifierSets => _modifierSets;
  ProductCatalogStatus get status => _status;

  bool get isInitialLoading =>
      _status != ProductCatalogStatus.ready && _products.isEmpty;

  bool get isRefreshing => _isRefreshing;
  String? get lastError => _lastError;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  ProductModel? productById(int id) => _byId[id];
  ProductModel? findById(int id) => _byId[id];
  String get businessId => _businessId;

  /// Active ordered Modifier Sets + their active Modifiers for [product].
  List<ResolvedModifierSet> getModifierSetsForProduct(ProductModel product) {
    if (_hasModifierCatalogData) {
      return _modifierSetsByProductId[product.id] ?? const [];
    }
    final fromMap = _modifierSetsByProductId[product.id];
    if (fromMap != null && fromMap.isNotEmpty) {
      return fromMap;
    }
    if (product.modifierSets.isEmpty) return const [];
    return product.modifierSets
        .where((s) => s.isActive)
        .map((s) {
          final activeMods =
              s.inlineModifiers.where((m) => m.isActive).toList();
          return ResolvedModifierSet(modifierSet: s, modifiers: activeMods);
        })
        .where((r) => r.modifiers.isNotEmpty)
        .toList(growable: false);
  }

  bool hasCustomizationsForProduct(ProductModel product) {
    if (product.isCombo) return true;
    if (getModifierSetsForProduct(product).isNotEmpty) return true;
    return product.isModifier && product.modifiers.isNotEmpty;
  }

  Future<void> ensureLoaded() {
    if (_status == ProductCatalogStatus.ready) return Future.value();
    return _initialLoad ??= _load();
  }

  Future<void> _load() async {
    _insideInitialLoad = true;
    _status = ProductCatalogStatus.loading;
    notifyListeners();

    try {
      await _pendingWipe;
      _businessId = await resolveBusinessId();

      final cached = await repository.loadFromCache(_businessId);
      if (cached.isNotEmpty) {
        final reconciled = <ProductModel>[];
        final toUpdateInDb = <ProductModel>[];

        for (final product in cached.products) {
          var effectivePath = product.localImagePath;
          final remoteUrl = product.imageUrl ?? product.resolvedImageUrl;

          if (effectivePath == null ||
              effectivePath.isEmpty ||
              !File(effectivePath).existsSync()) {
            final diskPath =
                ImageSyncService.getCachedLocalPath(product.id, remoteUrl);
            if (diskPath != null &&
                diskPath.isNotEmpty &&
                File(diskPath).existsSync()) {
              effectivePath = diskPath;
              final fixed = product.copyWith(localImagePath: effectivePath);
              reconciled.add(fixed);
              toUpdateInDb.add(fixed);
              continue;
            }
          }
          reconciled.add(
            effectivePath != product.localImagePath
                ? product.copyWith(localImagePath: effectivePath)
                : product,
          );
        }

        if (toUpdateInDb.isNotEmpty) {
          unawaited(repository.saveProducts(_businessId, toUpdateInDb));
        }

        _publish(
          products: reconciled,
          categories: cached.categories,
          modifiers: cached.modifiers,
          modifierSets: cached.modifierSets,
          syncedAt: cached.syncedAt,
        );
        _status = ProductCatalogStatus.ready;
        notifyListeners();
        return;
      }

      await _sync();
    } finally {
      _insideInitialLoad = false;
      _initialLoad = null;
    }
  }

  Future<bool> refresh({bool forceFull = false}) async {
    if (_isRefreshing) return false;
    return _sync(forceFull: forceFull);
  }

  Future<bool> syncPendingUpdates() => refresh(forceFull: false);

  Future<bool> syncUpdatedProduct(int productId) =>
      syncUpdatedProducts([productId]);

  /// Synchronizes specific updated products OR incremental modifier/modifier-set
  /// deltas without re-fetching unrelated items.
  Future<bool> syncUpdatedProducts(
    List<int>? productIds, {
    List<int>? modifierIds,
    List<int>? modifierSetIds,
    bool syncModifiersToo = false,
  }) async {
    _businessId = await resolveBusinessId();
    final bizId = _businessId;

    final hasModifierOrSetUpdates = syncModifiersToo ||
        (modifierIds != null && modifierIds.isNotEmpty) ||
        (modifierSetIds != null && modifierSetIds.isNotEmpty);

    if (!hasModifierOrSetUpdates &&
        productIds != null &&
        productIds.isNotEmpty) {
      try {
        final updatedProducts = <ProductModel>[];
        for (final id in productIds) {
          final prod =
              await PosService.instance.getProduct(id, businessId: bizId);
          if (prod != null && prod.isActive) {
            updatedProducts.add(prod);
          }
        }

        if (updatedProducts.isNotEmpty) {
          final existingById = {for (final p in _products) p.id: p};
          List<ProductModel> enriched = updatedProducts;
          try {
            enriched = await ImageSyncService.instance.syncDeltaImages(
              upsertedProducts: updatedProducts,
              deletedProductIds: const [],
              existingById: existingById,
            );
          } catch (e) {
            debugPrint('Image sync error for updated products: $e');
          }

          await repository.saveProducts(bizId, enriched);

          final cached = await repository.loadFromCache(bizId);
          final baseProducts = cached.isNotEmpty ? cached.products : _products;
          final baseCategories =
              cached.isNotEmpty ? cached.categories : _categories;
          final baseModifiers =
              cached.isNotEmpty ? cached.modifiers : _modifiers;
          final baseModifierSets =
              cached.isNotEmpty ? cached.modifierSets : _modifierSets;

          final reconciled = _reconcileModifierSetsFromProducts(
            products: enriched,
            baseModifiers: baseModifiers,
            baseModifierSets: baseModifierSets,
            unlinkMissingForProducts: true,
          );
          for (final m in reconciled.touchedModifiers) {
            await repository.saveModifier(bizId, m);
          }
          for (final ms in reconciled.touchedSets) {
            await repository.saveModifierSet(bizId, ms);
          }

          if (baseProducts.isNotEmpty) {
            _publish(
              products: baseProducts,
              categories: baseCategories,
              modifiers: reconciled.modifiers,
              modifierSets: reconciled.modifierSets,
              syncedAt: DateTime.now(),
            );
          }

          await PosService.instance.acknowledgeSync(
            productIds: productIds,
            businessId: bizId,
          );
          notifyListeners();
          return true;
        }
      } catch (e) {
        debugPrint('syncUpdatedProducts failed: $e');
      }
    }

    return syncPendingUpdates();
  }

  ({
    List<ModifierModel> modifiers,
    List<ModifierSetModel> modifierSets,
    List<ModifierModel> touchedModifiers,
    List<ModifierSetModel> touchedSets,
  }) _reconcileModifierSetsFromProducts({
    required List<ProductModel> products,
    required List<ModifierModel> baseModifiers,
    required List<ModifierSetModel> baseModifierSets,
    bool unlinkMissingForProducts = false,
  }) {
    final modsById = <int, ModifierModel>{for (final m in baseModifiers) m.id: m};
    final setsById = <int, ModifierSetModel>{
      for (final s in baseModifierSets) s.id: s,
    };
    final touchedMods = <int, ModifierModel>{};
    final touchedSets = <int, ModifierSetModel>{};

    for (final product in products) {
      final incomingSetIds = <int>{};
      for (final incomingSet in product.modifierSets) {
        if (incomingSet.id <= 0) continue;
        incomingSetIds.add(incomingSet.id);

        for (final inlineMod in incomingSet.inlineModifiers) {
          if (inlineMod.id > 0) {
            modsById[inlineMod.id] = inlineMod;
            touchedMods[inlineMod.id] = inlineMod;
          }
        }

        final prev = setsById[incomingSet.id];
        final mergedProductIds = <int>{
          ...?prev?.productIds,
          ...incomingSet.productIds,
          if (product.id > 0) product.id,
        }.toList(growable: false);

        final mergedModifierIds = incomingSet.modifierIds.isNotEmpty
            ? incomingSet.modifierIds
            : (incomingSet.inlineModifiers.isNotEmpty
                ? incomingSet.inlineModifiers
                    .where((m) => m.id > 0)
                    .map((m) => m.id)
                    .toList(growable: false)
                : (prev?.modifierIds ?? const <int>[]));

        final mergedInlineMods = incomingSet.inlineModifiers.isNotEmpty
            ? incomingSet.inlineModifiers
            : (prev?.inlineModifiers ?? const <ModifierModel>[]);

        final updatedSet = ModifierSetModel(
          id: incomingSet.id,
          businessId: incomingSet.businessId ?? prev?.businessId,
          name: incomingSet.name.isNotEmpty
              ? incomingSet.name
              : (prev?.name ?? ''),
          minSelection: incomingSet.minSelection,
          maxSelection: incomingSet.maxSelection,
          status: incomingSet.status,
          displayOrder: incomingSet.displayOrder,
          productIds: List<int>.unmodifiable(mergedProductIds),
          modifierIds: List<int>.unmodifiable(mergedModifierIds),
          inlineModifiers: List<ModifierModel>.unmodifiable(mergedInlineMods),
          updatedAt: incomingSet.updatedAt ?? prev?.updatedAt,
        );
        setsById[updatedSet.id] = updatedSet;
        touchedSets[updatedSet.id] = updatedSet;
      }

      if (unlinkMissingForProducts && product.id > 0) {
        for (final existing in setsById.values.toList(growable: false)) {
          if (!existing.productIds.contains(product.id) ||
              incomingSetIds.contains(existing.id)) {
            continue;
          }
          final nextProductIds = existing.productIds
              .where((id) => id != product.id)
              .toList(growable: false);
          final unlinked = ModifierSetModel(
            id: existing.id,
            businessId: existing.businessId,
            name: existing.name,
            minSelection: existing.minSelection,
            maxSelection: existing.maxSelection,
            status: existing.status,
            displayOrder: existing.displayOrder,
            productIds: List<int>.unmodifiable(nextProductIds),
            modifierIds: existing.modifierIds,
            inlineModifiers: existing.inlineModifiers,
            updatedAt: existing.updatedAt,
          );
          setsById[unlinked.id] = unlinked;
          touchedSets[unlinked.id] = unlinked;
        }
      }
    }

    return (
      modifiers: modsById.values.toList(growable: false),
      modifierSets: setsById.values.toList(growable: false),
      touchedModifiers: touchedMods.values.toList(growable: false),
      touchedSets: touchedSets.values.toList(growable: false),
    );
  }

  Future<bool> _sync({bool forceFull = false}) async {
    _isRefreshing = true;
    _lastError = null;
    notifyListeners();

    try {
      if (_initialLoad != null && !_insideInitialLoad) {
        await _initialLoad;
      }

      _businessId = await resolveBusinessId();

      final hasTerminal = (PosService.instance.terminal?.id ?? 0) > 0;
      final cached = _products.isNotEmpty
          ? null
          : await repository.loadFromCache(_businessId);
      final hasStoredProducts =
          _products.isNotEmpty || (cached?.isNotEmpty == true);
      final useIncremental = !forceFull && hasTerminal && hasStoredProducts;

      final result = useIncremental
          ? await repository.syncDelta(businessId: _businessId)
          : await repository.sync(
              businessId: _businessId,
              since: _lastSyncedAt,
            );

      if (!result.success) {
        _lastError = result.message ?? 'Unable to refresh products.';
        _status = ProductCatalogStatus.ready;
        return false;
      }

      _publish(
        products: result.products,
        categories: result.categories,
        modifiers: result.modifiers,
        modifierSets: result.modifierSets,
        syncedAt: result.syncedAt,
      );
      _lastError = null;
      _status = ProductCatalogStatus.ready;
      return true;
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  Future<void> attachLocalImagePath(int productId, String localPath) async {
    final existing = _byId[productId];
    if (existing == null) return;
    if (existing.localImagePath == localPath) return;

    final updated = existing.copyWith(localImagePath: localPath);
    final byId = {for (final p in _products) p.id: p};
    byId[productId] = updated;
    _publish(
      products: byId.values.toList(growable: false),
      categories: _categories,
      modifiers: _modifiers,
      modifierSets: _modifierSets,
    );
    notifyListeners();

    unawaited(repository.saveProducts(_businessId, [updated]));
  }

  void endSession() {
    _resetMemory();
    notifyListeners();
  }

  Future<void> clear() async {
    _pendingWipe = repository.clearCache();
    _resetMemory();
    notifyListeners();
  }

  void _resetMemory() {
    _products = const [];
    _menu = const [];
    _categories = const [];
    _modifiers = const [];
    _modifierSets = const [];
    _modifiersById = const {};
    _modifierSetsByProductId = const {};
    _hasModifierCatalogData = false;
    _byId = const {};
    _haystacks = const [];
    _businessId = '';
    _status = ProductCatalogStatus.idle;
    _isRefreshing = false;
    _lastError = null;
    _lastSyncedAt = null;
    _initialLoad = null;
    _filterKey = null;
    _filterResult = const [];
    _menuEvalKey = null;
    _evaluatedMenu = const [];
    _evaluatedHaystacks = const [];
    _hasScheduledProducts = false;
  }

  void _publish({
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    List<ModifierModel>? modifiers,
    List<ModifierSetModel>? modifierSets,
    DateTime? syncedAt,
  }) {
    _products = List<ProductModel>.unmodifiable(products);
    _categories = List<CategoryModel>.unmodifiable(categories);
    if (modifiers != null) {
      _modifiers = List<ModifierModel>.unmodifiable(modifiers);
    }
    if (modifierSets != null) {
      _modifierSets = List<ModifierSetModel>.unmodifiable(modifierSets);
    }
    if (modifiers != null || modifierSets != null) {
      _hasModifierCatalogData =
          _modifiers.isNotEmpty || _modifierSets.isNotEmpty;
    }

    _modifiersById = Map<int, ModifierModel>.unmodifiable({
      for (final m in _modifiers) m.id: m,
    });

    final byProd = <int, List<ResolvedModifierSet>>{};
    for (final ms in _modifierSets) {
      if (!ms.isActive) continue;
      final resolvedMods = <ModifierModel>[];
      if (_modifiersById.isNotEmpty) {
        for (final mid in ms.modifierIds) {
          final m = _modifiersById[mid];
          if (m != null && m.isActive) {
            resolvedMods.add(m);
          }
        }
      }
      if (resolvedMods.isEmpty && ms.inlineModifiers.isNotEmpty) {
        resolvedMods.addAll(ms.inlineModifiers.where((m) => m.isActive));
      }
      if (resolvedMods.isEmpty) continue;

      final resolvedSet = ResolvedModifierSet(
        modifierSet: ms,
        modifiers: List<ModifierModel>.unmodifiable(resolvedMods),
      );
      for (final pid in ms.productIds) {
        byProd.putIfAbsent(pid, () => <ResolvedModifierSet>[]).add(resolvedSet);
      }
    }
    _modifierSetsByProductId = Map<int, List<ResolvedModifierSet>>.unmodifiable(
      byProd.map(
        (k, v) => MapEntry<int, List<ResolvedModifierSet>>(
          k,
          List<ResolvedModifierSet>.unmodifiable(v),
        ),
      ),
    );

    _lastSyncedAt = syncedAt ?? _lastSyncedAt;

    final menu = ServingScheduleHelper.sortByServingSequence(
      products.where((p) => p.isActive),
    );
    _menu = List.unmodifiable(menu);
    _haystacks = List.unmodifiable(menu.map(productSearchText));
    _hasScheduledProducts = menu.any((p) => p.hasServingSchedule);
    _byId = Map.unmodifiable({for (final p in products) p.id: p});

    _menuEvalKey = null;
    _evaluatedMenu = const [];
    _evaluatedHaystacks = const [];
    _filterKey = null;
    _filterResult = const [];
  }

  static String _minuteKey(DateTime dt) =>
      '${dt.year}-${dt.month}-${dt.day}T${dt.hour}:${dt.minute}';

  ({
    String key,
    List<ProductModel> menu,
    List<String> haystacks,
  }) _resolveAvailableMenu([DateTime? moment]) {
    if (!_hasScheduledProducts) {
      return (key: 'all', menu: _menu, haystacks: _haystacks);
    }

    final now = moment ?? clock();
    final timeKey = moment != null
        ? '${now.year}-${now.month}-${now.day}T${now.hour}:${now.minute}:${now.second}'
        : _minuteKey(now);

    if (_menuEvalKey == timeKey) {
      return (
        key: timeKey,
        menu: _evaluatedMenu,
        haystacks: _evaluatedHaystacks,
      );
    }

    final availMenu = <ProductModel>[];
    final availHaystacks = <String>[];
    for (var i = 0; i < _menu.length; i++) {
      final p = _menu[i];
      if (!ServingScheduleHelper.isProductAvailableAt(p, now)) continue;
      availMenu.add(p);
      availHaystacks.add(_haystacks[i]);
    }

    _menuEvalKey = timeKey;
    _evaluatedMenu = List.unmodifiable(availMenu);
    _evaluatedHaystacks = List.unmodifiable(availHaystacks);

    return (
      key: timeKey,
      menu: _evaluatedMenu,
      haystacks: _evaluatedHaystacks,
    );
  }

  String? _filterKey;
  List<ProductModel> _filterResult = const [];

  List<ProductModel> filter({
    int? categoryId,
    String? categoryName,
    String query = '',
    DateTime? now,
  }) {
    final resolved = _resolveAvailableMenu(now);
    final trimmed = query.trim().toLowerCase();
    final key =
        '${resolved.key}\u0000${categoryId ?? ''}\u0000${categoryName ?? ''}\u0000$trimmed';
    if (_filterKey == key) return _filterResult;

    final menu = resolved.menu;
    final haystacks = resolved.haystacks;
    final result = <ProductModel>[];

    for (var i = 0; i < menu.length; i++) {
      final product = menu[i];
      if (categoryId != null && product.categoryId != categoryId) continue;
      if (categoryName != null &&
          categoryName != 'All' &&
          product.categoryName != categoryName) {
        continue;
      }
      if (trimmed.isNotEmpty && !haystacks[i].contains(trimmed)) continue;
      result.add(product);
    }

    _filterKey = key;
    _filterResult = List.unmodifiable(result);
    return _filterResult;
  }

  @visibleForTesting
  Future<void> resetForTests() async {
    clock = () => DateTime.now();
    await clear();
    await _pendingWipe;
    _pendingWipe = null;
  }
}
