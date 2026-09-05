import 'package:flutter/foundation.dart';

/// UDP Discovery Server — DISABLED for fully offline single-device SQLite mode.
///
/// All peer-discovery and multi-device network sync has been removed.
/// This stub preserves the public API so no call sites need to change.
class UdpDiscoveryServer {
  UdpDiscoveryServer._();
  static final UdpDiscoveryServer instance = UdpDiscoveryServer._();

  static const int discoveryPort = 8888;
  static const int defaultWsPort = 8080;

  bool get isRunning => false;

  String terminalName = 'Primary Counter POS';
  String terminalCode = 'POS-01';

  /// No-op in offline mode — UDP socket is never opened.
  Future<void> start({int wsPort = defaultWsPort}) async {
    debugPrint('[UdpDiscoveryServer] ℹ️ Offline mode — UDP discovery disabled.');
  }

  /// Returns an empty list; no network interfaces are scanned.
  Future<String> getLocalIp() async => '127.0.0.1';

  /// No-op in offline mode.
  Future<void> stop() async {}
}
