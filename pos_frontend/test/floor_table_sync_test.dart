import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/data/floor_table_cache.dart';
import 'package:flutter_frontend/data/floor_table_repository.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

class _MockSyncFloorTableRepository extends FloorTableRepository {
  _MockSyncFloorTableRepository() : super.forTesting();

  List<FloorModel> mockFloors = [];
  List<TableModel> mockTables = [];

  @override
  Future<CachedFloorPlan> loadCached(String businessId) async {
    return CachedFloorPlan(
      floors: mockFloors,
      tables: mockTables,
      syncedAt: DateTime.now(),
    );
  }

  @override
  Future<FloorPlanSyncResult> syncAll({required String businessId}) async {
    return FloorPlanSyncResult.success(
      floors: mockFloors,
      tables: mockTables,
      syncedAt: DateTime.now(),
    );
  }
}

void main() {
  group('Floor and Table Bidirectional Sync Suite', () {
    test('1. FloorModel.fromJson parses numeric and string doc IDs with fallback hash', () {
      // Numeric ID
      final f1 = FloorModel.fromJson({
        'id': 101,
        'name': 'Ground Floor',
        'table_count': 5,
      });
      expect(f1.id, 101);
      expect(f1.name, 'Ground Floor');
      expect(f1.tableCount, 5);

      // Alphanumeric Firestore doc ID
      final f2 = FloorModel.fromJson({
        'doc_id': 'fl_patio_xyz',
        'name': 'Patio',
      });
      expect(f2.id, greaterThan(0));
      expect(f2.docId, 'fl_patio_xyz');
      expect(f2.name, 'Patio');

      // String numeric ID
      final f3 = FloorModel.fromJson({
        'id': '202',
        'floor_name': 'Rooftop',
      });
      expect(f3.id, 202);
      expect(f3.name, 'Rooftop');
    });

    test('2. TableModel.fromJson resolves table_number from Admin Panel and maps to tableName', () {
      // Created in Admin Panel (uses table_number)
      final t1 = TableModel.fromJson({
        'id': 501,
        'floor_id': 101,
        'table_number': 'T-01',
        'status': 'Available',
      });
      expect(t1.id, 501);
      expect(t1.floorId, 101);
      expect(t1.tableName, 'T-01');

      // Created in POS frontend (uses table_name)
      final t2 = TableModel.fromJson({
        'id': 502,
        'floor_id': 101,
        'table_name': 'Table 2',
        'status': 'Reserved',
      });
      expect(t2.id, 502);
      expect(t2.tableName, 'Table 2');
    });

    test('3. TableModel.toJson writes both table_name and table_number for Admin Panel compatibility', () {
      final table = TableModel(
        id: 700,
        floorId: 101,
        tableName: 'Corner Table 7',
        status: 'Available',
      );

      final json = table.toJson();
      expect(json['table_name'], 'Corner Table 7');
      expect(json['table_number'], 'Corner Table 7');
      expect(json['floor_id'], 101);
    });

    test('4. Tables created in Admin Panel with string floor doc IDs resolve accurately to FloorModel', () {
      final floorDocId = 'fl_terrace_abc';
      final floorDoc = {
        'doc_id': floorDocId,
        'name': 'Terrace Lounge',
      };
      final floor = FloorModel.fromJson(floorDoc);

      final tableDoc = {
        'doc_id': 'tbl_999',
        'floor_id': floorDocId,
        'floor_name': 'Terrace Lounge',
        'table_number': 'VIP-1',
        'status': 'Available',
      };
      final table = TableModel.fromJson(tableDoc);

      // Both hashed from the same floor doc ID string
      expect(table.floorId, equals(floor.id));
      expect(table.tableName, 'VIP-1');
      expect(table.docId, 'tbl_999');
      expect(table.floorDocId, floorDocId);
    });

    test('5. FloorPlanState.refresh() synchronizes fresh data and updates in-memory indexes', () async {
      final mockRepo = _MockSyncFloorTableRepository();
      final state = FloorPlanState.instance;
      await state.resetForTests();
      state.repository = mockRepo;
      state.resolveBusinessId = () async => '100';

      // Initially empty
      await state.ensureLoaded();
      expect(state.floors, isEmpty);
      expect(state.tables, isEmpty);

      // Simulate a floor and table added in backend / Admin Panel
      final floor = FloorModel(id: 10, name: 'Main Dining', tableCount: 1);
      final table = TableModel(id: 101, floorId: 10, tableName: 'Table 101', status: 'Available');
      mockRepo.mockFloors = [floor];
      mockRepo.mockTables = [table];

      // Tap refresh
      final ok = await state.refresh();
      expect(ok, isTrue);

      // Verified updated state
      expect(state.floors.length, 1);
      expect(state.floors.first.name, 'Main Dining');
      expect(state.tables.length, 1);
      expect(state.tables.first.tableName, 'Table 101');

      // Table lookup by floor
      final floorTables = state.tablesForFloor(10);
      expect(floorTables.length, 1);
      expect(floorTables.first.id, 101);
    });
  });
}
