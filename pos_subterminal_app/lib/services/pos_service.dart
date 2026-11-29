import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../state/floor_plan_state.dart';
import '../utils/api_error_helper.dart';
import '../utils/order_pricing.dart';
import 'auth_service.dart';
import 'floor_table_service.dart';
import 'settings_service.dart';

class ActiveTableOrder {
  final bool available;
  final Map<String, dynamic>? order;

  const ActiveTableOrder.found(Map<String, dynamic> this.order)
      : available = true;

  const ActiveTableOrder.none()
      : available = true,
        order = null;

  const ActiveTableOrder.unavailable()
      : available = false,
        order = null;

  bool get hasOrder => order != null;
}

class ProductPageFetch {
  final List<ProductModel> products;
  final int totalPages;
  final String? error;

  const ProductPageFetch.ok(this.products, {this.totalPages = 1})
      : error = null;

  const ProductPageFetch.failed(String this.error)
      : products = const [],
        totalPages = 1;

  bool get failed => error != null;
}

class CategoryFetch {
  final List<CategoryModel> categories;
  final String? error;

  const CategoryFetch.ok(this.categories) : error = null;

  const CategoryFetch.failed(String this.error) : categories = const [];

  bool get failed => error != null;
}

/// Typed result of `GET /api/products/sync-status` matching POS Front-End.
class ProductSyncStatus {
  final bool syncRequired;
  final int pendingCount;
  final List<int> pendingProductIds;
  final List<int> pendingModifierIds;
  final List<int> pendingModifierSetIds;
  final String? message;
  final bool reachable;
  final bool isRegisterOpen;
  final String? registerStatus;
  final Map<String, dynamic>? cashRegisterData;
  final String? failureReason;

  const ProductSyncStatus({
    required this.syncRequired,
    this.pendingCount = 0,
    this.pendingProductIds = const [],
    this.pendingModifierIds = const [],
    this.pendingModifierSetIds = const [],
    this.message,
    this.reachable = true,
    this.isRegisterOpen = true,
    this.registerStatus,
    this.cashRegisterData,
    this.failureReason,
  });

  const ProductSyncStatus.notRequired({
    bool reachable = true,
    bool isRegisterOpen = true,
    String? registerStatus,
    Map<String, dynamic>? cashRegisterData,
    String? failureReason,
  }) : this(
          syncRequired: false,
          reachable: reachable,
          isRegisterOpen: isRegisterOpen,
          registerStatus: registerStatus,
          cashRegisterData: cashRegisterData,
          failureReason: failureReason,
        );

  bool get hasModifierUpdates =>
      pendingModifierIds.isNotEmpty || pendingModifierSetIds.isNotEmpty;
}

/// Typed exception parsed from HTTP 409 / `PRODUCT_SYNC_REQUIRED` responses.
class ProductSyncRequiredException implements Exception {
  final String message;
  final List<int> pendingProductIds;
  final List<int> pendingModifierIds;
  final List<int> pendingModifierSetIds;
  final int pendingCount;

  ProductSyncRequiredException({
    required this.message,
    this.pendingProductIds = const [],
    this.pendingModifierIds = const [],
    this.pendingModifierSetIds = const [],
    this.pendingCount = 1,
  });

  bool get hasModifierUpdates =>
      pendingModifierIds.isNotEmpty || pendingModifierSetIds.isNotEmpty;

  static ProductSyncRequiredException? tryFromResponseMap(
    Map<String, dynamic> body, {
    String? fallbackMessage,
  }) {
    final code = body['code']?.toString() ?? body['error_code']?.toString() ?? '';
    final msg = body['message']?.toString() ?? '';
    final isSync = code == 'PRODUCT_SYNC_REQUIRED' ||
        body['sync_required'] == true ||
        msg.toLowerCase().contains('out of sync') ||
        msg.toLowerCase().contains('updated in the admin panel');
    if (!isSync) return null;

    List<int> parseIds(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .map((e) => int.tryParse('$e'))
          .whereType<int>()
          .where((id) => id > 0)
          .toList(growable: false);
    }

    final pIds = parseIds(body['pending_product_ids']);
    final mIds = parseIds(body['pending_modifier_ids']);
    final sIds = parseIds(body['pending_modifier_set_ids']);
    final total = pIds.length + mIds.length + sIds.length;
    final count = AppConstants.parseInt(
      body['pending_count'],
      total > 0 ? total : 1,
    );

    return ProductSyncRequiredException(
      message: msg.isNotEmpty
          ? msg
          : (fallbackMessage ??
              'Some products or modifiers have been updated in the Admin Panel. Please synchronize before proceeding.'),
      pendingProductIds: pIds,
      pendingModifierIds: mIds,
      pendingModifierSetIds: sIds,
      pendingCount: count,
    );
  }

  @override
  String toString() => message;
}

/// Typed result of `GET /api/products/sync-delta` matching POS Front-End.
class ProductSyncDelta {
  final bool success;
  final bool unsupported;
  final bool hasChanges;
  final String? serverTime;
  final List<ProductModel> upsertedProducts;
  final List<int> deletedProductIds;
  final List<int> syncedProductIds;
  final List<ModifierModel> upsertedModifiers;
  final List<int> deletedModifierIds;
  final List<int> syncedModifierIds;
  final List<ModifierSetModel> upsertedModifierSets;
  final List<int> deletedModifierSetIds;
  final List<int> syncedModifierSetIds;
  final List<CategoryModel> categories;
  final String? error;

  const ProductSyncDelta._({
    required this.success,
    this.unsupported = false,
    this.hasChanges = false,
    this.serverTime,
    this.upsertedProducts = const [],
    this.deletedProductIds = const [],
    this.syncedProductIds = const [],
    this.upsertedModifiers = const [],
    this.deletedModifierIds = const [],
    this.syncedModifierIds = const [],
    this.upsertedModifierSets = const [],
    this.deletedModifierSetIds = const [],
    this.syncedModifierSetIds = const [],
    this.categories = const [],
    this.error,
  });

  const ProductSyncDelta.ok({
    required bool hasChanges,
    String? serverTime,
    List<ProductModel> upsertedProducts = const [],
    List<int> deletedProductIds = const [],
    List<int> syncedProductIds = const [],
    List<ModifierModel> upsertedModifiers = const [],
    List<int> deletedModifierIds = const [],
    List<int> syncedModifierIds = const [],
    List<ModifierSetModel> upsertedModifierSets = const [],
    List<int> deletedModifierSetIds = const [],
    List<int> syncedModifierSetIds = const [],
    List<CategoryModel> categories = const [],
  }) : this._(
          success: true,
          hasChanges: hasChanges,
          serverTime: serverTime,
          upsertedProducts: upsertedProducts,
          deletedProductIds: deletedProductIds,
          syncedProductIds: syncedProductIds,
          upsertedModifiers: upsertedModifiers,
          deletedModifierIds: deletedModifierIds,
          syncedModifierIds: syncedModifierIds,
          upsertedModifierSets: upsertedModifierSets,
          deletedModifierSetIds: deletedModifierSetIds,
          syncedModifierSetIds: syncedModifierSetIds,
          categories: categories,
        );

  const ProductSyncDelta.unsupported() : this._(success: false, unsupported: true);

  const ProductSyncDelta.failed(String message)
      : this._(success: false, error: message);
}

class PosService {
  PosService._();
  static final PosService instance = PosService._();

  /// Exposed for shared service delegation and HTTP mocking in unit/widget tests.
  http.Client client = http.Client();

  static const String typeQuickSale = 'QuickSale';
  static const String typeDineIn = 'DineIn';
  static const String statusPending = 'Pending';
  static const String statusKitchenIn = 'KitchenIn';

  // ── Selected terminal ─────────────────────────────

  TerminalModel? _terminal;
  TerminalModel? get terminal => _terminal;

  Future<TerminalModel?> loadStoredTerminal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.prefTerminal);
      if (raw == null || raw.isEmpty) return _terminal = null;
      return _terminal = TerminalModel.fromJsonString(raw);
    } catch (_) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(AppConstants.prefTerminal);
      } catch (_) {}
      return _terminal = null;
    }
  }

  Future<void> selectTerminal(TerminalModel terminal) async {
    _terminal = terminal;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefTerminal, terminal.toJsonString());
    } catch (_) {}
  }

  Future<void> clearTerminal() async {
    _terminal = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConstants.prefTerminal);
    } catch (_) {}
  }

  Future<String> _resolveEffectiveBusinessId([String? explicit]) async {
    if (explicit != null && explicit.trim().isNotEmpty) {
      return explicit.trim();
    }
    try {
      final stored = await AuthService.instance.getBusinessId();
      if (stored != null && stored.isNotEmpty) return stored;
    } catch (_) {}
    final fpBiz = FloorPlanState.instance.currentBusinessId.trim();
    if (fpBiz.isNotEmpty) return fpBiz;
    return '';
  }

  Future<Map<String, String>> _buildHeaders({
    bool json = false,
    int? terminalId,
    String? businessId,
  }) async {
    final tid = terminalId ?? _terminal?.id;
    final bId = await _resolveEffectiveBusinessId(businessId);
    final auth = await AuthService.instance.authHeaders(json: json);
    return {
      ...auth,
      if (tid != null && tid > 0) 'X-Terminal-Id': '$tid',
      if (bId.isNotEmpty) 'X-Business-Id': bId,
    };
  }

  Future<Map<String, dynamic>> fetchSubTerminals() async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}${AppConstants.terminalsEndpoint}?status=Active&type=Sub',
      );
      final response = await client
          .get(uri, headers: await _buildHeaders())
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        final list = (body['terminals'] as List<dynamic>? ?? [])
            .map((t) => TerminalModel.fromJson(t as Map<String, dynamic>))
            .where((t) => t.isSub)
            .toList();
        return {'success': true, 'terminals': list};
      }
      return {
        'success': false,
        'message': body['message'] ?? 'Could not load terminals.',
        'terminals': <TerminalModel>[],
      };
    } catch (_) {
      return {
        'success': false,
        'message': 'Unable to reach the server. Check your connection.',
        'terminals': <TerminalModel>[],
      };
    }
  }

  Future<Map<String, dynamic>> checkCashRegisterStatus({int? terminalId}) async {
    try {
      final q = terminalId != null ? '?terminal_id=$terminalId' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/cash-float/status$q');
      final response = await client
          .get(uri, headers: await _buildHeaders(terminalId: terminalId))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body);
        if (body is Map<String, dynamic> && body['success'] == true) {
          return {
            ...body,
            'requestSucceeded': true,
            'isOpen': body['isOpen'] == true,
          };
        }
      }
      return {
        'requestSucceeded': false,
        'isOpen': false,
        'message': 'Unable to verify Cash Register status.',
      };
    } catch (_) {
      return {
        'requestSucceeded': false,
        'isOpen': false,
        'message': 'Unable to reach the server. Check your connection.',
      };
    }
  }

  // ── Catalogue & Sync ──────────────────────────────

  Future<CategoryFetch> fetchCategories({String? businessId}) async {
    try {
      final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
      final bizParam = effectiveBiz.isNotEmpty
          ? '&business_id=${Uri.encodeComponent(effectiveBiz)}'
          : '';
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/categories?all=true&limit=200$bizParam',
      );
      final response = await client
          .get(uri, headers: await _buildHeaders(businessId: effectiveBiz))
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) {
        return CategoryFetch.failed(
          body['message']?.toString() ?? 'Could not load categories.',
        );
      }

      return CategoryFetch.ok(
        (body['categories'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => CategoryModel.fromJson(Map<String, dynamic>.from(e)))
            .where((c) => c.isActive)
            .toList(),
      );
    } catch (_) {
      return const CategoryFetch.failed('Could not reach the server.');
    }
  }

  Future<ProductPageFetch> fetchProductPage({
    int page = 1,
    int limit = 500,
    DateTime? updatedSince,
    String? businessId,
  }) async {
    try {
      final tid = _terminal?.id;
      final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
      final since = updatedSince == null
          ? ''
          : '&updated_since=${Uri.encodeComponent(updatedSince.toUtc().toIso8601String())}';
      final termParam = (tid != null && tid > 0) ? '&terminal_id=$tid' : '';
      final bizParam = effectiveBiz.isNotEmpty
          ? '&business_id=${Uri.encodeComponent(effectiveBiz)}'
          : '';
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products'
        '?page=$page&limit=$limit&status=Active$since$termParam$bizParam',
      );
      final response = await client
          .get(
            uri,
            headers:
                await _buildHeaders(terminalId: tid, businessId: effectiveBiz),
          )
          .timeout(const Duration(seconds: 20));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) {
        return ProductPageFetch.failed(
          body['message']?.toString() ?? 'Could not load products.',
        );
      }

      final pagination = body['pagination'];
      return ProductPageFetch.ok(
        (body['products'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => ProductModel.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.isActive)
            .toList(),
        totalPages: pagination is Map
            ? (int.tryParse('${pagination['totalPages']}') ?? 1)
            : 1,
      );
    } catch (_) {
      return const ProductPageFetch.failed('Could not reach the server.');
    }
  }

  /// Fetches a single product by ID (`GET /api/products/:id`).
  Future<ProductModel?> getProduct(int id, {String? businessId}) async {
    final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
    try {
      final bizParam = effectiveBiz.isNotEmpty
          ? '?business_id=${Uri.encodeComponent(effectiveBiz)}'
          : '';
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/products/$id$bizParam');
      final response = await client
          .get(uri, headers: await _buildHeaders(businessId: effectiveBiz))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      final productMap = (body is Map && body['product'] is Map)
          ? body['product']
          : (body is Map && body['data'] is Map ? body['data'] : null);
      if (body is Map && body['success'] == true && productMap is Map) {
        return ProductModel.fromJson(Map<String, dynamic>.from(productMap));
      }
      return null;
    } catch (e) {
      debugPrint('Error fetching product $id: $e');
      return null;
    }
  }

  /// Fetch full active/non-deleted Modifier & Modifier Set bundle
  /// (`GET /api/modifiers/sync-bundle`) matching POS Front-End.
  Future<ModifierSyncBundle?> getModifierSyncBundle({
    String? businessId,
  }) async {
    final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/modifiers/sync-bundle');
      final response = await client
          .get(uri, headers: await _buildHeaders(businessId: effectiveBiz))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 404) {
        return const ModifierSyncBundle();
      }
      if (response.statusCode != 200) {
        return null;
      }
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true) return null;

      final mods = (body['modifiers'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => ModifierModel.fromJson(Map<String, dynamic>.from(m)))
          .where((m) => m.id > 0)
          .toList(growable: false);

      final sets = (body['modifier_sets'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((s) => ModifierSetModel.fromJson(Map<String, dynamic>.from(s)))
          .where((s) => s.id > 0)
          .toList(growable: false);

      return ModifierSyncBundle(
        modifiers: mods,
        modifierSets: sets,
        serverTime: body['server_time']?.toString(),
      );
    } catch (e) {
      debugPrint('getModifierSyncBundle error: $e');
      return null;
    }
  }

  /// Typed sync-status check matching POS Front-End (`ProductService.checkSyncStatus`).
  Future<ProductSyncStatus> checkSyncStatus({
    int? terminalId,
    String? businessId,
  }) async {
    final tid = terminalId ?? _terminal?.id;
    final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
    if ((tid == null || tid <= 0) && effectiveBiz.isEmpty) {
      return const ProductSyncStatus.notRequired();
    }

    try {
      final queryParams = <String>[];
      if (tid != null && tid > 0) {
        queryParams.add('terminal_id=$tid');
      }
      if (effectiveBiz.isNotEmpty) {
        queryParams.add('business_id=${Uri.encodeComponent(effectiveBiz)}');
      }
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/sync-status?${queryParams.join('&')}',
      );
      final response = await client
          .get(
            uri,
            headers:
                await _buildHeaders(terminalId: tid, businessId: effectiveBiz),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        return const ProductSyncStatus.notRequired(
          reachable: false,
          failureReason: 'server_error',
        );
      }
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true) {
        return const ProductSyncStatus.notRequired(
          reachable: false,
          failureReason: 'server_error',
        );
      }

      List<int> parseIds(dynamic raw) {
        if (raw is! List) return const [];
        return raw
            .map((e) => int.tryParse('$e'))
            .whereType<int>()
            .toList(growable: false);
      }

      final ids = parseIds(body['pending_product_ids']);
      final modIds = parseIds(body['pending_modifier_ids']);
      final setIds = parseIds(body['pending_modifier_set_ids']);
      final count = AppConstants.parseInt(
        body['pending_count'],
        ids.length + modIds.length + setIds.length,
      );
      final required = body['sync_required'] == true || count > 0;

      final cashReg =
          (body['cashRegister'] is Map ? body['cashRegister'] as Map : null) ??
              (body['cash_register'] is Map
                  ? body['cash_register'] as Map
                  : null);

      bool isRegOpen = true;
      String? regStatus;
      Map<String, dynamic>? cashRegisterData;
      if (cashReg != null) {
        cashRegisterData = Map<String, dynamic>.from(cashReg);
        isRegOpen = cashRegisterData['isOpen'] == true ||
            cashRegisterData['status']?.toString().toLowerCase() == 'open';
        regStatus = cashRegisterData['status']?.toString() ??
            (isRegOpen ? 'Open' : 'Closed');
      }

      return ProductSyncStatus(
        syncRequired: required,
        pendingCount: count,
        pendingProductIds: ids,
        pendingModifierIds: modIds,
        pendingModifierSetIds: setIds,
        message: body['message']?.toString(),
        reachable: true,
        isRegisterOpen: isRegOpen,
        registerStatus: regStatus,
        cashRegisterData: cashRegisterData,
      );
    } catch (e) {
      final isOffline = ApiErrorHelper.isOfflineException(e);
      return ProductSyncStatus.notRequired(
        reachable: false,
        failureReason: isOffline ? 'offline' : 'server_error',
      );
    }
  }

  /// Legacy map wrapper kept for compatibility.
  Future<Map<String, dynamic>> checkProductSyncStatus() async {
    final s = await checkSyncStatus();
    return {
      'sync_required': s.syncRequired,
      'pending_count': s.pendingCount,
      'pending_product_ids': s.pendingProductIds,
      'pending_modifier_ids': s.pendingModifierIds,
      'pending_modifier_set_ids': s.pendingModifierSetIds,
      if (s.message != null) 'message': s.message,
      'reachable': s.reachable,
      'isOpen': s.isRegisterOpen,
    };
  }

  /// Typed delta sync (`GET /api/products/sync-delta`) matching POS Front-End.
  Future<ProductSyncDelta> fetchSyncDelta({
    int? terminalId,
    String? businessId,
  }) async {
    final tid = terminalId ?? _terminal?.id;
    final effectiveBiz = await _resolveEffectiveBusinessId(businessId);
    if ((tid == null || tid <= 0) && effectiveBiz.isEmpty) {
      return const ProductSyncDelta.unsupported();
    }

    try {
      final queryParams = <String>[];
      if (tid != null && tid > 0) queryParams.add('terminal_id=$tid');
      if (effectiveBiz.isNotEmpty) {
        queryParams.add('business_id=${Uri.encodeComponent(effectiveBiz)}');
      }
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/sync-delta?${queryParams.join('&')}',
      );
      final response = await client
          .get(
            uri,
            headers:
                await _buildHeaders(terminalId: tid, businessId: effectiveBiz),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 404) {
        return const ProductSyncDelta.unsupported();
      }
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true) {
        return ProductSyncDelta.failed(
          (body is Map ? body['message']?.toString() : null) ??
              'Could not load product updates.',
        );
      }

      List<int> parseIds(dynamic raw) => (raw as List<dynamic>? ?? const [])
          .map((e) => int.tryParse('$e'))
          .whereType<int>()
          .toList(growable: false);

      final upserted = (body['upserted_products'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => ProductModel.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false);
      final deletedIds = parseIds(body['deleted_product_ids']);
      final syncedIds = parseIds(body['synced_product_ids']);

      final categories = (body['categories'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => CategoryModel.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false);

      final upsertedMods =
          (body['upserted_modifiers'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((m) => ModifierModel.fromJson(Map<String, dynamic>.from(m)))
              .where((m) => m.id > 0)
              .toList(growable: false);
      final deletedModIds = parseIds(body['deleted_modifier_ids']);
      final syncedModIds = parseIds(body['synced_modifier_ids']);

      final upsertedSets =
          (body['upserted_modifier_sets'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((s) =>
                  ModifierSetModel.fromJson(Map<String, dynamic>.from(s)))
              .where((s) => s.id > 0)
              .toList(growable: false);
      final deletedSetIds = parseIds(body['deleted_modifier_set_ids']);
      final syncedSetIds = parseIds(body['synced_modifier_set_ids']);

      return ProductSyncDelta.ok(
        hasChanges: body['has_changes'] == true ||
            upserted.isNotEmpty ||
            deletedIds.isNotEmpty ||
            syncedIds.isNotEmpty ||
            upsertedMods.isNotEmpty ||
            deletedModIds.isNotEmpty ||
            syncedModIds.isNotEmpty ||
            upsertedSets.isNotEmpty ||
            deletedSetIds.isNotEmpty ||
            syncedSetIds.isNotEmpty,
        serverTime: body['server_time']?.toString(),
        upsertedProducts: upserted,
        deletedProductIds: deletedIds,
        syncedProductIds: syncedIds,
        upsertedModifiers: upsertedMods,
        deletedModifierIds: deletedModIds,
        syncedModifierIds: syncedModIds,
        upsertedModifierSets: upsertedSets,
        deletedModifierSetIds: deletedSetIds,
        syncedModifierSetIds: syncedSetIds,
        categories: categories,
      );
    } catch (e) {
      final isOffline = ApiErrorHelper.isOfflineException(e);
      return ProductSyncDelta.failed(
        isOffline
            ? ApiErrorHelper.internetUnavailableMessage
            : ApiErrorHelper.somethingWentWrongMessage,
      );
    }
  }

  Future<Map<String, dynamic>> fetchProductSyncDelta() async {
    final tid = _terminal?.id;
    final effectiveBiz = await _resolveEffectiveBusinessId();
    if ((tid == null || tid <= 0) && effectiveBiz.isEmpty) {
      return {'success': false, 'unsupported': true};
    }

    try {
      final queryParams = <String>[];
      if (tid != null && tid > 0) queryParams.add('terminal_id=$tid');
      if (effectiveBiz.isNotEmpty) {
        queryParams.add('business_id=${Uri.encodeComponent(effectiveBiz)}');
      }
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/products/sync-delta?${queryParams.join('&')}',
      );
      final response = await client
          .get(
            uri,
            headers:
                await _buildHeaders(terminalId: tid, businessId: effectiveBiz),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        return {'success': false, 'unsupported': true};
      }
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic>) {
        return body;
      }
      return {'success': false, 'message': 'Unexpected sync response.'};
    } catch (_) {
      return {'success': false, 'message': 'Could not reach the server.'};
    }
  }

  /// Typed sync acknowledgement (`POST /api/products/sync-ack`) supporting
  /// product_ids, modifier_ids, modifier_set_ids, and synced_before.
  Future<bool> acknowledgeSync({
    int? terminalId,
    String? businessId,
    List<int>? productIds,
    List<int>? modifierIds,
    List<int>? modifierSetIds,
    String? syncedBefore,
  }) async {
    final tid = terminalId ?? _terminal?.id;
    if (tid == null || tid <= 0) return true;
    final effectiveBiz = await _resolveEffectiveBusinessId(businessId);

    try {
      final hasExplicit = (productIds != null && productIds.isNotEmpty) ||
          (modifierIds != null && modifierIds.isNotEmpty) ||
          (modifierSetIds != null && modifierSetIds.isNotEmpty);

      final uri = Uri.parse('${AppConstants.baseUrl}/api/products/sync-ack');
      final response = await client
          .post(
            uri,
            headers: await _buildHeaders(
              json: true,
              terminalId: tid,
              businessId: effectiveBiz,
            ),
            body: jsonEncode({
              'terminal_id': tid,
              if (effectiveBiz.isNotEmpty) 'business_id': effectiveBiz,
              if (hasExplicit) 'product_ids': productIds ?? const <int>[],
              if (hasExplicit) 'modifier_ids': modifierIds ?? const <int>[],
              if (hasExplicit)
                'modifier_set_ids': modifierSetIds ?? const <int>[],
              if (syncedBefore != null && syncedBefore.trim().isNotEmpty)
                'synced_before': syncedBefore.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final body = jsonDecode(response.body);
      return body is Map && body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> acknowledgeProductSync({
    List<int>? productIds,
    List<int>? modifierIds,
    List<int>? modifierSetIds,
    String? syncedBefore,
  }) =>
      acknowledgeSync(
        productIds: productIds,
        modifierIds: modifierIds,
        modifierSetIds: modifierSetIds,
        syncedBefore: syncedBefore,
      );

  // ── Floor plan (delegated to SQLite-backed FloorTableService) ───────────

  Future<List<FloorModel>> fetchFloors() async {
    final res = await FloorTableService.instance.getFloors(forceApi: true);
    if (res['success'] == true && res['floors'] is List) {
      return (res['floors'] as List).cast<FloorModel>();
    }
    return const [];
  }

  Future<List<TableModel>> fetchTables({int? floorId}) async {
    final res = await FloorTableService.instance.getTables(
      floorId: floorId,
      forceApi: true,
    );
    if (res['success'] == true && res['tables'] is List) {
      return (res['tables'] as List).cast<TableModel>();
    }
    return const [];
  }

  Future<bool> setTableStatus(int tableId, String status) async {
    final res = await FloorTableService.instance.updateTableStatus(tableId, status);
    return res['success'] == true;
  }

  // ── Orders ────────────────────────────────────────

  Future<ActiveTableOrder> fetchActiveOrderForTable(int tableId) async {
    try {
      final effectiveBiz = await _resolveEffectiveBusinessId();
      final bizParam = effectiveBiz.isNotEmpty
          ? '&business_id=${Uri.encodeComponent(effectiveBiz)}'
          : '';
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/orders'
        '?table_id=$tableId&status=KitchenIn&order_type=DineIn&limit=1$bizParam',
      );
      final response = await client
          .get(uri, headers: await _buildHeaders(businessId: effectiveBiz))
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) return const ActiveTableOrder.unavailable();

      final orders = body['orders'] as List<dynamic>? ?? [];
      if (orders.isEmpty) return const ActiveTableOrder.none();

      return ActiveTableOrder.found(
        Map<String, dynamic>.from(orders.first as Map),
      );
    } catch (_) {
      return const ActiveTableOrder.unavailable();
    }
  }

  Future<String> _resolveBusinessId() async {
    final bId = await _resolveEffectiveBusinessId();
    return bId.isEmpty ? '100' : bId;
  }

  /// Sends a Dine-In (`KitchenIn`) or Quick Sale (`Pending`) order to the backend,
  /// computing tax group / fallback tax / round-off identically to POS Front-End
  /// (with NO discount and NO coupon fields).
  Future<Map<String, dynamic>> placeOrder({
    required List<CartItem> items,
    required String orderType,
    required String orderStatus,
    String? businessId,
    double? taxPercentage,
    OrderPricingBreakdown? pricingBreakdown,
    int? floorId,
    String? floorName,
    int? tableId,
    String? tableName,
    String? customerName,
    String paymentMethod = 'Cash',
    int? shiftId,
  }) async {
    if (items.isEmpty) {
      return {'success': false, 'message': 'Add at least one item first.'};
    }

    final rawSubtotal = OrderPricing.round2(
      items.fold<double>(0, (sum, i) => sum + i.lineTotal),
    );

    final effectiveBreakdown = pricingBreakdown ??
        await (() async {
          final fallbackTax = taxPercentage ?? await SettingsService.instance.getLocalTax();
          final taxGroup = SettingsService.instance.getActiveTaxGroupSync();
          final ro = await SettingsService.instance.getRoundOffSettings();
          return OrderPricing.computeTotals(
            subtotal: rawSubtotal,
            taxPercentage: fallbackTax,
            taxGroup: taxGroup,
            roundOffEnabled: ro.enabled,
            roundOffType: ro.type,
            roundOffValue: ro.value,
            items: items
                .map(
                  (i) => OrderPricingItem(
                    productId: i.product.id > 0 ? i.product.id : null,
                    lineSubtotal: i.lineTotal,
                  ),
                )
                .toList(growable: false),
          );
        })();

    try {
      final resolvedBiz = businessId ?? await _resolveBusinessId();
      final activeShiftId =
          shiftId ?? await SettingsService.instance.getLastSyncedShiftId();
      final uri = Uri.parse('${AppConstants.baseUrl}/api/orders');
      final response = await client
          .post(
            uri,
            headers: await _buildHeaders(json: true, businessId: resolvedBiz),
            body: jsonEncode({
              'business_id': resolvedBiz,
              'terminal_id': _terminal?.id,
              if (activeShiftId != null && activeShiftId > 0)
                'shift_id': activeShiftId,
              'items': items.map((i) => i.toOrderItem()).toList(),
              'subtotal': effectiveBreakdown.subtotal,
              'discount_type': 'none',
              'discount_value': 0.0,
              'discount_amount': 0.0,
              'tax_percentage': effectiveBreakdown.taxPercentage,
              'tax_amount': effectiveBreakdown.taxAmount,
              if (effectiveBreakdown.taxGroupId != null &&
                  effectiveBreakdown.taxGroupId! > 0)
                'tax_group_id': effectiveBreakdown.taxGroupId,
              if (effectiveBreakdown.taxBreakdown.isNotEmpty)
                'tax_breakdown': effectiveBreakdown.taxBreakdown
                    .map((t) => t.toJson())
                    .toList(),
              'grand_total': effectiveBreakdown.grandTotal,
              'order_status': orderStatus,
              'order_type': orderType,
              'floor_id': floorId,
              'floor_name': floorName,
              'table_id': tableId,
              'table_name': tableName,
              'customer_name': customerName,
              'payment_method': paymentMethod,
            }),
          )
          .timeout(const Duration(seconds: 20));

      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final result = Map<String, dynamic>.from(decoded);
        result['statusCode'] = response.statusCode;
        return result;
      }
      return {
        'success': false,
        'statusCode': response.statusCode,
        'message': ApiErrorHelper.somethingWentWrongMessage,
      };
    } catch (e) {
      return ApiErrorHelper.fromException(e);
    }
  }
}
