import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../data/business_details_sqlite.dart';
import '../models/business_module_config.dart';
import 'auth_service.dart';

/// Centralized service for managing active POS module configuration and business profile state.
///
/// Provides reactive access through [configNotifier] and helper methods for module checks:
/// - [isDineInEnabled]
/// - [isQuickSaleEnabled] (always returns true)
/// - [isAnalyticsEnabled]
/// - [isPrintersEnabled]
/// - [isBarcodeEnabled]
/// - [isEmailConfigEnabled]
/// - [isStockManagementEnabled]
class BusinessModuleService {
  BusinessModuleService._();
  static final BusinessModuleService instance = BusinessModuleService._();

  static const Duration _networkTimeout = Duration(seconds: 12);

  /// HTTP client used for fetching module details. Swappable in unit tests.
  @visibleForTesting
  http.Client client = http.Client();

  /// Central notifier holding the current session's active module configuration.
  final ValueNotifier<BusinessModuleConfig> configNotifier =
      ValueNotifier<BusinessModuleConfig>(
    BusinessModuleConfig.defaultForBusiness(''),
  );

  /// Convenient getter for the current immutable configuration snapshot.
  BusinessModuleConfig get currentConfig => configNotifier.value;

  // ── Helper methods for module visibility ──────────────────

  /// True if Dine-In (and floor plan / dine-in orders) is enabled.
  bool isDineInEnabled() => configNotifier.value.isDineInEnabled;

  /// Quick Sale is core to the POS and CANNOT be disabled — strictly always returns true.
  bool isQuickSaleEnabled() => true;

  /// True if Analytics Dashboard is enabled.
  bool isAnalyticsEnabled() => configNotifier.value.isAnalyticsEnabled;

  /// True if Printers management is enabled.
  bool isPrintersEnabled() => configNotifier.value.isPrintersEnabled;

  /// True if Barcode Scanner is enabled.
  bool isBarcodeEnabled() => configNotifier.value.isBarcodeEnabled;

  /// True if Email Configuration is enabled.
  bool isEmailConfigEnabled() => configNotifier.value.isEmailConfigEnabled;

  /// True if Stock Management is enabled.
  bool isStockManagementEnabled() => configNotifier.value.isStockManagementEnabled;

  /// True if Smart Ordering is enabled.
  bool isSmartOrderingEnabled() => configNotifier.value.isSmartOrderingEnabled;

  // ── Login & Session Initialization Workflow ───────────────

  /// Initializes module configuration during user login or cold app start:
  ///
  /// 1. Checks whether business details already exist in the local SQLite database.
  /// 2. If available, immediately retrieves saved module configuration from SQLite
  ///    and populates [configNotifier]. An asynchronous refresh is kicked off if online.
  /// 3. If no business details are available locally, fetches the latest configuration
  ///    from the API, saves it to SQLite, and updates [configNotifier].
  /// 4. Stores the retrieved module configuration locally so that it remains accessible
  ///    throughout the session even when offline.
  Future<BusinessModuleConfig> initializeForSession(String businessId) async {
    if (businessId.isEmpty) {
      return configNotifier.value;
    }

    // Step 1 & 2: Check SQLite first
    final localConfig =
        await BusinessDetailsSqlite.instance.getBusinessDetails(businessId);

    if (localConfig != null) {
      configNotifier.value = localConfig;
      // Trigger background update if online to keep SQLite synced with latest Admin changes
      unawaited(_fetchAndSaveFromApi(businessId));
      return localConfig;
    }

    // Step 3: No local SQLite details available; fetch from API and save to SQLite
    final remoteConfig = await _fetchAndSaveFromApi(businessId);
    if (remoteConfig != null) {
      configNotifier.value = remoteConfig;
      return remoteConfig;
    }

    // Fallback default if completely offline on first launch
    final defaultConfig = BusinessModuleConfig.defaultForBusiness(businessId);
    configNotifier.value = defaultConfig;
    return defaultConfig;
  }

  /// Explicitly refreshes the module configuration from the backend and updates SQLite.
  Future<BusinessModuleConfig?> refreshFromBackend(String businessId) async {
    return await _fetchAndSaveFromApi(businessId);
  }

  /// Internal helper to query API, persist to SQLite, and update [configNotifier].
  Future<BusinessModuleConfig?> _fetchAndSaveFromApi(String businessId) async {
    try {
      final token = await AuthService.instance.getToken();
      final hasToken = token != null && token.isNotEmpty;
      if (!hasToken && businessId.isEmpty) return null;

      final queryParam = businessId.isNotEmpty ? '?business_id=${Uri.encodeComponent(businessId)}' : '';
      final uri =
          Uri.parse('${AppConstants.baseUrl}${AppConstants.accountModulesEndpoint}$queryParam');

      final headers = <String, String>{
        ...AppConstants.apiHeaders,
        if (hasToken) 'Authorization': 'Bearer $token',
        if (businessId.isNotEmpty) 'X-Business-Id': businessId,
      };

      final response = await client.get(
        uri,
        headers: headers,
      ).timeout(_networkTimeout);

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['success'] == true) {
          final businessData = body['business'] as Map<String, dynamic>? ?? {};
          final eff = body['effective_modules'] as Map<String, dynamic>? ?? {};

          // Update existing locally stored expiration date in SharedPreferences and SQLite
          final expDate = body['expiration_date']?.toString() ??
              body['business_expiration_date']?.toString() ??
              businessData['expiration_date']?.toString() ??
              businessData['business_expiration_date']?.toString();
          final daysRem = (body['license_days_remaining'] ??
              businessData['license_days_remaining']) as num?;
          final expired = body['is_license_expired'] == true ||
              businessData['is_license_expired'] == true ||
              (expDate != null && AuthService.instance.isLicenseExpired(expDate));

          if (expDate != null) {
            await AuthService.instance.updateStoredExpirationDate(
              expDate,
              daysRemaining: daysRem?.toInt(),
            );
          }

          final mergedBiz = <String, dynamic>{
            ...businessData,
            if (expDate != null) 'expiration_date': expDate,
            if (daysRem != null) 'license_days_remaining': daysRem,
            'is_license_expired': expired,
          };

          final config = BusinessModuleConfig.fromApi(
            businessData: mergedBiz,
            effectiveModules: eff,
          );

          // Persist to local SQLite
          await BusinessDetailsSqlite.instance.upsertBusinessDetails(config);

          // Update active reactive state
          configNotifier.value = config;
          return config;
        }
      }
    } catch (e) {
      debugPrint('BusinessModuleService API fetch error: $e');
    }

    // Fallback: Try /api/account endpoint
    try {
      final token = await AuthService.instance.getToken();
      if (token != null && token.isNotEmpty) {
        final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.accountEndpoint}');
        final response = await client.get(
          uri,
          headers: {
            ...AppConstants.apiHeaders,
            'Authorization': 'Bearer $token',
          },
        ).timeout(_networkTimeout);

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] == true && body['user'] != null) {
            final userMap = body['user'] as Map<String, dynamic>;
            final expDate = userMap['expiration_date']?.toString();
            final daysRem = userMap['license_days_remaining'] as num?;
            if (expDate != null) {
              await AuthService.instance.updateStoredExpirationDate(
                expDate,
                daysRemaining: daysRem?.toInt(),
              );
            }

            final config = BusinessModuleConfig.fromApi(businessData: userMap);

            await BusinessDetailsSqlite.instance.upsertBusinessDetails(config);
            configNotifier.value = config;
            return config;
          }
        }
      }
    } catch (e) {
      debugPrint('BusinessModuleService fallback account fetch error: $e');
    }

    return null;
  }

  /// Directly updates SQLite and reactive state (e.g. from local tests or settings update).
  Future<void> updateConfig(BusinessModuleConfig config) async {
    await BusinessDetailsSqlite.instance.upsertBusinessDetails(config);
    configNotifier.value = config;
  }

  /// Resets notifier back to default state (e.g. upon user logout).
  void resetToDefault() {
    configNotifier.value = BusinessModuleConfig.defaultForBusiness('');
  }

  /// Injects a mock configuration directly into [configNotifier] for widget tests.
  @visibleForTesting
  void setMockConfig(BusinessModuleConfig config) {
    configNotifier.value = config;
  }
}
