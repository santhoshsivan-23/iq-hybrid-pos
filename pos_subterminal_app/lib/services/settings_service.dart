import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import '../models/tax_model.dart';
import '../state/floor_plan_state.dart';
import '../utils/api_error_helper.dart';
import 'auth_service.dart';
import 'pos_service.dart';

/// Sub-Terminal settings synchronization & local SQLite storage matching
/// POS Front-End (`SettingsService`), excluding Discount/Coupon settings and
/// saving Floor/Table state to SQLite via [FloorPlanState].
class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  http.Client? _clientOverride;

  @visibleForTesting
  http.Client get client => _clientOverride ?? PosService.instance.client;

  @visibleForTesting
  set client(http.Client value) => _clientOverride = value;

  Future<String> _resolveBusinessId() async {
    try {
      return await AuthService.instance.getBusinessId() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<Map<String, String>> _headers({bool isJson = false}) async {
    return AuthService.instance.authHeaders(json: isJson);
  }

  static const String prefTaxKey = 'configured_tax_percentage';
  static const String prefSyncedTaxKey = 'synced_tax_percentage';
  static const String prefTaxesJsonKey = 'synced_taxes_json';
  static const String prefTaxGroupsJsonKey = 'synced_tax_groups_json';
  static const String prefActiveTaxGroupIdKey = 'synced_active_tax_group_id';
  static const String prefActiveTaxGroupJsonKey =
      'synced_active_tax_group_json';
  static const String prefRoundOffEnabledKey = 'configured_round_off_enabled';
  static const String prefRoundOffTypeKey = 'configured_round_off_type';
  static const String prefRoundOffValueKey = 'configured_round_off_value';
  static const String prefSyncedRoundOffEnabledKey = 'synced_round_off_enabled';
  static const String prefSyncedRoundOffTypeKey = 'synced_round_off_type';
  static const String prefSyncedRoundOffValueKey = 'synced_round_off_value';
  static const String prefGridColumnsKey = 'configured_product_grid_columns';
  static const String prefShowProductImagesKey =
      'configured_show_product_images';
  static const String prefSyncedSettingsJsonKey = 'synced_settings_json';
  static const String prefSyncedSettingsAt = 'synced_settings_at';
  static const String prefSyncedShiftIdKey = 'synced_cash_shift_id';

  static const String _sqliteTaxesKey = 'taxes_json';
  static const String _sqliteTaxGroupsKey = 'tax_groups_json';
  static const String _sqliteActiveTaxGroupIdKey = 'active_tax_group_id';
  static const String _sqliteActiveTaxGroupJsonKey = 'active_tax_group_json';

  static const String kRoundOffTypeUp = 'Round Up';
  static const String kRoundOffTypeDown = 'Round Down';

  final ValueNotifier<int> syncRevision = ValueNotifier<int>(0);
  final ValueNotifier<List<TaxItemModel>> taxesNotifier =
      ValueNotifier<List<TaxItemModel>>(const []);
  final ValueNotifier<List<TaxGroupModel>> taxGroupsNotifier =
      ValueNotifier<List<TaxGroupModel>>(const []);
  final ValueNotifier<TaxGroupModel?> activeTaxGroupNotifier =
      ValueNotifier<TaxGroupModel?>(null);

  List<TaxItemModel> _cachedTaxes = const [];
  List<TaxGroupModel> _cachedTaxGroups = const [];
  TaxGroupModel? _cachedActiveTaxGroup;
  List<TaxItemModel> get cachedTaxes => _cachedTaxes;
  List<TaxGroupModel> get cachedTaxGroups => _cachedTaxGroups;
  TaxGroupModel? get cachedActiveTaxGroup => _cachedActiveTaxGroup;

  Future<Map<String, dynamic>>? _syncInFlight;

  @visibleForTesting
  void resetSyncInFlight() {
    _syncInFlight = null;
  }

  static Database? _sqliteDb;
  static bool _sqliteUnavailable = false;

  @visibleForTesting
  static void setMockSqliteDb(Database? db) {
    _sqliteDb = db;
    _sqliteUnavailable = (db == null);
  }

  static Future<Database?> _getSqliteDb() async {
    if (_sqliteDb != null && _sqliteDb!.isOpen) return _sqliteDb;
    if (_sqliteUnavailable) return null;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      _sqliteUnavailable = true;
      return null;
    }
    try {
      if (kIsWeb) {
        _sqliteUnavailable = true;
        return null;
      }
      final dir = (await getApplicationSupportDirectory()).path;
      final dbPath = p.join(dir, 'pos_app_settings.db');
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        ffi.sqfliteFfiInit();
        final factory = ffi.databaseFactoryFfi;
        _sqliteDb = await factory.openDatabase(dbPath);
      } else {
        _sqliteDb = await openDatabase(dbPath);
      }
      await _sqliteDb?.execute('''
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
      await _ensureMultiTaxTables(_sqliteDb!);
      return _sqliteDb;
    } catch (e) {
      debugPrint('SettingsService SQLite init warning: $e');
      _sqliteUnavailable = true;
      return null;
    }
  }

  static Future<void> _ensureMultiTaxTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS taxes (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        percentage REAL NOT NULL DEFAULT 0.0,
        status TEXT NOT NULL DEFAULT 'Active'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tax_groups (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        status TEXT NOT NULL DEFAULT 'Active',
        total_percentage REAL NOT NULL DEFAULT 0.0,
        taxes_json TEXT NOT NULL DEFAULT '[]'
      )
    ''');
  }

  Future<String?> _getSqliteValue(String key) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        final rows = await db.query(
          'app_settings',
          columns: const ['value'],
          where: 'key = ?',
          whereArgs: [key],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          return rows.first['value'] as String?;
        }
      }
    } catch (e) {
      debugPrint('SettingsService SQLite read warning ($key): $e');
    }
    return null;
  }

  Future<void> _setSqliteValue(String key, String value) async {
    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await db.insert(
          'app_settings',
          {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (e) {
      debugPrint('SettingsService SQLite write warning ($key): $e');
    }
  }

  static double _round2(double v) =>
      double.parse((v + 1e-12).toStringAsFixed(2));

  /// Unified Sync Settings API (`GET /api/settings/sync?business_id=<bId>`),
  /// matching POS Front-End (`SettingsService.syncSettings`) with legacy
  /// fallback when 404 is returned.
  Future<Map<String, dynamic>> syncSettings({
    int? shiftId,
    bool includeFloorTableFallback = true,
  }) {
    final existing = _syncInFlight;
    if (existing != null) return existing;

    final future = _performSyncSettings(
      shiftId: shiftId,
      includeFloorTableFallback: includeFloorTableFallback,
    );
    _syncInFlight = future;
    future.whenComplete(() {
      if (identical(_syncInFlight, future)) {
        _syncInFlight = null;
      }
    });
    return future;
  }

  Future<Map<String, dynamic>> _performSyncSettings({
    int? shiftId,
    bool includeFloorTableFallback = true,
  }) async {
    double? tax;
    bool? roundOffEnabled;
    String? roundOffType;
    double? roundOffValue;
    bool? showProductImages;
    int? productGridColumns;
    Map<String, dynamic>? settingsObj;
    List<FloorModel>? floors;
    List<TableModel>? tables;
    List<TaxItemModel>? syncedTaxes;
    List<TaxGroupModel>? syncedTaxGroups;
    TaxGroupModel? syncedActiveTaxGroup;
    int? syncedActiveTaxGroupId;
    bool hasActiveTaxGroupField = false;
    String? syncedAtRaw;
    final errors = <String>[];
    var hasOfflineError = false;
    var useLegacyFallback = false;
    int? lastStatusCode;

    void recordFailureResponse(http.Response response) {
      lastStatusCode = response.statusCode;
      final parsed = ApiErrorHelper.fromHttpResponse(response);
      final msg = parsed['message']?.toString().trim() ?? '';
      errors.add(msg.isNotEmpty ? msg : ApiErrorHelper.somethingWentWrongMessage);
    }

    void recordException(Object error) {
      if (ApiErrorHelper.isOfflineException(error)) {
        hasOfflineError = true;
        errors.add(ApiErrorHelper.internetUnavailableMessage);
      } else {
        errors.add(ApiErrorHelper.somethingWentWrongMessage);
      }
    }

    try {
      final bId = await _resolveBusinessId();
      final q =
          bId.isNotEmpty ? '?business_id=${Uri.encodeComponent(bId)}' : '';
      final uri =
          Uri.parse('${AppConstants.baseUrl}${AppConstants.syncSettingsEndpoint}$q');
      final response = await client
          .get(uri, headers: await _headers())
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          syncedAtRaw = body['synced_at']?.toString();
          if (body['settings'] is Map) {
            settingsObj = Map<String, dynamic>.from(body['settings'] as Map);
          }

          if (body['tax_percentage'] != null) {
            tax = double.tryParse(body['tax_percentage'].toString()) ??
                AppConstants.parseDouble(body['tax_percentage'], 5.0);
          } else if (settingsObj != null &&
              settingsObj['tax_percentage'] != null) {
            tax = double.tryParse(settingsObj['tax_percentage'].toString()) ??
                5.0;
          }

          final rawRoEnabled =
              body['round_off_enabled'] ?? settingsObj?['round_off_enabled'];
          if (rawRoEnabled != null) {
            roundOffEnabled = rawRoEnabled == true ||
                rawRoEnabled == 1 ||
                rawRoEnabled == 'true' ||
                rawRoEnabled == '1';
          }
          final rawRoType =
              body['round_off_type'] ?? settingsObj?['round_off_type'];
          if (rawRoType != null) {
            roundOffType = rawRoType.toString();
          }
          final rawRoValue =
              body['round_off_value'] ?? settingsObj?['round_off_value'];
          if (rawRoValue != null) {
            roundOffValue = double.tryParse(rawRoValue.toString());
          }

          final rawShowImages =
              body['show_product_images'] ?? settingsObj?['show_product_images'];
          if (rawShowImages != null) {
            showProductImages = rawShowImages == true ||
                rawShowImages == 1 ||
                rawShowImages.toString().toLowerCase() == 'true' ||
                rawShowImages.toString() == '1';
          }

          final rawCols = body['product_grid_columns'] ??
              settingsObj?['product_grid_columns'];
          if (rawCols != null) {
            final parsedCols = int.tryParse(rawCols.toString().trim());
            if (parsedCols != null && parsedCols >= 2 && parsedCols <= 7) {
              productGridColumns = parsedCols;
            }
          }

          if (body['floors'] is List) {
            floors = (body['floors'] as List<dynamic>)
                .whereType<Map>()
                .map((item) =>
                    FloorModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }

          if (body['tables'] is List) {
            tables = (body['tables'] as List<dynamic>)
                .whereType<Map>()
                .map((item) =>
                    TableModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }

          if (body['taxes'] is List) {
            syncedTaxes = (body['taxes'] as List<dynamic>)
                .whereType<Map>()
                .map((item) =>
                    TaxItemModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }

          if (body['tax_groups'] is List) {
            syncedTaxGroups = (body['tax_groups'] as List<dynamic>)
                .whereType<Map>()
                .map((item) =>
                    TaxGroupModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }

          if (body.containsKey('active_tax_group_id') ||
              (settingsObj != null &&
                  settingsObj.containsKey('active_tax_group_id'))) {
            hasActiveTaxGroupField = true;
            final rawActiveId = body['active_tax_group_id'] ??
                settingsObj?['active_tax_group_id'];
            final parsedActiveId = int.tryParse(rawActiveId?.toString() ?? '');
            syncedActiveTaxGroupId =
                (parsedActiveId != null && parsedActiveId > 0)
                    ? parsedActiveId
                    : null;
          }

          if (body['active_tax_group'] is Map) {
            hasActiveTaxGroupField = true;
            syncedActiveTaxGroup = TaxGroupModel.fromJson(
              Map<String, dynamic>.from(body['active_tax_group'] as Map),
            );
            syncedActiveTaxGroupId ??=
                syncedActiveTaxGroup.id > 0 ? syncedActiveTaxGroup.id : null;
          }
        } else {
          final msg = body['message']?.toString().trim() ?? '';
          errors.add((msg.isNotEmpty && !ApiErrorHelper.isTechnicalErrorMessage(msg))
              ? msg
              : ApiErrorHelper.somethingWentWrongMessage);
        }
      } else if (response.statusCode == 404) {
        lastStatusCode = 404;
        useLegacyFallback = true;
      } else {
        recordFailureResponse(response);
      }
    } catch (e) {
      recordException(e);
      debugPrint('SyncSettings: unified sync fetch failed: $e');
    }

    // Legacy fallback for `/api/settings` if `/api/settings/sync` is unavailable.
    if (errors.isEmpty && (useLegacyFallback || tax == null)) {
      try {
        final bId = await _resolveBusinessId();
        final q =
            bId.isNotEmpty ? '?business_id=${Uri.encodeComponent(bId)}' : '';
        final uri = Uri.parse('${AppConstants.baseUrl}/api/settings$q');
        final response = await client
            .get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true) {
            final s = body['settings'] is Map
                ? Map<String, dynamic>.from(body['settings'] as Map)
                : <String, dynamic>{};
            settingsObj ??= s;
            final taxStr = s['tax_percentage']?.toString() ?? '5.0';
            tax = double.tryParse(taxStr) ?? 5.0;
          } else {
            final msg = body['message']?.toString().trim() ?? '';
            errors.add(msg.isNotEmpty
                ? msg
                : ApiErrorHelper.somethingWentWrongMessage);
          }
        } else {
          recordFailureResponse(response);
        }
      } catch (e) {
        recordException(e);
      }
    }

    if (includeFloorTableFallback &&
        errors.isEmpty &&
        (useLegacyFallback || floors == null)) {
      try {
        final bId = await _resolveBusinessId();
        final q =
            bId.isNotEmpty ? '?business_id=${Uri.encodeComponent(bId)}' : '';
        final uri = Uri.parse('${AppConstants.baseUrl}/api/floors$q');
        final response = await client
            .get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true) {
            final rawList = body['floors'] as List<dynamic>? ?? [];
            floors = rawList
                .whereType<Map>()
                .map((item) =>
                    FloorModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }
        }
      } catch (e) {
        recordException(e);
      }
    }

    if (includeFloorTableFallback &&
        errors.isEmpty &&
        (useLegacyFallback || tables == null)) {
      try {
        final bId = await _resolveBusinessId();
        final q =
            bId.isNotEmpty ? '?business_id=${Uri.encodeComponent(bId)}' : '';
        final uri = Uri.parse('${AppConstants.baseUrl}/api/tables$q');
        final response = await client
            .get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true) {
            final rawList = body['tables'] as List<dynamic>? ?? [];
            tables = rawList
                .whereType<Map>()
                .map((item) =>
                    TableModel.fromJson(Map<String, dynamic>.from(item)))
                .toList();
          }
        }
      } catch (e) {
        recordException(e);
      }
    }

    // Persist locally (never clearing cached values if the network call failed).
    final nowIso = (syncedAtRaw != null && DateTime.tryParse(syncedAtRaw) != null)
        ? syncedAtRaw
        : DateTime.now().toIso8601String();

    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}

    if (settingsObj != null) {
      final encodedSettings = jsonEncode(settingsObj);
      await _setSqliteValue('synced_settings_json', encodedSettings);
      try {
        await prefs?.setString(prefSyncedSettingsJsonKey, encodedSettings);
      } catch (_) {}
    }

    if (tax != null) {
      await _setSqliteValue('tax_percentage', tax.toString());
      await _setSqliteValue('synced_tax_percentage', tax.toString());
      try {
        await prefs?.setDouble(prefTaxKey, tax);
        await prefs?.setDouble(prefSyncedTaxKey, tax);
      } catch (_) {}
    }

    if (syncedTaxes != null) {
      await saveLocalTaxes(syncedTaxes);
    }

    if (syncedTaxGroups != null) {
      await saveLocalTaxGroups(syncedTaxGroups);
    }

    if (syncedActiveTaxGroup != null) {
      await saveLocalActiveTaxGroup(syncedActiveTaxGroup);
    } else if (hasActiveTaxGroupField) {
      if (syncedActiveTaxGroupId != null && syncedActiveTaxGroupId > 0) {
        final matchedGroup = getTaxGroupByIdSync(syncedActiveTaxGroupId);
        await saveLocalActiveTaxGroup(matchedGroup);
      } else {
        await saveLocalActiveTaxGroup(null);
      }
    } else if (syncedTaxGroups != null && _cachedActiveTaxGroup != null) {
      final refreshed = getTaxGroupByIdSync(_cachedActiveTaxGroup!.id);
      await saveLocalActiveTaxGroup(refreshed);
    }

    if (roundOffEnabled != null) {
      final valStr = roundOffEnabled ? 'true' : 'false';
      await _setSqliteValue('round_off_enabled', valStr);
      await _setSqliteValue('synced_round_off_enabled', valStr);
      try {
        await prefs?.setBool(prefRoundOffEnabledKey, roundOffEnabled);
        await prefs?.setBool(prefSyncedRoundOffEnabledKey, roundOffEnabled);
      } catch (_) {}
    }

    if (roundOffType != null && roundOffType.isNotEmpty) {
      await _setSqliteValue('round_off_type', roundOffType);
      await _setSqliteValue('synced_round_off_type', roundOffType);
      try {
        await prefs?.setString(prefRoundOffTypeKey, roundOffType);
        await prefs?.setString(prefSyncedRoundOffTypeKey, roundOffType);
      } catch (_) {}
    }

    if (roundOffValue != null && roundOffValue > 0) {
      final valStr = roundOffValue.toStringAsFixed(2);
      await _setSqliteValue('round_off_value', valStr);
      await _setSqliteValue('synced_round_off_value', valStr);
      try {
        await prefs?.setDouble(prefRoundOffValueKey, roundOffValue);
        await prefs?.setDouble(prefSyncedRoundOffValueKey, roundOffValue);
      } catch (_) {}
    }

    if (showProductImages != null) {
      await _setSqliteValue(
        'show_product_images',
        showProductImages ? 'true' : 'false',
      );
      try {
        await prefs?.setBool(prefShowProductImagesKey, showProductImages);
      } catch (_) {}
    }

    if (productGridColumns != null) {
      await _setSqliteValue(
        'product_grid_columns',
        productGridColumns.toString(),
      );
      try {
        await prefs?.setInt(prefGridColumnsKey, productGridColumns);
      } catch (_) {}
    }

    if (floors != null && tables != null) {
      try {
        if (FloorPlanState.instance.isReady) {
          await FloorPlanState.instance.applySyncedFloorPlan(
            floors: floors,
            tables: tables,
            syncedAt: DateTime.tryParse(nowIso) ?? DateTime.now(),
          );
        } else {
          await FloorPlanState.instance.persistSyncedFloorPlan(
            floors: floors,
            tables: tables,
            syncedAt: DateTime.tryParse(nowIso) ?? DateTime.now(),
          );
        }
      } catch (e) {
        debugPrint('SyncSettings: FloorPlanState SQLite save warning: $e');
      }
    }

    final persistedAny = tax != null ||
        syncedTaxes != null ||
        syncedTaxGroups != null ||
        hasActiveTaxGroupField ||
        syncedActiveTaxGroup != null ||
        floors != null ||
        tables != null ||
        roundOffEnabled != null ||
        roundOffType != null ||
        roundOffValue != null ||
        showProductImages != null ||
        productGridColumns != null;

    if (persistedAny) {
      await _setSqliteValue('synced_settings_at', nowIso);
      try {
        await prefs?.setString(prefSyncedSettingsAt, nowIso);
        if (shiftId != null && shiftId > 0) {
          await prefs?.setInt(prefSyncedShiftIdKey, shiftId);
        }
      } catch (_) {}
      syncRevision.value++;
    }

    final success = errors.isEmpty;
    return {
      'success': success,
      'offline': hasOfflineError,
      if (!success && lastStatusCode != null) 'statusCode': lastStatusCode,
      if (!success) 'errorType': hasOfflineError ? 'offline' : 'api_error',
      'message': success ? null : errors.toSet().join('; '),
      'tax': tax,
      'taxCount': syncedTaxes?.length ?? _cachedTaxes.length,
      'taxGroupCount': syncedTaxGroups?.length ?? _cachedTaxGroups.length,
      'activeTaxGroupId': _cachedActiveTaxGroup?.id,
      'activeTaxGroup': _cachedActiveTaxGroup,
      'floorCount': floors?.length,
      'tableCount': tables?.length,
    };
  }

  Future<double> getTaxPercentage() async {
    final sqliteVal = await _getSqliteValue('tax_percentage') ??
        await _getSqliteValue('synced_tax_percentage');
    if (sqliteVal != null) {
      final tax = double.tryParse(sqliteVal);
      if (tax != null) return tax;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final tax =
          prefs.getDouble(prefTaxKey) ?? prefs.getDouble(prefSyncedTaxKey);
      if (tax != null) return tax;
    } catch (_) {}

    return 5.0;
  }

  Future<double> getLocalTax() async {
    final sqliteVal = await _getSqliteValue('synced_tax_percentage') ??
        await _getSqliteValue('tax_percentage');
    if (sqliteVal != null) {
      final tax = double.tryParse(sqliteVal);
      if (tax != null) return tax;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getDouble(prefSyncedTaxKey) ??
          prefs.getDouble(prefTaxKey) ??
          5.0;
    } catch (_) {
      return 5.0;
    }
  }

  Future<({bool enabled, String type, double value})>
      getRoundOffSettings() async {
    final sqliteEnabled = await _getSqliteValue('round_off_enabled') ??
        await _getSqliteValue('synced_round_off_enabled');
    final sqliteType = await _getSqliteValue('round_off_type') ??
        await _getSqliteValue('synced_round_off_type');
    final sqliteValue = await _getSqliteValue('round_off_value') ??
        await _getSqliteValue('synced_round_off_value');

    bool? enabled;
    if (sqliteEnabled != null) {
      enabled = sqliteEnabled == 'true' || sqliteEnabled == '1';
    }
    String? type = sqliteType;
    double? val = sqliteValue != null ? double.tryParse(sqliteValue) : null;

    if (enabled == null || type == null || val == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        enabled ??= prefs.getBool(prefRoundOffEnabledKey) ??
            prefs.getBool(prefSyncedRoundOffEnabledKey);
        type ??= prefs.getString(prefRoundOffTypeKey) ??
            prefs.getString(prefSyncedRoundOffTypeKey);
        val ??= prefs.getDouble(prefRoundOffValueKey) ??
            prefs.getDouble(prefSyncedRoundOffValueKey);
      } catch (_) {}
    }

    return (
      enabled: enabled ?? true,
      type: (type != null && type.isNotEmpty) ? type : kRoundOffTypeUp,
      value: (val != null && val > 0) ? _round2(val) : 0.05,
    );
  }

  Future<bool> getShowProductImages() async {
    final sqliteVal = await _getSqliteValue('show_product_images');
    if (sqliteVal != null) {
      return sqliteVal == 'true' || sqliteVal == '1';
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(prefShowProductImagesKey);
      if (v != null) return v;
    } catch (_) {}
    return true;
  }

  Future<int> getProductGridColumns() async {
    final sqliteVal = await _getSqliteValue('product_grid_columns');
    if (sqliteVal != null) {
      final cols = int.tryParse(sqliteVal);
      if (cols != null && cols >= 2 && cols <= 7) return cols;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final cols = prefs.getInt(prefGridColumnsKey);
      if (cols != null && cols >= 2 && cols <= 7) return cols;
    } catch (_) {}
    return 2;
  }

  Future<void> saveLocalTaxes(List<TaxItemModel> items) async {
    final activeList = items.where((t) => t.status != 'Inactive').toList();
    _cachedTaxes = List.unmodifiable(activeList);
    taxesNotifier.value = _cachedTaxes;

    final encoded = jsonEncode(activeList.map((t) => t.toJson()).toList());
    await _setSqliteValue(_sqliteTaxesKey, encoded);

    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await _ensureMultiTaxTables(db);
        await db.transaction((txn) async {
          await txn.delete('taxes');
          for (final t in activeList) {
            if (t.id != null) {
              await txn.insert(
                'taxes',
                {
                  'id': t.id,
                  'name': t.name,
                  'percentage': t.percentage,
                  'status': t.status,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        });
      }
    } catch (e) {
      debugPrint('SettingsService saveLocalTaxes SQLite error: $e');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefTaxesJsonKey, encoded);
    } catch (_) {}
  }

  Future<void> saveLocalTaxGroups(List<TaxGroupModel> groups) async {
    final activeList = groups.where((g) => g.status != 'Inactive').toList();
    _cachedTaxGroups = List.unmodifiable(activeList);
    taxGroupsNotifier.value = _cachedTaxGroups;
    if (_cachedActiveTaxGroup != null) {
      final refreshed = getTaxGroupByIdSync(_cachedActiveTaxGroup!.id);
      if (refreshed != null && refreshed.taxes.isNotEmpty) {
        _cachedActiveTaxGroup = refreshed;
        activeTaxGroupNotifier.value = refreshed;
      } else {
        await saveLocalActiveTaxGroup(null);
      }
    }

    final encoded = jsonEncode(activeList.map((g) => g.toJson()).toList());
    await _setSqliteValue(_sqliteTaxGroupsKey, encoded);

    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await _ensureMultiTaxTables(db);
        await db.transaction((txn) async {
          await txn.delete('tax_groups');
          for (final g in activeList) {
            await txn.insert(
              'tax_groups',
              {
                'id': g.id,
                'name': g.name,
                'description': g.description,
                'status': g.status,
                'total_percentage': g.totalPercentage,
                'taxes_json':
                    jsonEncode(g.taxes.map((t) => t.toJson()).toList()),
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        });
      }
    } catch (e) {
      debugPrint('SettingsService saveLocalTaxGroups SQLite error: $e');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefTaxGroupsJsonKey, encoded);
    } catch (_) {}
  }

  Future<List<TaxItemModel>> getLocalTaxes({bool forceReload = false}) async {
    if (!forceReload && _cachedTaxes.isNotEmpty) return _cachedTaxes;

    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await _ensureMultiTaxTables(db);
        final rows = await db.query('taxes', orderBy: 'id ASC');
        if (rows.isNotEmpty) {
          final parsed = rows
              .map((r) => TaxItemModel.fromJson(Map<String, dynamic>.from(r)))
              .toList();
          _cachedTaxes = List.unmodifiable(parsed);
          taxesNotifier.value = _cachedTaxes;
          return _cachedTaxes;
        }
      }
    } catch (_) {}

    final sqliteJson = await _getSqliteValue(_sqliteTaxesKey);
    final raw = sqliteJson ??
        await (() async {
          try {
            final prefs = await SharedPreferences.getInstance();
            return prefs.getString(prefTaxesJsonKey);
          } catch (_) {
            return null;
          }
        })();

    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          final parsed = list
              .whereType<Map>()
              .map((e) => TaxItemModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          _cachedTaxes = List.unmodifiable(parsed);
          taxesNotifier.value = _cachedTaxes;
          return _cachedTaxes;
        }
      } catch (_) {}
    }

    _cachedTaxes = const [];
    taxesNotifier.value = _cachedTaxes;
    return _cachedTaxes;
  }

  Future<List<TaxGroupModel>> getLocalTaxGroups({
    bool forceReload = false,
  }) async {
    if (!forceReload && _cachedTaxGroups.isNotEmpty) return _cachedTaxGroups;

    try {
      final db = await _getSqliteDb();
      if (db != null) {
        await _ensureMultiTaxTables(db);
        final rows = await db.query('tax_groups', orderBy: 'id ASC');
        if (rows.isNotEmpty) {
          final parsed = rows.map((r) {
            final rawTaxesStr = r['taxes_json']?.toString() ?? '[]';
            dynamic decodedTaxes = const [];
            try {
              decodedTaxes = jsonDecode(rawTaxesStr);
            } catch (_) {}
            return TaxGroupModel.fromJson({
              'id': r['id'],
              'name': r['name'],
              'description': r['description'],
              'status': r['status'],
              'total_percentage': r['total_percentage'],
              'taxes': decodedTaxes,
            });
          }).toList();
          _cachedTaxGroups = List.unmodifiable(parsed);
          taxGroupsNotifier.value = _cachedTaxGroups;
          return _cachedTaxGroups;
        }
      }
    } catch (_) {}

    final sqliteJson = await _getSqliteValue(_sqliteTaxGroupsKey);
    final raw = sqliteJson ??
        await (() async {
          try {
            final prefs = await SharedPreferences.getInstance();
            return prefs.getString(prefTaxGroupsJsonKey);
          } catch (_) {
            return null;
          }
        })();

    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          final parsed = list
              .whereType<Map>()
              .map((e) => TaxGroupModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          _cachedTaxGroups = List.unmodifiable(parsed);
          taxGroupsNotifier.value = _cachedTaxGroups;
          return _cachedTaxGroups;
        }
      } catch (_) {}
    }

    _cachedTaxGroups = const [];
    taxGroupsNotifier.value = _cachedTaxGroups;
    return _cachedTaxGroups;
  }

  Future<void> ensureMultiTaxCacheLoaded() async {
    await getLocalTaxes(forceReload: true);
    await getLocalTaxGroups(forceReload: true);
    await getLocalActiveTaxGroup(forceReload: true);
  }

  TaxGroupModel? getTaxGroupByIdSync(int? taxGroupId) {
    if (taxGroupId == null || taxGroupId <= 0) return null;
    for (final g in _cachedTaxGroups) {
      if (g.id == taxGroupId) return g;
    }
    return null;
  }

  Future<void> saveLocalActiveTaxGroup(TaxGroupModel? group) async {
    final effectiveGroup =
        (group != null && group.status != 'Inactive' && group.taxes.isNotEmpty)
            ? group
            : null;
    _cachedActiveTaxGroup = effectiveGroup;
    activeTaxGroupNotifier.value = effectiveGroup;

    final idStr = effectiveGroup != null ? effectiveGroup.id.toString() : '';
    final jsonStr =
        effectiveGroup != null ? jsonEncode(effectiveGroup.toJson()) : '';
    await _setSqliteValue(_sqliteActiveTaxGroupIdKey, idStr);
    await _setSqliteValue(_sqliteActiveTaxGroupJsonKey, jsonStr);

    try {
      final prefs = await SharedPreferences.getInstance();
      if (effectiveGroup != null) {
        await prefs.setInt(prefActiveTaxGroupIdKey, effectiveGroup.id);
        await prefs.setString(prefActiveTaxGroupJsonKey, jsonStr);
      } else {
        await prefs.remove(prefActiveTaxGroupIdKey);
        await prefs.remove(prefActiveTaxGroupJsonKey);
      }
    } catch (_) {}
  }

  Future<TaxGroupModel?> getLocalActiveTaxGroup({
    bool forceReload = false,
  }) async {
    if (!forceReload && _cachedActiveTaxGroup != null) {
      return _cachedActiveTaxGroup;
    }

    final sqliteJson = await _getSqliteValue(_sqliteActiveTaxGroupJsonKey);
    String? rawJson = sqliteJson;
    if (rawJson == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        rawJson = prefs.getString(prefActiveTaxGroupJsonKey);
      } catch (_) {}
    }

    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          final parsed =
              TaxGroupModel.fromJson(Map<String, dynamic>.from(decoded));
          if (parsed.status != 'Inactive' && parsed.taxes.isNotEmpty) {
            _cachedActiveTaxGroup = parsed;
            activeTaxGroupNotifier.value = parsed;
            return _cachedActiveTaxGroup;
          }
        }
      } catch (_) {}
    }

    final sqliteId = await _getSqliteValue(_sqliteActiveTaxGroupIdKey);
    int? activeId = int.tryParse(sqliteId ?? '');
    if (activeId == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        activeId = prefs.getInt(prefActiveTaxGroupIdKey);
      } catch (_) {}
    }

    if (activeId != null && activeId > 0) {
      if (_cachedTaxGroups.isEmpty) {
        await getLocalTaxGroups(forceReload: true);
      }
      final matched = getTaxGroupByIdSync(activeId);
      if (matched != null && matched.status != 'Inactive') {
        _cachedActiveTaxGroup = matched;
        activeTaxGroupNotifier.value = matched;
        return _cachedActiveTaxGroup;
      }
    }

    _cachedActiveTaxGroup = null;
    activeTaxGroupNotifier.value = null;
    return null;
  }

  TaxGroupModel? getActiveTaxGroupSync() => _cachedActiveTaxGroup;

  Future<DateTime?> getLastSyncedSettingsAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefSyncedSettingsAt);
      if (raw != null) {
        final dt = DateTime.tryParse(raw);
        if (dt != null) return dt;
      }
    } catch (_) {}

    final sqliteVal = await _getSqliteValue('synced_settings_at');
    if (sqliteVal != null) {
      return DateTime.tryParse(sqliteVal);
    }
    return null;
  }

  Future<int?> getLastSyncedShiftId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getInt(prefSyncedShiftIdKey);
      if (id != null && id > 0) return id;
    } catch (_) {}
    return null;
  }

  /// Clears in-memory tax/settings caches on sign-out so a newly signed-in
  /// business initializes cleanly.
  Future<void> resetForTests() async {
    _syncInFlight = null;
    _cachedTaxes = const [];
    _cachedTaxGroups = const [];
    _cachedActiveTaxGroup = null;
    taxesNotifier.value = const [];
    taxGroupsNotifier.value = const [];
    activeTaxGroupNotifier.value = null;
  }
}
