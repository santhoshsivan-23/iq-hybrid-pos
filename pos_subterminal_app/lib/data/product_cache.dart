import '../models/models.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT CACHE
//
//  The local half of the catalogue: what this handset already knows about the
//  menu, held so that opening an order does not mean downloading it again.
//
//      Product API ──▶ Product Repository ──▶ ProductCache (SQLite)
//                                                  │
//                                                  ▼
//                                          Product ViewModel
//                                          /              \
//                                    Quick Sale         Dining
//
//  Everything here is keyed by business. A handset can be handed to staff at a
//  different restaurant, and a menu is the last thing that may leak between
//  them — so every row carries the business it belongs to, every read is
//  filtered by it, and signing in as a different business drops the previous
//  one's rows outright. Signing in again as the *same* business keeps them,
//  which is the point: that login should open onto a menu, not a spinner.
//
//  This mirrors the tablet POS's `lib/data/product_cache.dart` deliberately.
//  The two apps read the same catalogue from the same API, and a waiter's
//  handset showing a different menu from the counter it sends orders to is the
//  failure this whole layer exists to make impossible.
// ══════════════════════════════════════════════════════

/// The lowercased haystack a product is searched by.
///
/// Name, SKU and subtitle — as close as this model gets to the server's `LIKE`
/// across five columns, which is what answered the search box before it moved
/// on-device. Built once when the catalogue is stored rather than per
/// keystroke: on a handset, re-lowercasing three fields per product per
/// character typed is work done with a thumb waiting on it.
String productSearchText(ProductModel product) =>
    '${product.name} ${product.sku ?? ''} ${product.subtitle ?? ''}'
        .toLowerCase();

/// A catalogue read back out of local storage, for one business.
class CachedCatalog {
  final List<ProductModel> products;
  final List<CategoryModel> categories;

  /// When the server was last successfully read, or null if it never has been.
  final DateTime? syncedAt;

  const CachedCatalog({
    this.products = const [],
    this.categories = const [],
    this.syncedAt,
  });

  const CachedCatalog.empty() : this();

  /// Whether there is anything here worth showing. Products alone decide it —
  /// categories with no products is an empty menu.
  bool get isEmpty => products.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

abstract class ProductCache {
  /// Prepares the store. Safe to call repeatedly; only the first does work.
  ///
  /// Never throws. A cache that cannot be opened leaves [isPersistent] false
  /// and the app running against the server alone, which is what it did before
  /// this layer existed. Losing the cache must never cost a waiter a service.
  Future<void> open();

  /// Whether what is written here survives a restart. False on web and after a
  /// failed [open].
  bool get isPersistent;

  /// Everything stored for one business, in one read. Empty if that business
  /// has never been synced on this handset.
  Future<CachedCatalog> read(String businessId);

  /// Drops every business's rows except this one.
  ///
  /// Called before a read, so a handset that has changed hands is not merely
  /// filtering the previous restaurant's menu out of its queries — it no longer
  /// has it. The common case is that there is nothing to delete.
  Future<void> retainOnly(String businessId);

  /// Replaces one business's stored catalogue wholesale — the full-refresh path.
  ///
  /// A replace rather than a merge because a full sync is also how a *deleted*
  /// product leaves the handset. Merging would keep it orderable forever.
  Future<void> replaceCatalog({
    required String businessId,
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    required DateTime syncedAt,
  });

  /// Writes only the products given, leaving the rest alone — the delta path,
  /// ready for the day `/api/products` learns to answer "these 25 changed".
  Future<void> upsertProducts(
    String businessId,
    List<ProductModel> products, {
    DateTime? syncedAt,
  });

  /// Drops products by id — the other half of the delta path.
  Future<void> removeProducts(String businessId, List<int> ids);

  /// Writes only the categories given, leaving products and other categories
  /// alone.
  Future<void> upsertCategories(
    String businessId,
    List<CategoryModel> categories,
  );

  /// Drops categories by id.
  Future<void> removeCategories(String businessId, List<int> ids);

  /// Empties the store, for every business.
  Future<void> clear();
}

/// The cache for platforms with no SQLite of their own, and the fallback for a
/// handset whose database would not open.
///
/// It holds the catalogue for as long as the app is running, so opening one
/// table after another still costs nothing. What it cannot do is survive a
/// restart, which turns a cold start back into a download.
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
  }) async {
    _byBusiness[businessId] = CachedCatalog(
      products: List.unmodifiable(products),
      categories: List.unmodifiable(categories),
      syncedAt: syncedAt,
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
      categories: List.unmodifiable(byId.values),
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
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> clear() async => _byBusiness.clear();
}
