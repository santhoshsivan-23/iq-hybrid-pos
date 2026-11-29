import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../data/floor_table_repository.dart';
import '../models/floor_table_model.dart';
import '../state/floor_plan_state.dart';
import '../utils/api_error_helper.dart';
import 'auth_service.dart';
import 'pos_service.dart';

class FloorTableService {
  FloorTableService._();
  static final FloorTableService instance = FloorTableService._();

  http.Client? _clientOverride;

  @visibleForTesting
  http.Client get client => _clientOverride ?? PosService.instance.client;

  @visibleForTesting
  set client(http.Client value) => _clientOverride = value;

  Future<String> _resolveBusinessId() async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<Map<String, dynamic>> getFloors({bool forceApi = false}) async {
    if (!forceApi) {
      final state = FloorPlanState.instance;
      if (state.isReady && state.floors.isNotEmpty) {
        return {'success': true, 'floors': state.floors};
      }
      final bId = await _resolveBusinessId();
      if (bId.isNotEmpty) {
        final cached = await FloorTableRepository.instance.loadCached(bId);
        if (cached.floors.isNotEmpty) {
          return {'success': true, 'floors': cached.floors};
        }
      }
    }

    try {
      final businessId = await _resolveBusinessId();
      final q = businessId.isNotEmpty
          ? '?business_id=${Uri.encodeComponent(businessId)}'
          : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors$q');
      final response = await client
          .get(uri, headers: await AuthService.instance.getAuthHeaders())
          .timeout(const Duration(seconds: 15));
      final body = ApiErrorHelper.fromHttpResponse(response);

      if (body['success'] == true) {
        final rawList = body['floors'] as List<dynamic>? ?? [];
        final floors = rawList
            .whereType<Map>()
            .map((item) => FloorModel.fromJson(Map<String, dynamic>.from(item)))
            .toList();
        return {'success': true, 'floors': floors};
      }
      return {
        ...body,
        'floors': <FloorModel>[],
      };
    } catch (e) {
      final businessId = await _resolveBusinessId();
      if (businessId.isNotEmpty) {
        final cached =
            await FloorTableRepository.instance.loadCached(businessId);
        if (cached.floors.isNotEmpty) {
          return {'success': true, 'floors': cached.floors};
        }
      }
      return ApiErrorHelper.fromException(
        e,
        extra: {'floors': <FloorModel>[]},
      );
    }
  }

  Future<Map<String, dynamic>> getTables({
    int? floorId,
    bool forceApi = false,
  }) async {
    if (!forceApi) {
      final state = FloorPlanState.instance;
      if (state.isReady && state.tables.isNotEmpty) {
        return {
          'success': true,
          'tables':
              floorId == null ? state.tables : state.tablesForFloor(floorId),
        };
      }
      final bId = await _resolveBusinessId();
      if (bId.isNotEmpty) {
        final cached = await FloorTableRepository.instance.loadCached(bId);
        if (cached.tables.isNotEmpty) {
          return {
            'success': true,
            'tables': floorId == null
                ? cached.tables
                : cached.tablesForFloor(floorId),
          };
        }
      }
    }

    try {
      final businessId = await _resolveBusinessId();
      final params = <String>[];
      if (floorId != null) params.add('floor_id=$floorId');
      if (businessId.isNotEmpty) {
        params.add('business_id=${Uri.encodeComponent(businessId)}');
      }
      final q = params.isNotEmpty ? '?${params.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables$q');
      final response = await client
          .get(uri, headers: await AuthService.instance.getAuthHeaders())
          .timeout(const Duration(seconds: 15));
      final body = ApiErrorHelper.fromHttpResponse(response);

      if (body['success'] == true) {
        final rawList = body['tables'] as List<dynamic>? ?? [];
        final tables = rawList
            .whereType<Map>()
            .map((item) => TableModel.fromJson(Map<String, dynamic>.from(item)))
            .toList();
        return {'success': true, 'tables': tables};
      }
      return {
        ...body,
        'tables': <TableModel>[],
      };
    } catch (e) {
      final businessId = await _resolveBusinessId();
      if (businessId.isNotEmpty) {
        final cached =
            await FloorTableRepository.instance.loadCached(businessId);
        if (cached.tables.isNotEmpty) {
          return {
            'success': true,
            'tables': floorId == null
                ? cached.tables
                : cached.tablesForFloor(floorId),
          };
        }
      }
      return ApiErrorHelper.fromException(
        e,
        extra: {'tables': <TableModel>[]},
      );
    }
  }

  /// Lightweight app-launch API (`GET /api/floors/statuses?business_id=...`).
  Future<Map<String, dynamic>> getFloorTableStatuses() async {
    try {
      final businessId = await _resolveBusinessId();
      final q = businessId.isNotEmpty
          ? '?business_id=${Uri.encodeComponent(businessId)}'
          : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors/statuses$q');
      final response = await client
          .get(uri, headers: await AuthService.instance.getAuthHeaders())
          .timeout(const Duration(seconds: 10));
      final body = ApiErrorHelper.fromHttpResponse(response);

      if (body['success'] != true) {
        return {
          ...body,
          'floors': <FloorModel>[],
          'tables': <TableModel>[],
        };
      }

      final rawFloors = body['floors'] as List<dynamic>? ?? const [];
      final floors = <FloorModel>[];
      final tables = <TableModel>[];

      for (final rawF in rawFloors) {
        if (rawF is! Map) continue;
        final floorMap = Map<String, dynamic>.from(rawF);
        final floor = FloorModel.fromJson(floorMap);
        floors.add(floor);

        final rawTables = floorMap['tables'] as List<dynamic>? ?? const [];
        for (final rawT in rawTables) {
          if (rawT is! Map) continue;
          final tableMap = Map<String, dynamic>.from(rawT);
          tableMap['floor_id'] ??= floor.id;
          tableMap['floor_name'] ??= floor.name;
          tables.add(TableModel.fromJson(tableMap));
        }
      }

      return {
        'success': true,
        'floors': floors,
        'tables': tables,
      };
    } catch (e) {
      return ApiErrorHelper.fromException(
        e,
        extra: {
          'floors': <FloorModel>[],
          'tables': <TableModel>[],
        },
      );
    }
  }

  Future<Map<String, dynamic>> updateTableStatus(
    int id,
    String status,
  ) async {
    try {
      final businessId = await _resolveBusinessId();
      final q = businessId.isNotEmpty
          ? '?business_id=${Uri.encodeComponent(businessId)}'
          : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id/status$q');
      final response = await client
          .put(
            uri,
            headers: await AuthService.instance.getAuthHeaders(isJson: true),
            body: jsonEncode({
              'status': status,
              if (businessId.isNotEmpty) 'business_id': businessId,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = ApiErrorHelper.fromHttpResponse(response);
      if (body['success'] == true) {
        await FloorPlanState.instance.onTableStatusChanged(
          tableId: id,
          status: status,
        );
      }
      return body;
    } catch (e) {
      return ApiErrorHelper.fromException(e);
    }
  }
}
