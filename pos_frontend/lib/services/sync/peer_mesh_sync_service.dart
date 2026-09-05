import 'package:flutter/foundation.dart';

/// Peer Mesh Sync Service — DISABLED for fully offline single-device SQLite mode.
///
/// All WebSocket mesh connections, peer discovery, and remote database replication
/// have been removed. This stub preserves the full public API so that OrderService,
/// FloorTableService, TerminalService, and other callers continue to compile
/// without any changes — their broadcastEvent() calls simply become no-ops.
class PeerMeshSyncService extends ChangeNotifier {
  PeerMeshSyncService._();
  static final PeerMeshSyncService instance = PeerMeshSyncService._();

  String get deviceId => 'local-device';

  bool get isRunning => false;
  int get outboundConnectedCount => 0;
  int get totalPeerCount => 0;

  bool get isCatchupSyncing => false;
  String get catchupSyncStatus => '';
  DateTime? get lastSyncedAt => null;

  /// No-op — no network peers to start.
  Future<void> start() async {
    debugPrint('[PeerMeshSyncService] ℹ️ Offline mode — peer mesh sync disabled.');
  }

  /// No-op — no network connections to open.
  Future<void> connectToPeers() async {}

  /// No-op — no network peers to broadcast to.
  ///
  /// In offline single-device mode all real-time UI updates are delivered directly
  /// by SocketService's in-memory event bus inside the service that made the change
  /// (e.g. OrderService already calls SocketService.dispatchOrderCreated after every write).
  void broadcastEvent(String eventType, Map<String, dynamic> payload) {}

  /// No-op — no peer events arrive in offline mode.
  Future<void> ingestPeerEvent({
    required String eventType,
    String? eventId,
    String? originDeviceId,
    required Map<String, dynamic> payload,
  }) async {}

  /// Returns an empty catch-up payload — nothing to sync.
  Future<Map<String, dynamic>> buildCatchupSyncPayload({String? since}) async {
    return {};
  }

  /// No-op — no remote data to apply.
  Future<void> applyCatchupSyncData(Map<String, dynamic> data) async {}
}
