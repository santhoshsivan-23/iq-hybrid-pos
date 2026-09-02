import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Discovered Primary POS station info.
class DiscoveredPrimary {
  final String ip;
  final int port;
  final String name;
  final String code;

  DiscoveredPrimary({
    required this.ip,
    required this.port,
    required this.name,
    required this.code,
  });

  String get wsUrl => 'ws://$ip:$port/ws';
}

/// UDP Discovery Client on Sub Terminal.
///
/// Sends UDP broadcast queries on port 8888 to find the Primary POS on the same Wi-Fi / Hotspot.
class UdpDiscoveryClient {
  UdpDiscoveryClient._();
  static final UdpDiscoveryClient instance = UdpDiscoveryClient._();

  static const int discoveryPort = 8888;

  /// Scans the local subnet for an active POS server.
  Future<DiscoveredPrimary?> discoverPrimary({Duration timeout = const Duration(seconds: 4)}) async {
    final nodes = await discoverAllServers(timeout: timeout);
    if (nodes.isEmpty) return null;
    return nodes.first;
  }

  /// Discovers ALL currently active POS nodes on the local network and sorts them by priority/availability.
  Future<List<DiscoveredPrimary>> discoverAllServers({Duration timeout = const Duration(seconds: 4)}) async {
    RawDatagramSocket? socket;
    final List<DiscoveredPrimary> discoveredNodes = [];
    final Set<String> seenIps = {};

    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<List<DiscoveredPrimary>>();

      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket?.receive();
          if (datagram == null) return;

          try {
            final raw = utf8.decode(datagram.data).trim();
            final json = jsonDecode(raw) as Map<String, dynamic>;

            if (json['type'] == 'PRIMARY_ANNOUNCE' || json['type'] == 'PEER_ANNOUNCE') {
              final ip = json['serverIp'] as String? ?? datagram.address.address;
              final port = (json['serverPort'] as num?)?.toInt() ?? 8080;
              final name = json['terminalName'] as String? ?? 'POS Node';
              final code = json['terminalCode'] as String? ?? 'POS-NODE';

              if (!seenIps.contains('$ip:$port')) {
                seenIps.add('$ip:$port');
                discoveredNodes.add(DiscoveredPrimary(
                  ip: ip,
                  port: port,
                  name: name,
                  code: code,
                ));
                debugPrint('[UdpDiscoveryClient] 🎯 Discovered active POS node: $name ($ip:$port)');
              }
            }
          } catch (_) {}
        }
      });

      final queryBytes = utf8.encode(jsonEncode({'type': 'DISCOVER_PRIMARY'}));
      socket.send(queryBytes, InternetAddress('255.255.255.255'), discoveryPort);

      try {
        final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            if (!addr.isLoopback && addr.address.contains('.')) {
              final parts = addr.address.split('.');
              if (parts.length == 4) {
                final subnetBcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
                socket.send(queryBytes, InternetAddress(subnetBcast), discoveryPort);
              }
            }
          }
        }
      } catch (_) {}

      Timer(timeout, () {
        if (!completer.isCompleted) {
          socket?.close();
          completer.complete(discoveredNodes);
        }
      });

      return await completer.future;
    } catch (e) {
      debugPrint('[UdpDiscoveryClient] Error discovering POS nodes: $e');
      socket?.close();
      return [];
    }
  }
}
