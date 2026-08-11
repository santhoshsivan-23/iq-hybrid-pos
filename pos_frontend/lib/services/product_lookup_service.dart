import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../models/product_model.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT LOOKUP SERVICE
//
//  The single answer to "what did that barcode just point at".
//
//      scan barcode
//           ↓
//      products WHERE sku = <scanned>
//           ↓
//      found? ── yes ──▶ product (name, SKU, price, stock)
//           └── no  ──▶ Product Not Found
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

  /// Drops cached lookups.
  ///
  /// Called after the catalogue is edited, so a price change or a re-pointed
  /// barcode is not served from a copy taken before the edit.
  void clearCache() => _cache.clear();

  /// Drops one barcode from the cache.
  void invalidate(String barcode) => _cache.remove(barcode.trim());
}
