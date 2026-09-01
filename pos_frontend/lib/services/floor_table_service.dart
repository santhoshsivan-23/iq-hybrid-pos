import 'package:flutter/foundation.dart';
import '../data/database_service.dart';
import '../models/floor_table_model.dart';
import '../state/floor_plan_state.dart';
import 'sync/local_sync_server.dart';
import 'sync/peer_mesh_sync_service.dart';

class FloorTableService {
  FloorTableService._();
  static final FloorTableService instance = FloorTableService._();

  // ── FLOOR OPERATIONS ──────────────────────────────

  Future<Map<String, dynamic>> getFloors({bool forceApi = false}) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query('floors', orderBy: 'id ASC');
      final floors = rows.map((r) => FloorModel.fromJson(r)).toList();

      FloorPlanState.instance.setFloors(floors);

      return {'success': true, 'floors': floors};
    } catch (e) {
      debugPrint('[FloorTableService] Error fetching floors: $e');
      return {'success': false, 'message': 'Error: $e', 'floors': <FloorModel>[]};
    }
  }

  Future<Map<String, dynamic>> addFloor(String name) async {
    try {
      final db = DatabaseService.instance.db;
      final trimmed = name.trim();

      final existing = await db.query('floors', where: 'LOWER(name) = ?', whereArgs: [trimmed.toLowerCase()]);
      if (existing.isNotEmpty) {
        return {'success': false, 'message': 'A floor with this name already exists.'};
      }

      final id = await db.insert('floors', {
        'name': trimmed,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      final floor = FloorModel(id: id, name: trimmed);
      FloorPlanState.instance.upsertFloor(floor);

      PeerMeshSyncService.instance.broadcastEvent('FLOOR_CREATED', floor.toJson());

      return {'success': true, 'message': 'Floor created successfully.', 'floor': floor};
    } catch (e) {
      return {'success': false, 'message': 'Error adding floor: $e'};
    }
  }

  Future<Map<String, dynamic>> updateFloor(int id, String name) async {
    try {
      final db = DatabaseService.instance.db;
      final trimmed = name.trim();

      await db.update(
        'floors',
        {'name': trimmed, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );

      final floor = FloorModel(id: id, name: trimmed);
      FloorPlanState.instance.upsertFloor(floor);

      PeerMeshSyncService.instance.broadcastEvent('FLOOR_UPDATED', floor.toJson());

      return {'success': true, 'message': 'Floor updated successfully.', 'floor': floor};
    } catch (e) {
      return {'success': false, 'message': 'Error updating floor: $e'};
    }
  }

  Future<Map<String, dynamic>> deleteFloor(int id) async {
    try {
      final db = DatabaseService.instance.db;
      await db.delete('floors', where: 'id = ?', whereArgs: [id]);
      FloorPlanState.instance.removeFloor(id);

      PeerMeshSyncService.instance.broadcastEvent('FLOOR_DELETED', {'id': id});

      return {'success': true, 'message': 'Floor deleted successfully.'};
    } catch (e) {
      return {'success': false, 'message': 'Error deleting floor: $e'};
    }
  }

  // ── TABLE OPERATIONS ──────────────────────────────

  Future<Map<String, dynamic>> getTables({int? floorId, bool forceApi = false}) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClause = floorId != null ? 't.floor_id = ?' : null;
      final whereArgs = floorId != null ? [floorId] : null;

      final rows = await db.rawQuery('''
        SELECT t.*, f.name AS floor_name
        FROM tables t
        LEFT JOIN floors f ON t.floor_id = f.id
        ${whereClause != null ? 'WHERE $whereClause' : ''}
        ORDER BY t.id ASC
      ''', whereArgs);

      final tables = rows.map((r) => TableModel.fromJson(r)).toList();
      FloorPlanState.instance.setTables(tables);

      return {'success': true, 'tables': tables};
    } catch (e) {
      debugPrint('[FloorTableService] Error fetching tables: $e');
      return {'success': false, 'message': 'Error: $e', 'tables': <TableModel>[]};
    }
  }

  Future<Map<String, dynamic>> addTable({
    required int floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final trimmed = tableName.trim();

      final id = await db.insert('tables', {
        'floor_id': floorId,
        'table_name': trimmed,
        'status': status,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      final floorRow = await db.query('floors', where: 'id = ?', whereArgs: [floorId]);
      final floorName = floorRow.isNotEmpty ? floorRow.first['name'] as String? : null;

      final table = TableModel(
        id: id,
        floorId: floorId,
        tableName: trimmed,
        floorName: floorName,
        status: status,
      );

      FloorPlanState.instance.upsertTable(table);
      PeerMeshSyncService.instance.broadcastEvent('TABLE_CREATED', table.toJson());

      return {'success': true, 'message': 'Table created successfully.', 'table': table};
    } catch (e) {
      return {'success': false, 'message': 'Error adding table: $e'};
    }
  }

  Future<Map<String, dynamic>> updateTable({
    required int id,
    int? floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final trimmed = tableName.trim();

      int resolvedFloorId = floorId ?? 0;
      if (resolvedFloorId == 0) {
        final existingRows = await db.query('tables', where: 'id = ?', whereArgs: [id]);
        if (existingRows.isNotEmpty) {
          resolvedFloorId = (existingRows.first['floor_id'] as int?) ?? 0;
        }
      }

      await db.update(
        'tables',
        {
          if (resolvedFloorId > 0) 'floor_id': resolvedFloorId,
          'table_name': trimmed,
          'status': status,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      final floorRow = await db.query('floors', where: 'id = ?', whereArgs: [resolvedFloorId]);
      final floorName = floorRow.isNotEmpty ? floorRow.first['name'] as String? : null;

      final table = TableModel(
        id: id,
        floorId: resolvedFloorId,
        tableName: trimmed,
        floorName: floorName,
        status: status,
      );

      FloorPlanState.instance.upsertTable(table);
      PeerMeshSyncService.instance.broadcastEvent('TABLE_UPDATED', table.toJson());

      return {'success': true, 'message': 'Table updated successfully.', 'table': table};
    } catch (e) {
      return {'success': false, 'message': 'Error updating table: $e'};
    }
  }

  Future<Map<String, dynamic>> updateTableStatus(int id, String status) async {
    try {
      final db = DatabaseService.instance.db;
      final isAvailable = status == 'Available';

      await db.update(
        'tables',
        {
          'status': status,
          if (isAvailable) 'has_active_order': 0,
          if (isAvailable) 'active_order_id': null,
          if (isAvailable) 'active_order_number': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      FloorPlanState.instance.setTableStatus(id, status);
      if (isAvailable) {
        FloorPlanState.instance.onTableReleased(tableId: id);
      }
      PeerMeshSyncService.instance.broadcastEvent('TABLE_STATUS_CHANGED', {
        'table_id': id,
        'status': status,
        if (isAvailable) 'has_active_order': 0,
        if (isAvailable) 'active_order_id': null,
        if (isAvailable) 'active_order_number': null,
      });

      return {'success': true, 'message': 'Table status updated.', 'status': status};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<Map<String, dynamic>> deleteTable(int id) async {
    try {
      final db = DatabaseService.instance.db;
      await db.delete('tables', where: 'id = ?', whereArgs: [id]);
      FloorPlanState.instance.removeTable(id);
      PeerMeshSyncService.instance.broadcastEvent('TABLE_DELETED', {'id': id});

      return {'success': true, 'message': 'Table deleted successfully.'};
    } catch (e) {
      return {'success': false, 'message': 'Error deleting table: $e'};
    }
  }
}
