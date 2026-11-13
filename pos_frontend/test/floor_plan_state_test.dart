import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_frontend/data/floor_table_cache.dart';
import 'package:flutter_frontend/data/floor_table_repository.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

// ══════════════════════════════════════════════════════
//  FloorPlanState Tests
//
//  Tests the shared in-memory state singleton in isolation: loading from cache,
//  local mutations, socket event handling, and session lifecycle.
//
//  Uses fakes to avoid hitting SQLite or the network.
// ══════════════════════════════════════════════════════

// ── Fakes ─────────────────────────────────────────────

class _FakeCache extends InMemoryFloorTableCache {
  @override
  bool get isPersistent => true; // pretend it is SQLite for tests
}

class _FakeRepository extends FloorTableRepository {
  _FakeRepository() : super.forTesting();

  final _FakeCache _cache = _FakeCache();

  List<FloorModel> floors = [];
  List<TableModel> tables = [];
  bool failSync = false;

  @override
  Future<CachedFloorPlan> loadCached(String businessId) async {
    if (floors.isEmpty && tables.isEmpty) return const CachedFloorPlan.empty();
    return CachedFloorPlan(floors: floors, tables: tables, syncedAt: DateTime.now());
  }

  @override
  Future<FloorPlanSyncResult> syncAll({required String businessId}) async {
    if (failSync) return const FloorPlanSyncResult.failure('Fake network error');
    return FloorPlanSyncResult.success(
      floors: floors,
      tables: tables,
      syncedAt: DateTime.now(),
    );
  }

  @override
  Future<void> updateTableLocally({
    required String businessId,
    required int tableId,
    required String status,
    required bool hasActiveOrder,
    int? activeOrderId,
    String? activeOrderNumber,
  }) async {
    await _cache.updateTableStatus(
      businessId: businessId,
      tableId: tableId,
      status: status,
      hasActiveOrder: hasActiveOrder,
      activeOrderId: activeOrderId,
      activeOrderNumber: activeOrderNumber,
    );
  }

  @override
  Future<void> upsertFloorsLocally(String businessId, List<FloorModel> floors) async {}

  @override
  Future<void> removeFloorLocally(String businessId, int floorId) async {}

  @override
  Future<void> upsertTablesLocally(String businessId, List<TableModel> tables) async {}

  @override
  Future<void> removeTableLocally(String businessId, int tableId) async {}

  @override
  Future<void> clearAll() async {}
}

// ── Test models ──────────────────────────────────────

FloorModel _floor(int id, String name) => FloorModel(id: id, name: name);

TableModel _table(int id, int floorId, {String status = 'Available', bool hasActiveOrder = false, int? orderId, String? orderNumber}) =>
    TableModel(
      id: id,
      floorId: floorId,
      floorName: 'Floor $floorId',
      tableName: 'Table $id',
      status: status,
      hasActiveOrder: hasActiveOrder,
      activeOrderId: orderId,
      activeOrderNumber: orderNumber,
    );

// ── Test helpers ─────────────────────────────────────

FloorPlanState _buildState({
  List<FloorModel>? floors,
  List<TableModel>? tables,
  bool failSync = false,
  String businessId = 'biz-test',
}) {
  final repo = _FakeRepository();
  repo.floors = floors ?? [];
  repo.tables = tables ?? [];
  repo.failSync = failSync;

  final state = FloorPlanState.instance;
  state.repository = repo;
  state.resolveBusinessId = () async => businessId;
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await FloorPlanState.instance.resetForTests();
  });

  // ── ensureLoaded ────────────────────────────────────

  group('ensureLoaded', () {
    test('populates floors and tables from cache when not empty', () async {
      final state = _buildState(
        floors: [_floor(1, 'Ground'), _floor(2, 'Rooftop')],
        tables: [_table(1, 1), _table(2, 1), _table(3, 2)],
      );

      await state.ensureLoaded();

      expect(state.floors.length, 2);
      expect(state.tables.length, 3);
      expect(state.isReady, isTrue);
    });

    test('is a no-op when already ready', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();
      final beforeFloors = state.floors;

      // Second call must not alter the result.
      await state.ensureLoaded();
      expect(state.floors, same(beforeFloors));
    });

    test('marks ready even when sync fails (shows empty instead of spinner)', () async {
      final state = _buildState(failSync: true);
      await state.ensureLoaded();
      expect(state.isReady, isTrue);
      expect(state.lastError, isNotNull);
    });
  });

  // ── tablesForFloor / tableById ───────────────────────

  group('in-memory indexes', () {
    test('tablesForFloor returns only tables on that floor', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main'), _floor(2, 'Roof')],
        tables: [_table(1, 1), _table(2, 1), _table(3, 2)],
      );
      await state.ensureLoaded();

      expect(state.tablesForFloor(1).length, 2);
      expect(state.tablesForFloor(2).length, 1);
      expect(state.tablesForFloor(99), isEmpty);
    });

    test('tableById returns the right table or null', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(5, 1)],
      );
      await state.ensureLoaded();

      expect(state.tableById(5)?.id, 5);
      expect(state.tableById(999), isNull);
    });
  });

  // ── onTableOrderPlaced ────────────────────────────────

  group('onTableOrderPlaced', () {
    test('marks table Reserved with active order details', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1, status: 'Available')],
      );
      await state.ensureLoaded();

      await state.onTableOrderPlaced(
        tableId: 1,
        orderId: 42,
        orderNumber: 'ORD-042',
      );

      final t = state.tableById(1)!;
      expect(t.status, 'Reserved');
      expect(t.hasActiveOrder, isTrue);
      expect(t.activeOrderId, 42);
      expect(t.activeOrderNumber, 'ORD-042');
    });

    test('notifies listeners', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();

      var notified = false;
      state.addListener(() => notified = true);

      await state.onTableOrderPlaced(
        tableId: 1,
        orderId: 1,
        orderNumber: 'ORD-1',
      );

      expect(notified, isTrue);
      state.removeListener(() => notified = true);
    });
  });

  // ── onTableReleased ───────────────────────────────────

  group('onTableReleased', () {
    test('marks table Available and clears active order', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [
          _table(1, 1, status: 'Reserved', hasActiveOrder: true, orderId: 7, orderNumber: 'ORD-7'),
        ],
      );
      await state.ensureLoaded();

      await state.onTableReleased(tableId: 1);

      final t = state.tableById(1)!;
      expect(t.status, 'Available');
      expect(t.hasActiveOrder, isFalse);
      expect(t.activeOrderId, isNull);
      expect(t.activeOrderNumber, isNull);
    });
  });

  // ── onTableStatusChanged ────────────────────────────────

  group('onTableStatusChanged', () {
    test('changes status and notifies', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1, status: 'Available')],
      );
      await state.ensureLoaded();

      await state.onTableStatusChanged(tableId: 1, status: 'Reserved');

      expect(state.tableById(1)!.status, 'Reserved');
    });
  });

  // ── handleLiveTableUpdate ─────────────────────────────

  group('handleLiveTableUpdate', () {
    test('updates status from socket payload', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1, status: 'Available')],
      );
      await state.ensureLoaded();

      await state.handleLiveTableUpdate({
        'table_id': 1,
        'status': 'Reserved',
        'has_active_order': true,
        'active_order_id': 99,
        'active_order_number': 'ORD-99',
      });

      final t = state.tableById(1)!;
      expect(t.status, 'Reserved');
      expect(t.activeOrderId, 99);
    });

    test('does nothing when table_id is not in state', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();

      // Should not throw even for unknown table.
      await expectLater(
        state.handleLiveTableUpdate({'table_id': 999, 'status': 'Reserved'}),
        completes,
      );
    });
  });

  // ── endSession ────────────────────────────────────────

  group('endSession', () {
    test('resets all state and status back to idle', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();
      expect(state.floors.isNotEmpty, isTrue);

      state.endSession();

      expect(state.floors, isEmpty);
      expect(state.tables, isEmpty);
      expect(state.status, FloorPlanStatus.idle);
      expect(state.lastError, isNull);
    });

    test('ensureLoaded re-populates after endSession', () async {
      final state = _buildState(
        floors: [_floor(1, 'Main')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();
      state.endSession();

      // Re-set repository because resetForTests cleared it.
      await state.ensureLoaded();
      expect(state.isReady, isTrue);
    });
  });

  // ── refresh ───────────────────────────────────────────

  group('refresh', () {
    test('replaces state with fresh data on success', () async {
      final state = _buildState(
        floors: [_floor(1, 'Old')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();
      expect(state.floors.first.name, 'Old');

      // Swap in different data.
      (state.repository as _FakeRepository).floors = [_floor(2, 'New')];
      (state.repository as _FakeRepository).tables = [];

      final ok = await state.refresh();
      expect(ok, isTrue);
      expect(state.floors.first.name, 'New');
    });

    test('returns false and preserves existing state on network error', () async {
      final state = _buildState(
        floors: [_floor(1, 'Keep Me')],
        tables: [_table(1, 1)],
      );
      await state.ensureLoaded();

      (state.repository as _FakeRepository).failSync = true;
      final ok = await state.refresh();
      expect(ok, isFalse);
      // Existing floors must still be there.
      expect(state.floors.any((f) => f.name == 'Keep Me'), isTrue);
    });
  });
}
