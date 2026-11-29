import '../models/models.dart';

String productSearchText(ProductModel product) =>
    '${product.name} ${product.sku ?? ''} ${product.subtitle ?? ''}'.toLowerCase();

class CachedCatalog {
  final List<ProductModel> products;
  final List<CategoryModel> categories;
  final List<ModifierModel> modifiers;
  final List<ModifierSetModel> modifierSets;
  final DateTime? syncedAt;

  const CachedCatalog({
    this.products = const [],
    this.categories = const [],
    this.modifiers = const [],
    this.modifierSets = const [],
    this.syncedAt,
  });

  const CachedCatalog.empty() : this();

  bool get isEmpty => products.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

abstract class ProductCache {
  Future<void> open();

  bool get isPersistent;

  Future<CachedCatalog> read(String businessId);

  Future<void> retainOnly(String businessId);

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

  Future<void> upsertCategories(
    String businessId,
    List<CategoryModel> categories,
  );

  Future<void> removeCategories(String businessId, List<int> ids);

  Future<void> clear();
}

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
  Future<void> retainOnly(String businessId) async {
    _byBusiness.removeWhere((key, _) => key != businessId);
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
    final nextMods =
        current.modifiers.where((m) => !drop.contains(m.id)).toList();
    final nextSets = current.modifierSets.map((ms) {
      final filteredMIds =
          ms.modifierIds.where((id) => !drop.contains(id)).toList();
      final filteredInline =
          ms.inlineModifiers.where((m) => !drop.contains(m.id)).toList();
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
      categories: List<CategoryModel>.unmodifiable(byId.values),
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
      categories: List<CategoryModel>.unmodifiable(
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
