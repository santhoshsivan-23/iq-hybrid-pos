import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// UDP Discovery Server running on Primary POS.
///
/// Listens on UDP port 8888 for sub-terminal broadcasts and responds with
/// the Primary POS's local IP and WebSocket port for zero-configuration pairing.
class UdpDiscoveryServer {
  UdpDiscoveryServer._();
  static final UdpDiscoveryServer instance = UdpDiscoveryServer._();

  static const int discoveryPort = 8888;
  static const int defaultWsPort = 8080;

  RawDatagramSocket? _socket;
  bool _isRunning = false;
  bool get isRunning => _isRunning;

  String terminalName = 'Primary Counter POS';
  String terminalCode = 'POS-01';

  Future<void> start({int wsPort = defaultWsPort}) async {
    if (_isRunning) return;

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: false,
      );
      _socket!.broadcastEnabled = true;
      _isRunning = true;

      debugPrint('[UdpDiscoveryServer] 📡 UDP Discovery Server listening on port $discoveryPort');

      _socket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _socket!.receive();
          if (datagram == null) return;

          try {
            final raw = utf8.decode(datagram.data).trim();
            final json = jsonDecode(raw) as Map<String, dynamic>;

            if (json['type'] == 'DISCOVER_PRIMARY') {
              _handleDiscoveryRequest(datagram.address, datagram.port, wsPort);
            }
          } catch (e) {
            // Ignore malformed packets
          }
        }
      });
    } catch (e) {
      debugPrint('[UdpDiscoveryServer] ⚠️ Failed to bind UDP discovery port: $e');
    }
  }

  void _handleDiscoveryRequest(InternetAddress clientAddress, int clientPort, int wsPort) async {
    final localIp = await getLocalIp();
    final responsePayload = jsonEncode({
      'type': 'PRIMARY_ANNOUNCE',
      'serverIp': localIp,
      'serverPort': wsPort,
      'terminalName': terminalName,
      'terminalCode': terminalCode,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    final bytes = utf8.encode(responsePayload);
    _socket?.send(bytes, clientAddress, clientPort);
    debugPrint('[UdpDiscoveryServer] 📤 Sent announcement to ${clientAddress.address}:$clientPort (Host: $localIp:$wsPort)');
  }

  Future<String> getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback && addr.address.startsWith('192.') || addr.address.startsWith('10.') || addr.address.startsWith('172.')) {
            return addr.address;
          }
        }
      }
      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        return interfaces.first.addresses.first.address;
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  Future<void> stop() async {
    _isRunning = false;
    _socket?.close();
    _socket = null;
    debugPrint('[UdpDiscoveryServer] 🛑 UDP Discovery Server stopped');
  }
}
