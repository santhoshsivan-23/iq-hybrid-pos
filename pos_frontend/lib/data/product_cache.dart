import '../models/category_model.dart';
import '../models/modifier_model.dart';
import '../models/product_model.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT CACHE
//
//  The local half of the catalogue: what this device already knows about the
//  menu, held so that opening the till does not mean downloading it again.
//
//      Product API ──▶ Product Repository ──▶ ProductCache (SQLite)
//                                                  │
//                                                  ▼
//                                          Product ViewModel
//                                          /              \
//                                    Quick Sale         Dine-In
//
//  Everything here is keyed by business. One till can be signed into by two
//  different restaurants, and a menu is the last thing that may leak between
//  them — so every row carries the business it belongs to, every read is
//  filtered by it, and signing in as a different business drops the previous
//  one's rows outright. Signing in again as the *same* business keeps them,
//  which is the whole point: that login should open onto a menu, not a spinner.
//
//  An interface rather than a class because the storage under it is not the
//  same everywhere: a Windows till and an Android handheld both get SQLite
//  through different plugins, and a browser gets neither. Everything above
//  this line is written once against the interface, so the repository has no
//  idea which one it is talking to and no screen ever has to care.
// ══════════════════════════════════════════════════════

/// The lowercased haystack a product is searched by.
///
/// Name and SKU, which is exactly what the two ordering screens matched on
/// before the search moved in here — deliberately not widened to brand or
/// subtitle. A scan puts the scanned code into the same search box, and a
/// broader haystack could put a *different* product at the top of the grid
/// because its brand happened to contain those characters.
///
/// Built once when the catalogue is stored rather than per keystroke: with
/// 5,000 products, lowercasing two fields per product per character typed is
/// 10,000 string allocations a keystroke. The SQLite cache writes it into a
/// column and the ViewModel builds the same string for its in-memory index, so
/// a search matches identically whichever answers it.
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

  /// Whether there is anything here worth showing.
  ///
  /// Products alone decide it. A catalogue with categories and no products is
  /// an empty menu, and opening Quick Sale onto one would look exactly like a
  /// restaurant that sells nothing.
  bool get isEmpty => products.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

abstract class ProductCache {
  /// Prepares the store. Safe to call repeatedly; only the first does work.
  ///
  /// Never throws. A cache that cannot be opened — an unsupported platform, a
  /// read-only data directory, a corrupt file — leaves [isPersistent] false and
  /// the POS running against the server alone, which is what it did before this
  /// layer existed. Losing the cache must never cost the counter a shift.
  Future<void> open();

  /// Whether what is written here will still be here after a restart.
  ///
  /// False on web and after a failed [open]. Worth exposing because it changes
  /// what a cold start means: with it, products are on screen before the first
  /// request; without it, the first load is always a download.
  bool get isPersistent;

  /// Everything stored for one business, in one read. Empty if that business
  /// has never been synced on this device.
  Future<CachedCatalog> read(String businessId);

  /// The one product this business stores under a scanned code, or null.
  ///
  /// The scan path's read, kept apart from [read] on purpose: resolving a
  /// barcode by pulling 5,000 rows off disk and decoding every payload to look
  /// at one column would put the whole catalogue between the cashier's hand and
  /// the bag. This is a single indexed row instead.
  ///
  /// Matches the server: `sku` first, the legacy `barcode` column only after it
  /// misses, so a till answers a scan with the same product whether the answer
  /// came from here or from the API.
  Future<ProductModel?> findByScanCode(String businessId, String code);

  /// Drops every business's rows except this one.
  ///
  /// Called before a read, so a till that has changed hands is not merely
  /// filtering the previous restaurant's menu out of its queries — it no longer
  /// has it. Returns true if rows belonging to another business were removed.
  Future<bool> retainOnly(String businessId);

  /// Replaces one business's stored catalogue wholesale — the full-refresh path.
  ///
  /// A replace rather than a merge because a full sync is also how a *deleted*
  /// product leaves the till. Merging would keep selling it forever.
  Future<void> replaceCatalog({
    required String businessId,
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
    List<ModifierModel> modifiers = const [],
    List<ModifierSetModel> modifierSets = const [],
  });

  /// Stores/replaces modifiers and modifier sets along with their mapping tables.
  Future<void> replaceModifiers({
    required String businessId,
    required List<ModifierModel> modifiers,
    required List<ModifierSetModel> modifierSets,
  });

  /// Upserts individual modifiers from incremental delta sync.
  Future<void> upsertModifiers(String businessId, List<ModifierModel> modifiers);

  /// Drops deleted modifiers and unlinks them from modifier sets.
  Future<void> removeModifiers(String businessId, List<int> ids);

  /// Upserts modifier sets and atomically refreshes their product and modifier links.
  Future<void> upsertModifierSets(
    String businessId,
    List<ModifierSetModel> modifierSets,
  );

  /// Drops deleted modifier sets and their mappings.
  Future<void> removeModifierSets(String businessId, List<int> ids);

  /// Writes only the products given, leaving the rest of the catalogue alone.
  ///
  /// Two callers: an Inventory edit, which has the one product the server just
  /// confirmed and no reason to re-download the other 4,999; and the delta sync
  /// the architecture is built to grow into.
  Future<void> upsertProducts(
    String businessId,
    List<ProductModel> products, {
    DateTime? syncedAt,
  });

  /// Drops products by id — an Inventory delete, or rows a delta sync reports
  /// as deleted.
  Future<void> removeProducts(String businessId, List<int> ids);

  /// Searches cached products for one business by name, SKU, or barcode.
  Future<List<ProductModel>> searchProducts(
    String businessId,
    String query, {
    int limit = 50,
  });

  /// Direct stock count and status update for one product (e.g. from real-time socket events).
  Future<void> updateStockDirect(
    String businessId,
    int productId,
    int? stock,
    String stockStatus, {
    bool? trackStock,
  });

  /// Writes only the categories given, leaving products and other categories
  /// alone. Appended in the order supplied if they are new.
  Future<void> upsertCategories(
    String businessId,
    List<CategoryModel> categories,
  );

  /// Drops categories by id.
  ///
  /// Does *not* touch the products that pointed at them — the server's own
  /// `ON DELETE SET NULL` is mirrored a layer up, where the product rows can be
  /// rewritten with their category cleared.
  Future<void> removeCategories(String businessId, List<int> ids);

  /// Empties the store, for every business.
  Future<void> clear();
}

/// The cache for platforms with no SQLite of their own, and the fallback for a
/// device whose database would not open.
///
/// It holds the catalogue for as long as the app is running, so navigating
/// between Quick Sale and Dine-In still costs nothing. What it cannot do is
/// survive a restart, which turns a cold start back into a download.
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
    // Two passes rather than one, so a product whose *legacy* barcode happens
    // to equal another product's SKU cannot win the tie — the same precedence
    // the server's `ORDER BY (sku = ?) DESC` gives.
    for (final product in products) {
      if (_sameCode(product.sku, wanted)) return product;
    }
    for (final product in products) {
      if (_sameCode(product.barcode, wanted)) return product;
    }
    return null;
  }

  /// Case-insensitively, and ignoring the whitespace a scanner can append.
  ///
  /// Code 39 carries uppercase only, so a SKU stored in lower case comes back
  /// off the gun in upper case; matching exactly would send that scan to the
  /// network for a product this device already has.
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
      products: List.unmodifiable(byId.values),
      categories: current.categories,
      syncedAt: syncedAt ?? current.syncedAt,
    );
  }

  @override
  Future<void> removeProducts(String businessId, List<int> ids) async {
    if (ids.isEmpty) return;
    final current = await read(businessId);
    final drop = ids.toSet();
    _byBusiness[businessId] = CachedCatalog(
      products: List.unmodifiable(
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
        products: List.unmodifiable(list),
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
