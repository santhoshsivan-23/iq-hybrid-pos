import '../models/floor_table_model.dart';

// ══════════════════════════════════════════════════════
//  FLOOR / TABLE CACHE
//
//  The local half of the floor plan: what this device already knows about
//  floors and tables, held so that opening Dine-In costs nothing after the
//  first load.
//
//      Floor/Table API ──▶ FloorTableRepository ──▶ FloorTableCache (SQLite)
//                                                          │
//                                                          ▼
//                                                  FloorPlanState (in-memory)
//                                                          │
//                                                    Dine-In Screen
//
//  Everything here is keyed by business_id. One till can be used by two
//  different restaurants, and a floor plan must never leak between them —
//  so every row carries the business it belongs to, every read is filtered
//  by it, and signing in as a different business drops the previous one's
//  rows before syncing the new one.
//
//  An interface rather than a class because the storage underneath is not
//  the same everywhere: Windows/Linux/macOS use sqflite_common_ffi, mobile
//  uses sqflite, and web uses the in-memory fallback below. Everything above
//  this line is written once against the interface.
// ══════════════════════════════════════════════════════

/// A floor plan read back out of local storage, for one business.
class CachedFloorPlan {
  final List<FloorModel> floors;
  final List<TableModel> tables;

  /// When the server was last successfully read, or null if it never has been.
  final DateTime? syncedAt;

  const CachedFloorPlan({
    this.floors = const [],
    this.tables = const [],
    this.syncedAt,
  });

  const CachedFloorPlan.empty() : this();

  /// Whether there is anything here worth showing.
  bool get isEmpty => floors.isEmpty && tables.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// Tables filtered to a particular floor.
  List<TableModel> tablesForFloor(int floorId) =>
      tables.where((t) => t.floorId == floorId).toList();

  /// A quick lookup map from table id → table.
  Map<int, TableModel> get tableById =>
      {for (final t in tables) t.id: t};
}

abstract class FloorTableCache {
  /// Prepares the store. Safe to call repeatedly; only the first does work.
  ///
  /// Never throws. A cache that cannot be opened leaves [isPersistent] false
  /// and the Dine-In screen running against the server alone.
  Future<void> open();

  /// Whether what is written here will still be here after a restart.
  bool get isPersistent;

  /// Everything stored for one business, in one read.
  Future<CachedFloorPlan> read(String businessId);

  /// Drops every business's rows except this one.
  ///
  /// Called before a read on login, so a till that changed hands no longer
  /// holds the previous restaurant's floor plan.
  Future<void> retainOnly(String businessId);

  /// Replaces one business's stored floor plan wholesale — the full-refresh
  /// path. A replace rather than a merge so a deleted table actually leaves.
  Future<void> replaceFloorPlan({
    required String businessId,
    required List<FloorModel> floors,
    required List<TableModel> tables,
    required DateTime syncedAt,
  });

  /// Updates only the status fields of a single table.
  ///
  /// Used after order placement and payment to reflect the new state
  /// immediately without re-downloading the full table list.
  Future<void> updateTableStatus({
    required String businessId,
    required int tableId,
    required String status,
    required bool hasActiveOrder,
    int? activeOrderId,
    String? activeOrderNumber,
  });

  /// Writes the given floors (upsert), leaving tables and other floors alone.
  Future<void> upsertFloors(String businessId, List<FloorModel> floors);

  /// Drops a floor by id.
  Future<void> removeFloor(String businessId, int floorId);

  /// Writes the given tables (upsert), leaving other tables alone.
  Future<void> upsertTables(String businessId, List<TableModel> tables);

  /// Drops a table by id.
  Future<void> removeTable(String businessId, int tableId);

  /// Empties the store, for every business.
  Future<void> clear();
}

// ══════════════════════════════════════════════════════
//  IN-MEMORY FALLBACK
//
//  Used on web (no SQLite) and as the fallback after a failed open().
//  Keeps the floor plan alive for the session; cannot survive a restart.
// ══════════════════════════════════════════════════════

class InMemoryFloorTableCache implements FloorTableCache {
  final Map<String, CachedFloorPlan> _byBusiness = {};

  @override
  bool get isPersistent => false;

  @override
  Future<void> open() async {}

  @override
  Future<CachedFloorPlan> read(String businessId) async =>
      _byBusiness[businessId] ?? const CachedFloorPlan.empty();

  @override
  Future<void> retainOnly(String businessId) async {
    _byBusiness.removeWhere((key, _) => key != businessId);
  }

  @override
  Future<void> replaceFloorPlan({
    required String businessId,
    required List<FloorModel> floors,
    required List<TableModel> tables,
    required DateTime syncedAt,
  }) async {
    _byBusiness[businessId] = CachedFloorPlan(
      floors: List.unmodifiable(floors),
      tables: List.unmodifiable(tables),
      syncedAt: syncedAt,
    );
  }

  @override
  Future<void> updateTableStatus({
    required String businessId,
    required int tableId,
    required String status,
    required bool hasActiveOrder,
    int? activeOrderId,
    String? activeOrderNumber,
  }) async {
    final current = await read(businessId);
    final updated = current.tables.map((t) {
      if (t.id != tableId) return t;
      return TableModel(
        id: t.id,
        floorId: t.floorId,
        floorName: t.floorName,
        tableName: t.tableName,
        status: status,
        hasActiveOrder: hasActiveOrder,
        activeOrderId: hasActiveOrder ? (activeOrderId ?? t.activeOrderId) : null,
        activeOrderNumber: hasActiveOrder ? (activeOrderNumber ?? t.activeOrderNumber) : null,
        qrUrl: t.qrUrl,
        qrDataUrl: t.qrDataUrl,
        createdAt: t.createdAt,
      );
    }).toList();
    _byBusiness[businessId] = CachedFloorPlan(
      floors: current.floors,
      tables: List.unmodifiable(updated),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> upsertFloors(String businessId, List<FloorModel> floors) async {
    final current = await read(businessId);
    final byId = {for (final f in current.floors) f.id: f};
    for (final f in floors) {
      byId[f.id] = f;
    }
    _byBusiness[businessId] = CachedFloorPlan(
      floors: List.unmodifiable(byId.values),
      tables: current.tables,
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> removeFloor(String businessId, int floorId) async {
    final current = await read(businessId);
    _byBusiness[businessId] = CachedFloorPlan(
      floors: List.unmodifiable(current.floors.where((f) => f.id != floorId)),
      tables: List.unmodifiable(current.tables.where((t) => t.floorId != floorId)),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> upsertTables(String businessId, List<TableModel> tables) async {
    final current = await read(businessId);
    final byId = {for (final t in current.tables) t.id: t};
    for (final t in tables) {
      byId[t.id] = t;
    }
    _byBusiness[businessId] = CachedFloorPlan(
      floors: current.floors,
      tables: List.unmodifiable(byId.values),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> removeTable(String businessId, int tableId) async {
    final current = await read(businessId);
    _byBusiness[businessId] = CachedFloorPlan(
      floors: current.floors,
      tables: List.unmodifiable(current.tables.where((t) => t.id != tableId)),
      syncedAt: current.syncedAt,
    );
  }

  @override
  Future<void> clear() async => _byBusiness.clear();
}
