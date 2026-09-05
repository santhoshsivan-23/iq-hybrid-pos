import 'package:flutter/foundation.dart';

/// Peer Network Sync Service — DISABLED for fully offline single-device SQLite mode.
///
/// All IP scanning, UDP discovery, HTTP probing, and remote database replication
/// have been removed. This stub preserves the public API so no call sites need to change.
class PeerSyncService extends ChangeNotifier {
  PeerSyncService._();
  static final PeerSyncService instance = PeerSyncService._();

  bool get isSyncing => false;
  String get currentStatus => 'Offline — Local SQLite Only';
  String? get lastSyncedPeerIp => null;
  DateTime? get lastSyncedAt => null;

  /// No-op in offline mode.
  Future<void> init() async {}

  /// Returns empty list — no network scanning is performed.
  Future<List<String>> discoverPeerIps({
    Duration timeout = const Duration(milliseconds: 2200),
  }) async {
    debugPrint('[PeerSyncService] ℹ️ Offline mode — peer discovery disabled.');
    return [];
  }

  /// Returns a failure immediately — no network peers exist in offline mode.
  Future<Map<String, dynamic>> probeAndSyncFromNetwork({
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    onProgress?.call('Offline mode — login uses local database only.');
    return {
      'success': false,
      'code': 'OFFLINE_MODE',
      'message': 'This device operates in fully offline mode. No network peers are available.',
    };
  }

  /// No-op — no remote sync is performed.
  Future<Map<String, dynamic>> manualSync({
    String? explicitPeerIp,
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    return {
      'success': false,
      'code': 'OFFLINE_MODE',
      'message': 'Offline mode: manual network sync is not available.',
    };
  }

  /// Returns empty list — no network scanning is performed.
  Future<List<String>> getLocalIpAddresses() async => [];

  /// Returns empty list — no subnet scanning is performed.
  Future<List<String>> getSubnetBroadcastAddresses() async => [];
}
