import '../models/models.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT CACHE
//
//  The local half of the catalogue: what this handset already knows about the
//  menu, matching the Primary POS Frontend's SQLite schema and relationships
//  for Products, Categories, Modifiers, Modifier Sets, and local images.
// ══════════════════════════════════════════════════════

/// The lowercased haystack a product is searched by.
String productSearchText(ProductModel product) =>
    '${product.name} ${product.sku ?? ''}'.toLowerCase();

/// A catalogue read back out of local storage, for one business.
class CachedCatalog {
  final List<ProductModel> products;
  final List<CategoryModel> categories;
  final List<ModifierModel> modifiers;
  final List<ModifierSetModel> modifierSets;

  /// When the server was last successfully read, or null if it never has been.
  final DateTime? syncedAt;

  const CachedCatalog({
    this.products = const [],
    this.categories = const [],
    this.modifiers = const [],
    this.modifierSets = const [],
    this.syncedAt,
  });

  const CachedCatalog.empty() : this();

  /// Whether there is anything here worth showing. Products alone decide it —
  /// categories with no products is an empty menu.
  bool get isEmpty => products.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

abstract class ProductCache {
  Future<void> open();

  bool get isPersistent;

  Future<CachedCatalog> read(String businessId);

  Future<ProductModel?> findByScanCode(String businessId, String code);

  Future<bool> retainOnly(String businessId);

  Future<void> replaceCatalog({
    required String businessId,
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
    List<ModifierModel> modifiers = const [],
    List<ModifierSetModel> modifierSets = const [],
  });

  Future<void> replaceModifiers({
    required String businessId,
    required List<ModifierModel> modifiers,
    required List<ModifierSetModel> modifierSets,
  });

  Future<void> upsertModifiers(String businessId, List<ModifierModel> modifiers);

  Future<void> removeModifiers(String businessId, List<int> ids);

  Future<void> upsertModifierSets(
    String businessId,
    List<ModifierSetModel> modifierSets,
  );

  Future<void> removeModifierSets(String businessId, List<int> ids);

  Future<void> upsertProducts(
    String businessId,
    List<ProductModel> products, {
    DateTime? syncedAt,
  });

  Future<void> removeProducts(String businessId, List<int> ids);

  Future<List<ProductModel>> searchProducts(
    String businessId,
    String query, {
    int limit = 50,
  });

  Future<void> updateStockDirect(
    String businessId,
    int productId,
    int? stock,
    String stockStatus, {
    bool? trackStock,
  });

  Future<void> upsertCategories(
    String businessId,
    List<CategoryModel> categories,
  );

  Future<void> removeCategories(String businessId, List<int> ids);

  Future<void> clear();
}

/// The cache for platforms with no SQLite of their own, and the fallback for a
/// handset whose database would not open.
class InMemoryProductCache implements ProductCache {
  final Map<String, CachedCatalog> _byBusiness = {};

  @override
  bool get isPersistent => false;

  @override
  Future<void> open() async {}

  @override
  Future<CachedCatalog> read(String businessId) async =>
      _byBusiness[businessId] ?? const CachedCatalog.empty();

  @override
  Future<ProductModel?> findByScanCode(String businessId, String code) async {
    final wanted = code.trim();
    if (wanted.isEmpty) return null;

    final products = (await read(businessId)).products;
    for (final product in products) {
      if (_sameCode(product.sku, wanted)) return product;
    }
    for (final product in products) {
      if (_sameCode(product.barcode, wanted)) return product;
    }
    return null;
  }

  static bool _sameCode(String? stored, String wanted) {
    final value = stored?.trim();
    if (value == null || value.isEmpty) return false;
    return value.toLowerCase() == wanted.toLowerCase();
  }

  @override
  Future<bool> retainOnly(String businessId) async {
    final before = _byBusiness.length;
    _byBusiness.removeWhere((key, _) => key != businessId);
    return _byBusiness.length < before;
  }

  @override
  Future<void> replaceCatalog({
    required String businessId,
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
    List<ModifierModel> modifiers = const [],
    List<ModifierSetModel> modifierSets = const [],
  }) async {
    _byBusiness[businessId] = CachedCatalog(
      products: List<ProductModel>.unmodifiable(products),
      categories: List<CategoryModel>.unmodifiable(categories),
      modifiers: List<ModifierModel>.unmodifiable(modifiers),
      modifierSets: List<ModifierSetModel>.unmodifiable(modifierSets),
      syncedAt: syncedAt,
    );
  }

  @override
  Future<void> replaceModifiers({
    required String businessId,
    required List<ModifierModel> modifiers,
    required List<ModifierSetModel> modifierSets,
  }) async {
    final current = await read(businessId);
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: current.categories,
      modifiers: List<ModifierModel>.unmodifiable(modifiers),
      modifierSets: List<ModifierSetModel>.unmodifiable(modifierSets),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> upsertModifiers(
    String businessId,
    List<ModifierModel> modifiers,
  ) async {
    if (modifiers.isEmpty) return;
    final current = await read(businessId);
    final byId = {for (final m in current.modifiers) m.id: m};
    for (final m in modifiers) {
      byId[m.id] = m;
    }
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: current.categories,
      modifiers: List<ModifierModel>.unmodifiable(byId.values),
      modifierSets: current.modifierSets,
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> removeModifiers(String businessId, List<int> ids) async {
    if (ids.isEmpty) return;
    final current = await read(businessId);
    final drop = ids.toSet();
    final nextMods = current.modifiers.where((m) => !drop.contains(m.id)).toList();
    final nextSets = current.modifierSets.map((ms) {
      final filteredMIds = ms.modifierIds.where((id) => !drop.contains(id)).toList();
      final filteredInline = ms.inlineModifiers.where((m) => !drop.contains(m.id)).toList();
      return ModifierSetModel(
        id: ms.id,
        businessId: ms.businessId,
        name: ms.name,
        minSelection: ms.minSelection,
        maxSelection: ms.maxSelection,
        status: ms.status,
        displayOrder: ms.displayOrder,
        productIds: ms.productIds,
        modifierIds: List<int>.unmodifiable(filteredMIds),
        inlineModifiers: List<ModifierModel>.unmodifiable(filteredInline),
        updatedAt: ms.updatedAt,
      );
    }).toList();
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: current.categories,
      modifiers: List<ModifierModel>.unmodifiable(nextMods),
      modifierSets: List<ModifierSetModel>.unmodifiable(nextSets),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> upsertModifierSets(
    String businessId,
    List<ModifierSetModel> modifierSets,
  ) async {
    if (modifierSets.isEmpty) return;
    final current = await read(businessId);
    final byId = {for (final s in current.modifierSets) s.id: s};
    for (final s in modifierSets) {
      byId[s.id] = s;
    }
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: current.categories,
      modifiers: current.modifiers,
      modifierSets: List<ModifierSetModel>.unmodifiable(byId.values),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> removeModifierSets(String businessId, List<int> ids) async {
    if (ids.isEmpty) return;
    final current = await read(businessId);
    final drop = ids.toSet();
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: current.categories,
      modifiers: current.modifiers,
      modifierSets: List<ModifierSetModel>.unmodifiable(
        current.modifierSets.where((s) => !drop.contains(s.id)),
      ),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> upsertProducts(
    String businessId,
    List<ProductModel> products, {
    DateTime? syncedAt,
  }) async {
    final current = await read(businessId);
    final byId = {for (final p in current.products) p.id: p};
    for (final p in products) {
      byId[p.id] = p;
    }
    _byBusiness[businessId] = CachedCatalog(
      products: List<ProductModel>.unmodifiable(byId.values),
      categories: current.categories,
      modifiers: current.modifiers,
      modifierSets: current.modifierSets,
      syncedAt: syncedAt ?? current.syncedAt,
    );
  }

  @override
  Future<void> removeProducts(String businessId, List<int> ids) async {
    if (ids.isEmpty) return;
    final current = await read(businessId);
    final drop = ids.toSet();
    _byBusiness[businessId] = CachedCatalog(
      products: List<ProductModel>.unmodifiable(
        current.products.where((p) => !drop.contains(p.id)),
      ),
      categories: current.categories,
      modifiers: current.modifiers,
      modifierSets: current.modifierSets,
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<List<ProductModel>> searchProducts(
    String businessId,
    String query, {
    int limit = 50,
  }) async {
    final wanted = query.trim().toLowerCase();
    if (wanted.isEmpty) return const [];

    final catalog = await read(businessId);
    final results = <ProductModel>[];
    for (final p in catalog.products) {
      final name = p.name.toLowerCase();
      final sku = p.sku?.toLowerCase() ?? '';
      final barcode = p.barcode?.toLowerCase() ?? '';
      if (name.contains(wanted) || sku.contains(wanted) || barcode.contains(wanted)) {
        results.add(p);
        if (results.length >= limit) break;
      }
    }
    return results;
  }

  @override
  Future<void> updateStockDirect(
    String businessId,
    int productId,
    int? stock,
    String stockStatus, {
    bool? trackStock,
  }) async {
    final current = await read(businessId);
    final list = List<ProductModel>.from(current.products);
    final idx = list.indexWhere((p) => p.id == productId);
    if (idx >= 0) {
      list[idx] = list[idx].copyWith(
        stock: stock,
        stockStatus: stockStatus,
        trackStock: trackStock ?? list[idx].trackStock,
      );
      _byBusiness[businessId] = CachedCatalog(
        products: List<ProductModel>.unmodifiable(list),
        categories: current.categories,
        modifiers: current.modifiers,
        modifierSets: current.modifierSets,
        syncedAt: current.syncedAt,
      );
    }
  }

  @override
  Future<void> upsertCategories(
    String businessId,
    List<CategoryModel> categories,
  ) async {
    if (categories.isEmpty) return;
    final current = await read(businessId);
    final byId = {for (final c in current.categories) c.id: c};
    for (final c in categories) {
      byId[c.id] = c;
    }
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: List.unmodifiable(byId.values),
      modifiers: current.modifiers,
      modifierSets: current.modifierSets,
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> removeCategories(String businessId, List<int> ids) async {
    if (ids.isEmpty) return;
    final current = await read(businessId);
    final drop = ids.toSet();
    _byBusiness[businessId] = CachedCatalog(
      products: current.products,
      categories: List.unmodifiable(
        current.categories.where((c) => !drop.contains(c.id)),
      ),
      modifiers: current.modifiers,
      modifierSets: current.modifierSets,
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> clear() async => _byBusiness.clear();
}
