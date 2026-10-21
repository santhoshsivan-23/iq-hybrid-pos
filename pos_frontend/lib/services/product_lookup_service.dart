import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../data/product_repository.dart';
import '../models/product_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT LOOKUP SERVICE
//
//  The single answer to "what did that barcode just point at".
//
//      scan barcode
//           ↓
//      local SQLite catalogue, for the signed-in business
//           ↓
//      found? ── yes ──▶ product, no request made
//           └── no  ──▶ products WHERE sku = <scanned>   (the API)
//                            ↓
//                       found? ── yes ──▶ product (name, SKU, price, stock)
//                            └── no  ──▶ Product Not Found
//
//  The device is asked first because it already knows. The catalogue is synced
//  to SQLite and kept up to date by every edit, so the row a scan needs is
//  almost always on disk — and reading it there turns a scan from a round trip
//  into a single indexed query. On a counter whose connection has dropped, it
//  is the difference between ringing an item up and a six-second timeout.
//
//  The API is not removed by that, it is demoted: a product added on another
//  till since this one last synced is not on this device, and the server is the
//  only thing that can say so. Only the server may answer "no such product".
//
//  The scanned value *is* the SKU: a label is generated from the product's SKU
//  and carries nothing else, so the string that comes back off the scanner is
//  the string stored in `sku`. Nothing generates a separate barcode number and
//  nothing rewrites a SKU to make it scannable.
//
//  Deliberately not the product *search* endpoint. Search is a fuzzy match
//  across five columns that can return a list; a scan is an exact hit on one
//  indexed column that returns one product or nothing. Ringing up a near-match
//  because the scanned characters happened to appear inside another product's
//  name is the one mistake a till must never make.
// ══════════════════════════════════════════════════════

/// What a barcode resolved to.
///
/// Three outcomes, not two: a product, a confirmed miss, and "could not ask".
/// The last is kept apart because a network failure must not be shown to a
/// cashier as "this item does not exist" — one means scan it again, the other
/// means go and add the product.
class BarcodeLookupResult {
  final ProductModel? product;

  /// Set when the lookup could not be completed at all.
  final String? error;

  const BarcodeLookupResult._({this.product, this.error});

  const BarcodeLookupResult.found(ProductModel product)
      : this._(product: product);

  const BarcodeLookupResult.notFound() : this._();

  const BarcodeLookupResult.failed(String message) : this._(error: message);

  bool get isFound => product != null;
  bool get isNotFound => product == null && error == null;
  bool get hasError => error != null;
}

class ProductLookupService {
  ProductLookupService._();
  static final ProductLookupService instance = ProductLookupService._();

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  /// The local catalogue a scan is resolved against before the network.
  @visibleForTesting
  ProductRepository repository = ProductRepository.instance;

  /// Whose catalogue to search — the business signed in on this till.
  ///
  /// Resolved the same way the product catalogue resolves it, so a scan reads
  /// the rows that sync wrote rather than a bucket of its own. An empty string
  /// is a valid key: it is what a device that has not signed in yet stores
  /// under.
  ///
  /// Overridable so a test can name a business without a signed-in session.
  @visibleForTesting
  Future<String> Function() resolveBusinessId = () async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      return '';
    }
  };

  /// Barcodes resolved during this session.
  ///
  /// A cashier scanning six of the same bottle should cost one request, not
  /// six. Only hits are cached: a miss is the case an operator fixes by adding
  /// the product, and caching it would keep the till saying "not found" after
  /// they had.
  final Map<String, ProductModel> _cache = {};

  /// Short, because a scan sits between the cashier's hand and the bag.
  ///
  /// A slower answer than this is worse than no answer — the cashier has
  /// already scanned again by then.
  static const Duration _timeout = Duration(seconds: 6);

  /// Resolves a scanned barcode to the product that carries it.
  Future<BarcodeLookupResult> findByBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return const BarcodeLookupResult.notFound();

    final cached = _cache[code];
    if (cached != null) return BarcodeLookupResult.found(cached);

    // The device first. A synced till holds the product already, and reading it
    // from SQLite is what keeps a scan instant — and what keeps it working at
    // all when the counter's connection is down.
    final local = await _findLocally(code);
    if (local != null) {
      _cache[code] = local;
      return BarcodeLookupResult.found(local);
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _findByBarcodeFirebase(code);
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/barcode/${Uri.encodeComponent(code)}',
      );
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(_timeout);

      final body = jsonDecode(response.body);
      if (body is! Map) {
        return const BarcodeLookupResult.failed('Unexpected response from server.');
      }

      // 404 is the documented "no such barcode" answer, not a transport
      // failure, so it is read from the body rather than the status code.
      if (body['found'] != true) {
        if (body['success'] == false && response.statusCode >= 500) {
          return BarcodeLookupResult.failed(
            body['message']?.toString() ?? 'Lookup failed.',
          );
        }
        return const BarcodeLookupResult.notFound();
      }

      final raw = body['product'];
      if (raw is! Map) return const BarcodeLookupResult.notFound();

      final product = ProductModel.fromJson(Map<String, dynamic>.from(raw));
      _cache[code] = product;
      return BarcodeLookupResult.found(product);
    } catch (_) {
      return const BarcodeLookupResult.failed(
        'Could not reach the server to look up that barcode.',
      );
    }
  }

  /// The signed-in business's stored catalogue, asked for one code.
  ///
  /// Never throws and never blocks the scan: anything that goes wrong here —
  /// unreadable credentials, a cache that cannot open, a platform with no
  /// SQLite at all — comes back null, and the lookup carries on to the API
  /// exactly as it did before this step existed.
  Future<ProductModel?> _findLocally(String code) async {
    try {
      final businessId = await resolveBusinessId();
      return await repository.findCachedByScanCode(businessId, code);
    } catch (error) {
      debugPrint('Local barcode lookup unavailable: $error');
      return null;
    }
  }

  Future<BarcodeLookupResult> _findByBarcodeFirebase(String code) async {
    try {
      final businessId = await resolveBusinessId();
      final effectiveBusinessId = businessId.isEmpty ? '100' : businessId;
      final ref = PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(effectiveBusinessId)
          .collection('products');

      // Query by SKU first
      var querySnapshot = await ref
          .where('sku', isEqualTo: code)
          .limit(1)
          .get()
          .timeout(_timeout);

      // Fallback query by barcode
      if (querySnapshot.docs.isEmpty) {
        querySnapshot = await ref
            .where('barcode', isEqualTo: code)
            .limit(1)
            .get()
            .timeout(_timeout);
      }

      if (querySnapshot.docs.isEmpty) {
        return const BarcodeLookupResult.notFound();
      }

      final doc = querySnapshot.docs.first;
      final raw = doc.data();
      final product = ProductModel.fromJson({
        ...raw,
        'id': raw['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
      });

      _cache[code] = product;
      return BarcodeLookupResult.found(product);
    } catch (e) {
      return BarcodeLookupResult.failed('Firestore barcode lookup error: $e');
    }
  }

  /// Drops cached lookups.
  ///
  /// Called after the catalogue is edited, so a price change or a re-pointed
  /// barcode is not served from a copy taken before the edit.
  void clearCache() => _cache.clear();

  /// Drops one barcode from the cache.
  void invalidate(String barcode) => _cache.remove(barcode.trim());
}
