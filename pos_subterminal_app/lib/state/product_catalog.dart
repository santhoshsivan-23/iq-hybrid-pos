import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/product_cache.dart';
import '../data/product_repository.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/pos_service.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT CATALOGUE  —  the shared product state
//
//                    Quick Sale ──┐
//                                 ├──▶ ProductCatalog ──▶ ProductRepository
//                    Dining ──────┘         │                     │
//                                           │              Local Product DB
//                                    notifyListeners
//
//  One catalogue for the whole handset, loaded once. Every order composer —
//  whichever table opened it, and every quick sale — reads from this and none
//  of them talks to the product API. That is what makes a waiter working eight
//  tables in a row cost one download instead of eight.
//
//  The split with the database underneath is deliberate. The database is where
//  the catalogue *lives* — it survives the app closing, and a handset that
//  loses signal between courses still has a menu. This is what the app is
//  *using*, and the notification that it changed.
// ══════════════════════════════════════════════════════

/// The pseudo-category meaning "no category filter". A filter value, not a
/// category anyone created — hence an id of null rather than a magic number.
const int? kAllCategories = null;

enum ProductCatalogStatus {
  /// Nothing has asked for it yet.
  idle,

  /// A first load is in flight — the cache read, or the download that follows
  /// when the cache turns out to be empty.
  loading,

  /// There are products to show. Not the same as "fresh": a catalogue read off
  /// disk at start-up is ready before the server has been spoken to at all.
  ready,
}

class ProductCatalog extends ChangeNotifier {
  ProductCatalog._();
  static final ProductCatalog instance = ProductCatalog._();

  /// Overridable for tests.
  @visibleForTesting
  ProductRepository repository = ProductRepository.instance;

  /// How the catalogue learns which restaurant it belongs to.
  ///
  /// Overridable so a test can name a business without standing up a signed-in
  /// session. An empty string is a valid key — it is what a handset that has
  /// not signed in yet caches under, and it keeps that state from colliding
  /// with any real business.
  @visibleForTesting
  Future<String> Function() resolveBusinessId = () async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      // Unreadable storage is not a reason to refuse to load a menu. The empty
      // key is its own bucket, so nothing cached under it can be mistaken for a
      // real business's catalogue.
      return '';
    }
  };

  // ── State ───────────────────────────────────────────────────

  /// The business whose catalogue is currently loaded.
  String _businessId = '';

  List<ProductModel> _products = const [];
  List<CategoryModel> _categories = const [];
  Map<int, ProductModel> _byId = const {};

  /// Lowercased search text per entry of [_products], in the same order.
  List<String> _haystacks = const [];

  ProductCatalogStatus _status = ProductCatalogStatus.idle;
  bool _isRefreshing = false;
  String? _lastError;
  DateTime? _lastSyncedAt;

  /// The in-flight first load, so two screens opening at once share one.
  Future<void>? _initialLoad;

  /// A stored catalogue being erased in the background. See [clear].
  Future<void>? _pendingWipe;

  // ── Reads ───────────────────────────────────────────────────

  /// Everything cached. The API is asked for Active products only, so this is
  /// already the sellable menu — an Inactive item never reaches the handset.
  List<ProductModel> get products => _products;

  List<CategoryModel> get categories => _categories;

  ProductCatalogStatus get status => _status;

  /// Whether there is nothing to draw yet.
  ///
  /// The only state that earns a spinner. A refresh over an existing catalogue
  /// is not one — the products stay on screen while it runs.
  bool get isInitialLoading =>
      _status != ProductCatalogStatus.ready && _products.isEmpty;

  /// Whether a sync is running. Drives the Refresh button's disabled and
  /// spinning state.
  bool get isRefreshing => _isRefreshing;

  /// Why the last sync failed, if it did. Cleared by the next success.
  String? get lastError => _lastError;

  /// When the server was last read successfully — restored from the cache on a
  /// cold start. Null means never, on this device.
  DateTime? get lastSyncedAt => _lastSyncedAt;

  ProductModel? productById(int id) => _byId[id];

  /// The business whose catalogue is loaded. Empty before the first load.
  String get businessId => _businessId;

  // ── Loading ─────────────────────────────────────────────────

  /// Makes sure there is a catalogue, without insisting it is a fresh one.
  ///
  /// Called every time an order composer opens. What it does on the second and
  /// later calls is the point of this whole file: nothing.
  ///
  ///     already loaded ──▶ return, no request
  ///     cache has rows ──▶ publish them, no request
  ///     cache is empty ──▶ download, store, publish
  Future<void> ensureLoaded() {
    if (_status == ProductCatalogStatus.ready) return Future.value();
    return _initialLoad ??= _load();
  }

  Future<void> _load() async {
    _status = ProductCatalogStatus.loading;
    notifyListeners();

    try {
      // A sign-out may still be erasing the previous business's catalogue.
      // Wait it out rather than racing it.
      await _pendingWipe;

      _businessId = await resolveBusinessId();

      // Same business as last time → what is on disk is theirs, and this reads
      // it. A different one → `loadFromCache` has already dropped the previous
      // restaurant's rows on the way past, so this comes back empty and the
      // sync below fetches the new business's menu instead.
      final cached = await repository.loadFromCache(_businessId);

      if (cached.isNotEmpty) {
        // The restart case: on screen from disk, with no request made and none
        // waited for. Refreshing from here is the waiter's decision, not a cost
        // the app imposes on every launch.
        _publish(
          products: cached.products,
          categories: cached.categories,
          syncedAt: cached.syncedAt,
        );
        _status = ProductCatalogStatus.ready;
        notifyListeners();
        return;
      }

      // Nothing stored — first run on this handset, or straight after a
      // sign-out.
      await _sync();
    } finally {
      _initialLoad = null;
    }
  }

  /// Synchronizes the catalogue from the server.
  /// Uses incremental delta sync when a cached catalogue and active terminal
  /// exist (unless [forceFull] is true), falling back to full sync otherwise.
  Future<bool> refresh({bool forceFull = false}) async {
    if (_isRefreshing) return false;
    return _sync(forceFull: forceFull);
  }

  Future<bool> _sync({bool forceFull = false}) async {
    _isRefreshing = true;
    _lastError = null;
    notifyListeners();

    try {
      // Resolved every time rather than trusted from the last load: Refresh can
      // be tapped on a handset that has since been signed into by someone else,
      // and the catalogue it fetches must be stored under whoever is signed in
      // *now*.
      _businessId = await resolveBusinessId();

      final hasTerminal = (PosService.instance.terminal?.id ?? 0) > 0;
      final useIncremental = !forceFull && hasTerminal && _products.isNotEmpty;

      final result = useIncremental
          ? await repository.syncDelta(businessId: _businessId)
          : await repository.sync(
              businessId: _businessId,
              since: _lastSyncedAt,
            );

      if (!result.success) {
        // Everything already loaded stays exactly where it is. A handset that
        // blanked its menu because the wifi dropped would be useless at the
        // precise moment that is hardest to fix — mid-service, on the floor.
        _lastError = result.message ?? 'Unable to refresh products.';

        // Ready even when there is nothing to show. The attempt is over, and a
        // screen left on its spinner would be waiting for something that is
        // never coming — the failed *first* load on a handset with an empty
        // cache is exactly that case. An empty grid carrying [lastError] is the
        // honest answer, and it is one a waiter can act on.
        _status = ProductCatalogStatus.ready;
        return false;
      }

      _publish(
        products: result.products,
        categories: result.categories,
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

  /// Forgets the loaded catalogue, leaving the stored one alone.
  ///
  /// This is what signing out does. The rows on disk are stamped with the
  /// business they belong to, so isolation is already guaranteed at the next
  /// load — dropping them here as well would only punish the common case, where
  /// the same restaurant's staff sign back in tomorrow and should open onto a
  /// menu rather than a download.
  void endSession() {
    _resetMemory();
    notifyListeners();
  }

  /// Drops everything, in memory and on disk, for every business.
  ///
  /// The in-memory half happens here and now; erasing the stored copy is left
  /// running and remembered in [_pendingWipe], which the next load waits on, so
  /// nothing sits on a spinner while a database is emptied and no later read
  /// races the erase.
  Future<void> clear() async {
    _pendingWipe = repository.clearCache();
    _resetMemory();
    notifyListeners();
  }

  void _resetMemory() {
    _products = const [];
    _categories = const [];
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
  }

  void _publish({
    required List<ProductModel> products,
    required List<CategoryModel> categories,
    DateTime? syncedAt,
  }) {
    _products = List.unmodifiable(products);
    _categories = List.unmodifiable(categories);
    _lastSyncedAt = syncedAt ?? _lastSyncedAt;
    _haystacks = List.unmodifiable(products.map(productSearchText));
    _byId = Map.unmodifiable({for (final p in products) p.id: p});

    // Anything memoised was computed against the catalogue this just replaced.
    _filterKey = null;
    _filterResult = const [];
  }

  // ── Search and filtering ────────────────────────────────────

  String? _filterKey;
  List<ProductModel> _filterResult = const [];

  /// The products matching a category and a search box, as the grid should show
  /// them.
  ///
  /// Local. This was two server queries — one per category chip, one per
  /// debounced keystroke — so a waiter typing "chi" cost a round trip and a
  /// 350ms wait before anything appeared. The last answer is kept, because the
  /// composer calls this from `build` and a rebuild caused by something else
  /// (a cart line, the keyboard opening) must not re-scan the catalogue.
  List<ProductModel> filter({int? categoryId, String query = ''}) {
    final trimmed = query.trim().toLowerCase();
    final key = '${categoryId ?? ''} $trimmed';
    if (_filterKey == key) return _filterResult;

    final result = <ProductModel>[];

    for (var i = 0; i < _products.length; i++) {
      final product = _products[i];
      if (categoryId != null && product.categoryId != categoryId) continue;
      if (trimmed.isNotEmpty && !_haystacks[i].contains(trimmed)) continue;
      result.add(product);
    }

    _filterKey = key;
    _filterResult = List.unmodifiable(result);
    return _filterResult;
  }

  /// Puts the catalogue back to a just-started state.
  ///
  /// Only for tests: this is a singleton, so without it one test's catalogue
  /// would answer the next one's first load and no request would be made.
  ///
  /// Unlike [clear] this waits for the wipe to finish. A test's `setUp` runs
  /// outside the fake clock its body runs under, so a wipe left in flight would
  /// be a future the test can never complete — and the first load, which waits
  /// on it, would hang rather than fetch.
  @visibleForTesting
  Future<void> resetForTests() async {
    await clear();
    await _pendingWipe;
    _pendingWipe = null;
  }
}
