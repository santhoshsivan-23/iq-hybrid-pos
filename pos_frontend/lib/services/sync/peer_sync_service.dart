import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/database_service.dart';
import '../../state/floor_plan_state.dart';
import '../../state/product_catalog.dart';
import '../firestore_license_service.dart';

/// Network Peer Discovery and SQLite Data Synchronization Service.
///
/// Automatically discovers other POS terminals on the local network (Wi-Fi / LAN),
/// validates account credentials across peers, and replicates the entire SQLite
/// database without data loss or duplication.
class PeerSyncService extends ChangeNotifier {
  PeerSyncService._();
  static final PeerSyncService instance = PeerSyncService._();

  static const int defaultDiscoveryPort = 8888;
  static const int defaultHttpPort = 8080;
  static const String prefLastSyncedPeerIp = 'pref_last_synced_peer_ip';
  static const String prefLastSyncedAt = 'pref_last_synced_at';

  bool _isSyncing = false;
  String _currentStatus = '';
  String? _lastSyncedPeerIp;
  DateTime? _lastSyncedAt;

  bool get isSyncing => _isSyncing;
  String get currentStatus => _currentStatus;
  String? get lastSyncedPeerIp => _lastSyncedPeerIp;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastSyncedPeerIp = prefs.getString(prefLastSyncedPeerIp);
      final rawTime = prefs.getString(prefLastSyncedAt);
      if (rawTime != null) {
        _lastSyncedAt = DateTime.tryParse(rawTime);
      }
      notifyListeners();
    } catch (_) {}
  }

  void _setStatus(String status) {
    _currentStatus = status;
    notifyListeners();
  }

  // ── 1. Network Discovery: UDP Broadcast + Subnet Scan Fallback ─

  /// Discovers IP addresses of other POS devices on the local network.
  Future<List<String>> discoverPeerIps({
    Duration timeout = const Duration(milliseconds: 2200),
  }) async {
    final discoveredIps = <String>{};
    final localIps = await getLocalIpAddresses();

    // Strategy A: UDP Broadcast Discovery on port 8888
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket?.receive();
          if (datagram == null) return;

          try {
            final raw = utf8.decode(datagram.data).trim();
            final json = jsonDecode(raw) as Map<String, dynamic>;
            final serverIp = json['serverIp'] as String? ?? datagram.address.address;

            if (!localIps.contains(serverIp) && serverIp != '127.0.0.1') {
              discoveredIps.add(serverIp);
              debugPrint('[PeerSyncService] 📡 Discovered peer via UDP: $serverIp');
            }
          } catch (_) {}
        }
      });

      final queryBytes = utf8.encode(jsonEncode({'type': 'DISCOVER_PRIMARY'}));
      socket.send(queryBytes, InternetAddress('255.255.255.255'), defaultDiscoveryPort);

      // Also send to directed subnet broadcasts for all active interfaces
      final subnetBcasts = await getSubnetBroadcastAddresses();
      for (final bcast in subnetBcasts) {
        try {
          socket.send(queryBytes, InternetAddress(bcast), defaultDiscoveryPort);
        } catch (_) {}
      }

      await Future.delayed(timeout);
    } catch (e) {
      debugPrint('[PeerSyncService] UDP Discovery error: $e');
    } finally {
      socket?.close();
    }

    // Strategy B: Subnet HTTP Probe Fallback (if UDP broadcast is blocked by router)
    if (discoveredIps.isEmpty) {
      debugPrint('[PeerSyncService] 🔍 UDP yielded no peers. Running fast subnet HTTP probe...');
      final scannedIps = await _scanSubnetForHttpSyncPeers(localIps);
      discoveredIps.addAll(scannedIps);
    }

    // Add previously saved peer IP as fallback candidate if not already present
    if (_lastSyncedPeerIp != null &&
        _lastSyncedPeerIp!.isNotEmpty &&
        !localIps.contains(_lastSyncedPeerIp) &&
        !discoveredIps.contains(_lastSyncedPeerIp)) {
      discoveredIps.add(_lastSyncedPeerIp!);
    }

    debugPrint('[PeerSyncService] 🏁 Total peer candidates found: ${discoveredIps.toList()}');
    return discoveredIps.toList();
  }

  /// Scans the local /24 subnet for active POS sync servers on port 8080.
  Future<List<String>> _scanSubnetForHttpSyncPeers(List<String> localIps) async {
    final activeIps = <String>[];
    if (localIps.isEmpty) return activeIps;

    for (final myIp in localIps) {
      final parts = myIp.split('.');
      if (parts.length != 4) continue;
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
      final myHostNum = int.tryParse(parts[3]) ?? 0;

      // Scan common host range around my own IP and low/high range
      final candidateHosts = <int>{
        1, 2, 3, 4, 5, 10, 20, 50, 100, 101, 102, 105, 110, 150, 200, 254,
        for (int i = 1; i <= 30; i++) i,
        for (int i = (myHostNum - 10).clamp(1, 254); i <= (myHostNum + 10).clamp(1, 254); i++) i,
      };

      // Probe in chunks to avoid socket exhaustion
      final hostList = candidateHosts.where((h) => h != myHostNum).toList();
      const chunkSize = 25;

      for (int i = 0; i < hostList.length; i += chunkSize) {
        final chunk = hostList.sublist(i, (i + chunkSize).clamp(0, hostList.length));
        final futures = chunk.map((host) async {
          final targetIp = '$prefix$host';
          try {
            final uri = Uri.parse('http://$targetIp:$defaultHttpPort/api/sync/info');
            final response = await http.get(uri).timeout(const Duration(milliseconds: 350));
            if (response.statusCode == 200) {
              final json = jsonDecode(response.body);
              if (json['status'] == 'OK' || json['server'] != null) {
                return targetIp;
              }
            }
          } catch (_) {}
          return null;
        });

        final results = await Future.wait(futures);
        for (final res in results) {
          if (res != null) {
            activeIps.add(res);
            debugPrint('[PeerSyncService] 🎯 Found peer via Subnet HTTP scan: $res');
          }
        }

        if (activeIps.isNotEmpty) {
          break; // Stop early once at least one peer is found
        }
      }
    }

    return activeIps;
  }

  // ── 2. Account Probing & Synchronization ─────────────────────

  /// Scans the local network, checks if any peer POS has matching credentials,
  /// and synchronizes the entire SQLite database.
  Future<Map<String, dynamic>> probeAndSyncFromNetwork({
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    _isSyncing = true;
    _setStatus('Searching for account on local network...');
    onProgress?.call('Searching for account on local network...');

    try {
      final peerIps = await discoverPeerIps();

      if (peerIps.isEmpty) {
        _setStatus('No other POS devices found on this network.');
        _isSyncing = false;
        return {
          'success': false,
          'code': 'NO_PEERS_FOUND',
          'message': 'No other POS devices were discovered on the local network.',
        };
      }

      final passwordHash = FirestoreLicenseService.instance.hashPassword(password);

      for (final peerIp in peerIps) {
        _setStatus('Checking account on device ($peerIp)...');
        onProgress?.call('Checking account on device ($peerIp)...');

        final probeResult = await _probePeerAccount(
          peerIp: peerIp,
          emailOrUsername: emailOrUsername,
          password: password,
          passwordHash: passwordHash,
        );

        if (probeResult['success'] == true) {
          debugPrint('[PeerSyncService] ✅ Account matched on peer $peerIp! Initiating full SQLite sync...');
          _setStatus('Account found! Downloading SQLite database from $peerIp...');
          onProgress?.call('Account found! Downloading SQLite database from $peerIp...');

          final syncResult = await _fetchAndApplyDatabaseSnapshot(
            peerIp: peerIp,
            emailOrUsername: emailOrUsername,
            password: password,
            passwordHash: passwordHash,
            onProgress: onProgress,
          );

          if (syncResult['success'] == true) {
            _lastSyncedPeerIp = peerIp;
            _lastSyncedAt = DateTime.now();

            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(prefLastSyncedPeerIp, peerIp);
            await prefs.setString(prefLastSyncedAt, _lastSyncedAt!.toIso8601String());

            _setStatus('Database synchronization complete.');
            _isSyncing = false;
            notifyListeners();

            return {
              'success': true,
              'peer_ip': peerIp,
              'user': probeResult['user'],
              'business_id': probeResult['business_id'],
              'message': 'Synced data from device ($peerIp) successfully.',
            };
          } else {
            _setStatus('Sync failed from $peerIp: ${syncResult['message']}');
          }
        }
      }

      _isSyncing = false;
      _setStatus('No matching account found on network devices.');
      return {
        'success': false,
        'code': 'ACCOUNT_NOT_FOUND_ON_PEERS',
        'message': 'No matching account found on any connected network device.',
      };
    } catch (e) {
      debugPrint('[PeerSyncService] probeAndSyncFromNetwork error: $e');
      _isSyncing = false;
      _setStatus('Network sync error: $e');
      return {
        'success': false,
        'message': 'Network synchronization error: $e',
      };
    }
  }

  /// Sends an auth probe request to a specific peer IP.
  Future<Map<String, dynamic>> _probePeerAccount({
    required String peerIp,
    required String emailOrUsername,
    required String password,
    required String passwordHash,
  }) async {
    try {
      final uri = Uri.parse('http://$peerIp:$defaultHttpPort/api/auth-probe');
      final body = jsonEncode({
        'identifier': emailOrUsername,
        'password': password,
        'passwordHash': passwordHash,
      });

      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'message': 'HTTP ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Probe error: $e'};
    }
  }

  /// Fetches the complete database snapshot from the peer device and ingests into local SQLite.
  Future<Map<String, dynamic>> _fetchAndApplyDatabaseSnapshot({
    required String peerIp,
    required String emailOrUsername,
    required String password,
    required String passwordHash,
    void Function(String statusMessage)? onProgress,
  }) async {
    try {
      final uri = Uri.parse('http://$peerIp:$defaultHttpPort/api/sync/export-db');
      final body = jsonEncode({
        'identifier': emailOrUsername,
        'password': password,
        'passwordHash': passwordHash,
      });

      onProgress?.call('Fetching data tables from $peerIp...');

      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        return {
          'success': false,
          'message': 'Server responded with status ${response.statusCode}',
        };
      }

      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (json['success'] != true || json['snapshot'] == null) {
        return {
          'success': false,
          'message': json['message'] ?? 'Invalid snapshot received.',
        };
      }

      final snapshot = json['snapshot'] as Map<String, dynamic>;

      onProgress?.call('Applying synchronized data to local SQLite database...');
      await DatabaseService.instance.importFullDatabaseSnapshot(snapshot, clearExisting: true);

      // Refresh in-memory state
      try {
        await ProductCatalog.instance.refresh();
        await FloorPlanState.instance.refresh();
      } catch (_) {}

      return {
        'success': true,
        'message': 'Database imported successfully.',
      };
    } catch (e) {
      debugPrint('[PeerSyncService] Error fetching database snapshot: $e');
      return {
        'success': false,
        'message': 'Error applying database snapshot: $e',
      };
    }
  }

  /// Manually triggers synchronization from a specific peer IP or runs auto-discovery.
  Future<Map<String, dynamic>> manualSync({
    String? explicitPeerIp,
    required String emailOrUsername,
    required String password,
    void Function(String statusMessage)? onProgress,
  }) async {
    if (explicitPeerIp != null && explicitPeerIp.trim().isNotEmpty) {
      final peerIp = explicitPeerIp.trim();
      final passwordHash = FirestoreLicenseService.instance.hashPassword(password);

      onProgress?.call('Contacting device at $peerIp...');
      final probeResult = await _probePeerAccount(
        peerIp: peerIp,
        emailOrUsername: emailOrUsername,
        password: password,
        passwordHash: passwordHash,
      );

      if (probeResult['success'] != true) {
        return {
          'success': false,
          'message': probeResult['message'] ?? 'Could not authenticate with $peerIp.',
        };
      }

      return _fetchAndApplyDatabaseSnapshot(
        peerIp: peerIp,
        emailOrUsername: emailOrUsername,
        password: password,
        passwordHash: passwordHash,
        onProgress: onProgress,
      );
    } else {
      return probeAndSyncFromNetwork(
        emailOrUsername: emailOrUsername,
        password: password,
        onProgress: onProgress,
      );
    }
  }

  // ── Network Utility Helpers ──────────────────────────────────

  Future<List<String>> getLocalIpAddresses() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.contains('.')) {
            ips.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return ips;
  }

  Future<List<String>> getSubnetBroadcastAddresses() async {
    final bcasts = <String>[];
    final localIps = await getLocalIpAddresses();
    for (final ip in localIps) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        bcasts.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
    return bcasts;
  }
}
