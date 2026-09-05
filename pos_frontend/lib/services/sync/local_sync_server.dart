import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../state/floor_plan_state.dart';
import '../../state/product_catalog.dart';

/// Offline-mode stub for LocalSyncServer.
///
/// The WebSocket/HTTP server and IP-discovery code have been removed.
/// The class retains its full public API — all call sites (TerminalService,
/// the sync-status header, settings screen, etc.) continue to compile without
/// modification. The sync toggle and manual-sync action now only refresh local
/// SQLite caches; nothing is broadcast over a network.
///
/// Broadcast events are intentionally dropped: in single-device offline mode
/// all real-time UI updates are delivered directly through SocketService's
/// in-memory Dart stream controllers inside the service that makes each write.
class ConnectedClient {
  /// Offline stub — never populated.
  final String remoteAddress;
  String terminalCode;
  String terminalName;
  final DateTime connectedAt;

  ConnectedClient({
    required this.remoteAddress,
    this.terminalCode = 'SUB-UNKNOWN',
    this.terminalName = 'Sub Terminal',
    DateTime? connectedAt,
  }) : connectedAt = connectedAt ?? DateTime.now();
}

/// Primary POS Sync Server stub — runs in fully offline mode.
class LocalSyncServer extends ChangeNotifier {
  LocalSyncServer._() {
    _loadSyncPreference();
  }
  static final LocalSyncServer instance = LocalSyncServer._();

  static const int defaultPort = 8080;
  static const String prefSyncEnabled = 'pref_pos_sync_enabled';

  bool _isSyncEnabled = true;
  int _port = defaultPort;

  // ── Public API (unchanged) ────────────────────────────────────

  /// Always false — no HTTP/WebSocket server is bound in offline mode.
  bool get isRunning => false;

  bool get isSyncEnabled => _isSyncEnabled;
  int get port => _port;

  /// Always '127.0.0.1' — no network IP is resolved in offline mode.
  String get localIp => '127.0.0.1';

  /// Always 0 — no remote clients connect in offline mode.
  int get clientCount => 0;

  /// Always empty — no remote clients connect in offline mode.
  List<ConnectedClient> get clients => const [];

  // Broadcast stream kept for local UI subscribers (no-op source).
  final StreamController<Map<String, dynamic>> _eventStreamController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get eventStream => _eventStreamController.stream;

  /// External hook for order processing & printing (used by subterminal path).
  Future<void> Function(Map<String, dynamic> orderPayload)? onOrderReceived;

  Future<void> _loadSyncPreference() async {
    // Default to enabled; preference is irrelevant in offline single-device mode.
    notifyListeners();
  }

  /// Sync toggle — in offline mode only updates local caches.
  Future<void> setSyncEnabled(bool enabled) async {
    _isSyncEnabled = enabled;
    notifyListeners();
    if (enabled) {
      debugPrint('[LocalSyncServer] ℹ️ Offline mode — sync refresh triggered locally.');
      await performManualDataSync();
    } else {
      debugPrint('[LocalSyncServer] ⏸️ Sync OFF — standalone offline mode.');
    }
  }

  /// No-op — no HTTP/WebSocket server is started in offline mode.
  Future<void> start({int port = defaultPort}) async {
    _port = port;
    debugPrint('[LocalSyncServer] ℹ️ Offline mode — network server disabled.');
    notifyListeners();
  }

  /// No-op in offline mode — no network peers to broadcast to.
  ///
  /// All real-time UI updates are already dispatched via SocketService's
  /// in-memory event bus in the service that makes each write.
  void broadcastEvent(String eventType, Map<String, dynamic> payload) {}

  /// Refreshes all local SQLite caches (Floor Plan + Product Catalog).
  /// This is the only meaningful action performed in offline mode.
  Future<bool> performManualDataSync() async {
    try {
      debugPrint('[LocalSyncServer] 🔄 Local data refresh triggered...');
      await FloorPlanState.instance.refresh();
      await ProductCatalog.instance.refresh();
      notifyListeners();
      debugPrint('[LocalSyncServer] ✅ Local data refresh complete.');
      return true;
    } catch (e) {
      debugPrint('[LocalSyncServer] Local data refresh error: $e');
      return false;
    }
  }

  /// No-op — no server to stop in offline mode.
  Future<void> stop() async {
    notifyListeners();
    debugPrint('[LocalSyncServer] 🛑 Offline mode — stop is a no-op.');
  }
}
