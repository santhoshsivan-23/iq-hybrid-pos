import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import 'settings_service.dart';

class FloorTableService {
  FloorTableService._();
  static final FloorTableService instance = FloorTableService._();

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  // ── FLOOR APIs ────────────────────────────────────

  /// Get list of floors (loads from SQLite local storage first when forceApi is false)
  Future<Map<String, dynamic>> getFloors({bool forceApi = false}) async {
    if (!forceApi) {
      final cachedFloors = await SettingsService.instance.getFloorsFromSqlite();
      if (cachedFloors.isNotEmpty) {
        return {
          'success': true,
          'floors': cachedFloors,
        };
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['floors'] as List<dynamic>? ?? [];
        final floors = rawList
            .map((item) => FloorModel.fromJson(item as Map<String, dynamic>))
            .toList();

        // Cache in SQLite
        await SettingsService.instance.saveFloorsToSqlite(floors);

        return {
          'success': true,
          'floors': floors,
        };
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load floors',
          'floors': <FloorModel>[],
        };
      }
    } catch (e) {
      final fallbackFloors = await SettingsService.instance.getFloorsFromSqlite();
      if (fallbackFloors.isNotEmpty) {
        return {
          'success': true,
          'floors': fallbackFloors,
        };
      }
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'floors': <FloorModel>[],
      };
    }
  }

  /// Add new floor
  Future<Map<String, dynamic>> addFloor(String name) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'name': name}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true && body['floor'] != null) {
        final newFloor = FloorModel.fromJson(body['floor'] as Map<String, dynamic>);
        await SettingsService.instance.insertFloorInSqlite(newFloor);
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update floor name
  Future<Map<String, dynamic>> updateFloor(int id, String name) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors/$id');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'name': name}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        await SettingsService.instance.updateFloorInSqlite(id, name);
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Delete floor
  Future<Map<String, dynamic>> deleteFloor(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors/$id');
      final response = await client.delete(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        await SettingsService.instance.deleteFloorFromSqlite(id);
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  // ── TABLE APIs ────────────────────────────────────

  /// Get list of tables (filter by floorId optional)
  Future<Map<String, dynamic>> getTables({int? floorId}) async {
    try {
      final q = floorId != null ? '?floor_id=$floorId' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables$q');
      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['tables'] as List<dynamic>? ?? [];
        final tables = rawList
            .map((item) => TableModel.fromJson(item as Map<String, dynamic>))
            .toList();
        return {
          'success': true,
          'tables': tables,
        };
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load tables',
          'tables': <TableModel>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'tables': <TableModel>[],
      };
    }
  }

  /// Add new table under floor
  Future<Map<String, dynamic>> addTable({
    required int floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables');
      final response = await http
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'floor_id': floorId,
              'table_name': tableName,
              'status': status,
            }),
          )
          .timeout(const Duration(seconds: 15));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update table details
  Future<Map<String, dynamic>> updateTable({
    required int id,
    int? floorId,
    required String tableName,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id');
      final response = await http
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'floor_id': floorId,
              'table_name': tableName,
            }),
          )
          .timeout(const Duration(seconds: 15));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update table status ('Available' | 'Reserved')
  Future<Map<String, dynamic>> updateTableStatus(int id, String status) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id/status');
      final response = await http
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'status': status}),
          )
          .timeout(const Duration(seconds: 15));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Delete table
  Future<Map<String, dynamic>> deleteTable(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id');
      final response = await http.delete(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }
}
