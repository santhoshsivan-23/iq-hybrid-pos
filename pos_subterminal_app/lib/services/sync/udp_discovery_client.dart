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

  /// Scans the local subnet for an active Primary POS server.
  Future<DiscoveredPrimary?> discoverPrimary({Duration timeout = const Duration(seconds: 4)}) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<DiscoveredPrimary?>();

      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket?.receive();
          if (datagram == null) return;

          try {
            final raw = utf8.decode(datagram.data).trim();
            final json = jsonDecode(raw) as Map<String, dynamic>;

            if (json['type'] == 'PRIMARY_ANNOUNCE') {
              final ip = json['serverIp'] as String? ?? datagram.address.address;
              final port = (json['serverPort'] as num?)?.toInt() ?? 8080;
              final name = json['terminalName'] as String? ?? 'Primary POS';
              final code = json['terminalCode'] as String? ?? 'POS-01';

              final result = DiscoveredPrimary(
                ip: ip,
                port: port,
                name: name,
                code: code,
              );

              debugPrint('[UdpDiscoveryClient] 🎯 Found Primary POS: $name ($ip:$port)');
              if (!completer.isCompleted) {
                completer.complete(result);
              }
            }
          } catch (e) {
            // Ignore non-matching packets
          }
        }
      });

      // Send discovery broadcast
      final queryBytes = utf8.encode(jsonEncode({'type': 'DISCOVER_PRIMARY'}));
      socket.send(queryBytes, InternetAddress('255.255.255.255'), discoveryPort);
      debugPrint('[UdpDiscoveryClient] 📡 Broadcasted DISCOVER_PRIMARY packet on port $discoveryPort');

      // Also try directed subnet broadcast if available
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

      // Timeout handler
      Future.delayed(timeout, () {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      });

      final result = await completer.future;
      socket.close();
      return result;
    } catch (e) {
      debugPrint('[UdpDiscoveryClient] Discovery error: $e');
      socket?.close();
      return null;
    }
  }
}
