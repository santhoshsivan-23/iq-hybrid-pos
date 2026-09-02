import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/database_service.dart';
import '../../state/floor_plan_state.dart';
import '../../state/product_catalog.dart';
import '../notification_sound.dart';
import 'peer_mesh_sync_service.dart';

/// Active Sub-Terminal client connection descriptor.
class ConnectedClient {
  final WebSocket socket;
  final String remoteAddress;
  String terminalCode;
  String terminalName;
  final DateTime connectedAt;

  ConnectedClient({
    required this.socket,
    required this.remoteAddress,
    this.terminalCode = 'SUB-UNKNOWN',
    this.terminalName = 'Sub Terminal',
    DateTime? connectedAt,
  }) : connectedAt = connectedAt ?? DateTime.now();
}

/// Primary POS Local IP & Embedded WebSocket Server.
///
/// Serves as the central local hub for all POS Devices and Sub Terminals over Wi-Fi / Hotspot.
class LocalSyncServer extends ChangeNotifier {
  LocalSyncServer._() {
    _loadSyncPreference();
  }
  static final LocalSyncServer instance = LocalSyncServer._();

  static const int defaultPort = 8080;
  static const String prefSyncEnabled = 'pref_pos_sync_enabled';

  HttpServer? _server;
  final List<ConnectedClient> _clients = [];
  bool _isRunning = false;
  bool _isSyncEnabled = true;
  int _port = defaultPort;
  String _localIp = '127.0.0.1';

  bool get isRunning => _isRunning;
  bool get isSyncEnabled => _isSyncEnabled;
  int get port => _port;
  String get localIp => _localIp;
  int get clientCount => _clients.length;
  List<ConnectedClient> get clients => List.unmodifiable(_clients);

  // Broadcast stream for local UI subscribers (screens listening to real-time events)
  final StreamController<Map<String, dynamic>> _eventStreamController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get eventStream => _eventStreamController.stream;

  // External hook for order processing & printing
  Future<void> Function(Map<String, dynamic> orderPayload)? onOrderReceived;

  Future<void> _loadSyncPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isSyncEnabled = prefs.getBool(prefSyncEnabled) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  /// Toggles the live data synchronization system ON or OFF.
  Future<void> setSyncEnabled(bool enabled) async {
    _isSyncEnabled = enabled;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefSyncEnabled, enabled);
    } catch (_) {}

    if (!enabled) {
      debugPrint('[LocalSyncServer] ⏸️ Sync is turned OFF. Working in isolated standalone mode.');
    } else {
      debugPrint('[LocalSyncServer] ▶️ Sync is turned ON. Participating in live multi-device synchronization.');
      if (!_isRunning) {
        await start(port: _port);
      }
      await performManualDataSync();
    }
  }

  /// Starts the embedded WebSocket server.
  Future<void> start({int port = defaultPort}) async {
    if (_isRunning) return;

    _port = port;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
      _isRunning = true;
      _localIp = await _fetchLocalIp();

      debugPrint('[LocalSyncServer] 🚀 Primary Sync Server running at ws://$_localIp:$_port/ws (Sync Enabled: $_isSyncEnabled)');

      _server!.listen((HttpRequest request) async {
        try {
          if (request.uri.path == '/ws') {
            _handleWebSocketUpgrade(request);
          } else if (request.uri.path == '/health' || request.uri.path == '/api/sync/info') {
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..headers.add('Access-Control-Allow-Origin', '*')
              ..write(jsonEncode({
                'status': 'OK',
                'server': 'IQ POS Sync Server',
                'syncEnabled': _isSyncEnabled,
                'clients': _clients.length,
                'localIp': _localIp,
                'port': _port,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              }))
              ..close();
          } else if (request.uri.path == '/api/auth-probe' && request.method == 'POST') {
            await _handleHttpAuthProbe(request);
          } else if (request.uri.path == '/api/sync/export-db' && request.method == 'POST') {
            await _handleHttpExportDb(request);
          } else {
            request.response
              ..statusCode = HttpStatus.notFound
              ..write('Not Found')
              ..close();
          }
        } catch (e) {
          debugPrint('[LocalSyncServer] Request error: $e');
          try {
            request.response
              ..statusCode = HttpStatus.internalServerError
              ..write('Internal Server Error')
              ..close();
          } catch (_) {}
        }
      });

      notifyListeners();
    } catch (e) {
      debugPrint('[LocalSyncServer] ❌ Failed to start server on port $_port: $e');
      _isRunning = false;
      notifyListeners();
    }
  }

  Future<String> _fetchLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback && (addr.address.startsWith('192.') || addr.address.startsWith('10.') || addr.address.startsWith('172.'))) {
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

  void _handleWebSocketUpgrade(HttpRequest request) async {
    try {
      final socket = await WebSocketTransformer.upgrade(request);
      final remoteIp = request.connectionInfo?.remoteAddress.address ?? 'Unknown';

      final client = ConnectedClient(
        socket: socket,
        remoteAddress: remoteIp,
      );
      _clients.add(client);
      debugPrint('[LocalSyncServer] 🔌 Peer connected from $remoteIp (Total clients: ${_clients.length})');
      notifyListeners();

      socket.listen(
        (data) => _handleIncomingMessage(client, data),
        onDone: () {
          _clients.remove(client);
          debugPrint('[LocalSyncServer] 🔌 Peer disconnected from $remoteIp (Remaining: ${_clients.length})');
          notifyListeners();
        },
        onError: (err) {
          _clients.remove(client);
          debugPrint('[LocalSyncServer] ⚠️ Peer error from $remoteIp: $err');
          notifyListeners();
        },
      );
    } catch (e) {
      debugPrint('[LocalSyncServer] Failed to upgrade WebSocket: $e');
    }
  }

  /// Processes an incoming event from a Sub Terminal or peer POS.
  Future<void> _handleIncomingMessage(ConnectedClient client, dynamic rawData) async {
    try {
      if (!_isSyncEnabled) {
        debugPrint('[LocalSyncServer] Sync is disabled on this device. Ignoring inbound message.');
        return;
      }

      final text = rawData.toString();
      final message = jsonDecode(text) as Map<String, dynamic>;
      final eventType = message['type'] as String? ?? '';
      final eventId = message['eventId'] as String?;
      final terminalCode = message['terminalCode'] as String? ?? 'SUB';
      final originDeviceId = message['deviceId'] as String?;
      final payload = (message['payload'] as Map<String, dynamic>?) ?? {};

      // Ignore echoes from self
      if (originDeviceId != null && originDeviceId == PeerMeshSyncService.instance.deviceId) {
        return;
      }

      client.terminalCode = terminalCode;

      debugPrint('[LocalSyncServer] 📩 Received event "$eventType" from $terminalCode (ID: $eventId)');

      // Idempotency check: if event was already processed, acknowledge and skip
      if (eventId != null && await _isEventProcessed(eventId)) {
        debugPrint('[LocalSyncServer] ℹ️ Duplicate event $eventId ignored.');
        _sendToClient(client, {
          'type': 'ACK',
          'eventId': eventId,
          'status': 'DUPLICATE_IGNORED',
        });
        return;
      }

      switch (eventType) {
        case 'SYNC_PING':
          _sendToClient(client, {
            'type': 'SYNC_PONG',
            'serverTime': DateTime.now().millisecondsSinceEpoch,
          });
          break;

        case 'HANDSHAKE':
          client.terminalCode = (payload['terminal_code'] as String?) ?? client.terminalCode;
          client.terminalName = (payload['terminal_name'] as String?) ?? client.terminalName;
          _sendToClient(client, {
            'type': 'HANDSHAKE_ACK',
            'serverTerminal': 'POS-01',
            'serverTime': DateTime.now().millisecondsSinceEpoch,
          });
          notifyListeners();
          break;

        case 'SYNC_FULL_REQUEST':
        case 'REQUEST_FULL_SYNC':
          await _handleFullSyncRequest(client);
          break;

        case 'SYNC_FULL_DB_REQUEST':
          await _handleFullDatabaseSyncWs(client, payload);
          break;

        case 'REQUEST_CATCHUP_SYNC':
          final since = (payload['since'] as String?) ?? (message['since'] as String?);
          final catchupData = await PeerMeshSyncService.instance.buildCatchupSyncPayload(since: since);
          _sendToClient(client, {
            'type': 'CATCHUP_SYNC_RESPONSE',
            'deviceId': PeerMeshSyncService.instance.deviceId,
            'payload': catchupData,
          });
          break;

        case 'CATCHUP_SYNC_RESPONSE':
          await PeerMeshSyncService.instance.applyCatchupSyncData(payload);
          break;

        case 'QUEUE_DRAIN':
          await _handleQueueDrain(client, payload);
          break;

        default:
          // Ingest all POS business events (ORDER_*, KITCHEN_TICKET_*, TABLE_*, PRODUCT_*, etc.)
          await PeerMeshSyncService.instance.ingestPeerEvent(
            eventType: eventType,
            eventId: eventId,
            originDeviceId: message['deviceId'] as String?,
            payload: payload,
          );

          // Re-broadcast to other connected subterminals
          final reBroadcastMsg = jsonEncode({
            'type': eventType,
            'eventId': eventId,
            'deviceId': message['deviceId'],
            'timestamp': DateTime.now().toIso8601String(),
            'payload': payload,
          });
          for (final otherClient in _clients) {
            if (otherClient != client) {
              try {
                otherClient.socket.add(reBroadcastMsg);
              } catch (_) {}
            }
          }
          break;
      }

      // Mark event as processed and ACK back to sender
      if (eventId != null) {
        await _markEventProcessed(eventId, eventType, terminalCode);
        _sendToClient(client, {
          'type': 'ACK',
          'eventId': eventId,
          'status': 'SUCCESS',
        });
      }
    } catch (e) {
      debugPrint('[LocalSyncServer] Error parsing message: $e');
    }
  }

  // ── Database Ingestion & Business Handlers ───────────────────

  Future<bool> _isEventProcessed(String eventId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'processed_events',
        where: 'event_id = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _markEventProcessed(String eventId, String eventType, String terminalId) async {
    try {
      final db = DatabaseService.instance.db;
      await db.insert('processed_events', {
        'event_id': eventId,
        'event_type': eventType,
        'terminal_id': terminalId,
        'processed_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _handleFullSyncRequest(ConnectedClient client) async {
    try {
      final db = DatabaseService.instance.db;

      final categories = await db.query('categories', where: "status = 'Active'");
      final products = await db.query('products', where: "status = 'Active'");
      final modifiers = await db.query('product_modifiers');
      final comboItems = await db.query('combo_items');
      final floors = await db.query('floors');
      final tables = await db.query('tables');
      final settingsRows = await db.query('settings');

      final settingsMap = <String, String>{};
      for (final r in settingsRows) {
        settingsMap[r['setting_key'] as String] = r['setting_value'] as String;
      }

      _sendToClient(client, {
        'type': 'SYNC_FULL_RESPONSE',
        'payload': {
          'categories': categories,
          'products': products,
          'modifiers': modifiers,
          'combo_items': comboItems,
          'floors': floors,
          'tables': tables,
          'settings': settingsMap,
        },
      });
      debugPrint('[LocalSyncServer] 📦 Dispatched full catalog & table snapshot to ${client.remoteAddress}');
    } catch (e) {
      debugPrint('[LocalSyncServer] Full sync error: $e');
    }
  }

  // ── Multi-Device Authentication & Full SQLite Sync Handlers ──

  Future<void> _handleHttpAuthProbe(HttpRequest request) async {
    try {
      final bodyStr = await utf8.decoder.bind(request).join();
      final body = jsonDecode(bodyStr) as Map<String, dynamic>;
      final identifier = (body['identifier'] as String?) ?? (body['emailOrUsername'] as String?) ?? '';
      final password = (body['password'] as String?) ?? '';
      final passwordHash = body['passwordHash'] as String?;

      final user = await DatabaseService.instance.findUserByCredentials(
        emailOrUsername: identifier,
        password: password,
        passwordHash: passwordHash,
      );

      if (user != null) {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..headers.add('Access-Control-Allow-Origin', '*')
          ..write(jsonEncode({
            'success': true,
            'message': 'Account verified on peer POS device.',
            'business_id': user['business_id'] ?? '100',
            'company_name': user['company_name'] ?? 'IQ Restaurant',
            'user': {
              'id': user['id'],
              'username': user['username'],
              'email': user['email'],
              'company_name': user['company_name'],
              'owner_name': user['owner_name'],
              'phone': user['phone'],
              'role': user['role'],
              'status': user['status'],
              'customer_id': user['customer_id'],
              'business_id': user['business_id'],
              'expiration_date': user['expiration_date'],
            },
          }))
          ..close();
        debugPrint('[LocalSyncServer] 🔑 Peer auth probe matched user "${user['username']}" from ${request.connectionInfo?.remoteAddress.address}');
      } else {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..headers.add('Access-Control-Allow-Origin', '*')
          ..write(jsonEncode({
            'success': false,
            'message': 'No matching account found on this device.',
          }))
          ..close();
      }
    } catch (e) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.json
        ..headers.add('Access-Control-Allow-Origin', '*')
        ..write(jsonEncode({'success': false, 'message': 'Malformed auth probe: $e'}))
        ..close();
    }
  }

  Future<void> _handleHttpExportDb(HttpRequest request) async {
    try {
      final bodyStr = await utf8.decoder.bind(request).join();
      final body = jsonDecode(bodyStr) as Map<String, dynamic>;
      final identifier = (body['identifier'] as String?) ?? (body['emailOrUsername'] as String?) ?? '';
      final password = (body['password'] as String?) ?? '';
      final passwordHash = body['passwordHash'] as String?;

      final user = await DatabaseService.instance.findUserByCredentials(
        emailOrUsername: identifier,
        password: password,
        passwordHash: passwordHash,
      );

      if (user == null) {
        request.response
          ..statusCode = HttpStatus.unauthorized
          ..headers.contentType = ContentType.json
          ..headers.add('Access-Control-Allow-Origin', '*')
          ..write(jsonEncode({
            'success': false,
            'message': 'Unauthorized. Invalid account credentials for database export.',
          }))
          ..close();
        return;
      }

      final snapshot = await DatabaseService.instance.exportFullDatabaseSnapshot(
        businessId: user['business_id']?.toString(),
      );

      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..headers.add('Access-Control-Allow-Origin', '*')
        ..write(jsonEncode({
          'success': true,
          'message': 'Database snapshot exported successfully.',
          'snapshot': snapshot,
        }))
        ..close();
      debugPrint('[LocalSyncServer] 📦 Exported full SQLite snapshot to peer ${request.connectionInfo?.remoteAddress.address}');
    } catch (e) {
      request.response
        ..statusCode = HttpStatus.internalServerError
        ..headers.contentType = ContentType.json
        ..headers.add('Access-Control-Allow-Origin', '*')
        ..write(jsonEncode({'success': false, 'message': 'Database export error: $e'}))
        ..close();
    }
  }

  Future<void> _handleFullDatabaseSyncWs(ConnectedClient client, Map<String, dynamic> payload) async {
    try {
      final identifier = (payload['identifier'] as String?) ?? '';
      final password = (payload['password'] as String?) ?? '';
      final passwordHash = payload['passwordHash'] as String?;

      final user = await DatabaseService.instance.findUserByCredentials(
        emailOrUsername: identifier,
        password: password,
        passwordHash: passwordHash,
      );

      if (user == null) {
        _sendToClient(client, {
          'type': 'SYNC_FULL_DB_RESPONSE',
          'success': false,
          'message': 'Unauthorized. Invalid account credentials.',
        });
        return;
      }

      final snapshot = await DatabaseService.instance.exportFullDatabaseSnapshot(
        businessId: user['business_id']?.toString(),
      );

      _sendToClient(client, {
        'type': 'SYNC_FULL_DB_RESPONSE',
        'success': true,
        'snapshot': snapshot,
      });
      debugPrint('[LocalSyncServer] 📦 Dispatched full SQLite DB snapshot over WebSocket to ${client.remoteAddress}');
    } catch (e) {
      debugPrint('[LocalSyncServer] Error dispatching full DB snapshot over WS: $e');
    }
  }

  Future<void> _handleInboundOrder(
    ConnectedClient client,
    String? eventId,
    String eventType,
    Map<String, dynamic> payload,
  ) async {
    final db = DatabaseService.instance.db;

    try {
      final orderData = (payload['order'] as Map<String, dynamic>?) ?? payload;
      final items = (payload['items'] as List?) ?? [];

      final orderNumber = orderData['order_number'] as String? ?? 'ORD-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final orderType = orderData['order_type'] as String? ?? 'QuickSale';
      final tableId = orderData['table_id'] != null ? int.tryParse(orderData['table_id'].toString()) : null;
      final tableName = orderData['table_name'] as String?;
      final floorId = orderData['floor_id'] != null ? int.tryParse(orderData['floor_id'].toString()) : null;
      final floorName = orderData['floor_name'] as String?;
      final customerName = orderData['customer_name'] as String?;
      final terminalId = orderData['terminal_id'] != null ? int.tryParse(orderData['terminal_id'].toString()) : null;
      final terminalName = orderData['terminal_name'] as String? ?? client.terminalName;
      final terminalType = orderData['terminal_type'] as String? ?? 'Sub';
      final username = orderData['username'] as String? ?? 'Staff';
      final subtotal = (orderData['subtotal'] as num?)?.toDouble() ?? 0.0;
      final discountType = orderData['discount_type'] as String? ?? 'none';
      final discountValue = (orderData['discount_value'] as num?)?.toDouble() ?? 0.0;
      final discountAmount = (orderData['discount_amount'] as num?)?.toDouble() ?? 0.0;
      final taxPercentage = (orderData['tax_percentage'] as num?)?.toDouble() ?? 5.0;
      final taxAmount = (orderData['tax_amount'] as num?)?.toDouble() ?? 0.0;
      final grandTotal = (orderData['grand_total'] as num?)?.toDouble() ?? 0.0;
      final orderStatus = orderData['order_status'] as String? ?? 'Pending';
      final paymentStatus = orderData['payment_status'] as String? ?? 'Paid';
      final paymentMethod = orderData['payment_method'] as String? ?? 'Cash';

      int orderId = 0;

      // Check if table already has an active DineIn order
      if (orderType == 'DineIn' && tableId != null) {
        final existing = await db.query(
          'orders',
          where: "table_id = ? AND order_type = 'DineIn' AND order_status IN ('Pending', 'KitchenIn')",
          orderBy: 'id DESC',
          limit: 1,
        );

        if (existing.isNotEmpty) {
          orderId = existing.first['id'] as int;
          await db.update(
            'orders',
            {
              'subtotal': subtotal,
              'discount_type': discountType,
              'discount_value': discountValue,
              'discount_amount': discountAmount,
              'tax_percentage': taxPercentage,
              'tax_amount': taxAmount,
              'grand_total': grandTotal,
              'customer_name': customerName,
              'payment_method': paymentMethod,
              'order_status': orderStatus,
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [orderId],
          );
          // Delete old items and re-insert current items snapshot
          await db.delete('order_items', where: 'order_id = ?', whereArgs: [orderId]);
        }
      }

      if (orderId == 0) {
        orderId = await db.insert('orders', {
          'order_number': orderNumber,
          'business_id': '100',
          'order_type': orderType,
          'floor_id': floorId,
          'floor_name': floorName,
          'table_id': tableId,
          'table_name': tableName,
          'customer_name': customerName,
          'terminal_id': terminalId,
          'terminal_name': terminalName,
          'terminal_type': terminalType,
          'username': username,
          'subtotal': subtotal,
          'discount_type': discountType,
          'discount_value': discountValue,
          'discount_amount': discountAmount,
          'tax_percentage': taxPercentage,
          'tax_amount': taxAmount,
          'grand_total': grandTotal,
          'payment_status': paymentStatus,
          'payment_method': paymentMethod,
          'order_status': orderStatus,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }

      // Insert line items
      for (final rawItem in items) {
        final item = rawItem as Map<String, dynamic>;
        final prodId = item['product_id'] != null ? int.tryParse(item['product_id'].toString()) : null;
        final prodName = item['product_name'] as String? ?? 'Item';
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        final price = (item['price'] as num?)?.toDouble() ?? 0.0;
        final total = (item['total'] as num?)?.toDouble() ?? (price * qty);

        await db.insert('order_items', {
          'order_id': orderId,
          'product_id': prodId,
          'product_name': prodName,
          'quantity': qty,
          'price': price,
          'total': total,
        });
      }

      // Update table occupancy if DineIn
      if (orderType == 'DineIn' && tableId != null) {
        await db.update(
          'tables',
          {
            'status': 'Reserved',
            'has_active_order': 1,
            'active_order_id': orderId,
            'active_order_number': orderNumber,
          },
          where: 'id = ?',
          whereArgs: [tableId],
        );

        // Update FloorPlanState in-memory for instant UI refresh
        FloorPlanState.instance.onTableOrderPlaced(
          tableId: tableId,
          orderId: orderId,
          orderNumber: orderNumber,
        );

        broadcastEvent('TABLE_STATUS_CHANGED', {
          'table_id': tableId,
          'status': 'Reserved',
          'has_active_order': true,
          'active_order_id': orderId,
          'active_order_number': orderNumber,
        });
      }

      // Play chime on this POS device
      try {
        NotificationSound.instance.playNewOrder();
      } catch (_) {}

      // Acknowledge to client
      if (eventId != null) {
        _sendToClient(client, {
          'type': 'ACK',
          'eventId': eventId,
          'orderId': orderId,
          'orderNumber': orderNumber,
          'status': 'SUCCESS',
        });
      }

      // Broadcast order event to all peers and notify local screens
      final broadcastPayload = {
        'order_id': orderId,
        'order_number': orderNumber,
        'order_type': orderType,
        'table_id': tableId,
        'table_name': tableName,
        'grand_total': grandTotal,
        'order_status': orderStatus,
        'items': items,
        'terminal_name': terminalName,
      };

      broadcastEvent(eventType, broadcastPayload);
      _eventStreamController.add({'type': eventType, 'payload': broadcastPayload});

      // Trigger automatic printing hook if configured
      if (onOrderReceived != null) {
        onOrderReceived!(broadcastPayload);
      }
    } catch (e) {
      debugPrint('[LocalSyncServer] Error ingesting inbound order: $e');
    }
  }

  Future<void> _handleTableStatusChange(
    ConnectedClient client,
    String? eventId,
    Map<String, dynamic> payload,
  ) async {
    try {
      final db = DatabaseService.instance.db;
      final tableId = int.tryParse(payload['table_id'].toString());
      final status = payload['status'] as String?;

      if (tableId != null && status != null) {
        await db.update(
          'tables',
          {
            'status': status,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [tableId],
        );

        FloorPlanState.instance.setTableStatus(tableId, status);
        broadcastEvent('TABLE_STATUS_CHANGED', payload);

        if (eventId != null) {
          _sendToClient(client, {
            'type': 'ACK',
            'eventId': eventId,
            'status': 'SUCCESS',
          });
        }
      }
    } catch (e) {
      debugPrint('[LocalSyncServer] Error updating table status: $e');
    }
  }

  Future<void> _handleQueueDrain(ConnectedClient client, Map<String, dynamic> payload) async {
    final events = (payload['events'] as List?) ?? [];
    debugPrint('[LocalSyncServer] 📥 Draining ${events.length} queued offline transactions from ${client.terminalCode}');

    final ackedIds = <String>[];
    for (final raw in events) {
      final ev = raw as Map<String, dynamic>;
      final type = ev['event_type'] as String;
      final evId = ev['event_id'] as String;
      final evPayload = jsonDecode(ev['payload'] as String) as Map<String, dynamic>;

      await PeerMeshSyncService.instance.ingestPeerEvent(
        eventType: type,
        eventId: evId,
        originDeviceId: ev['device_id'] as String?,
        payload: evPayload,
      );
      ackedIds.add(evId);
    }

    _sendToClient(client, {
      'type': 'QUEUE_DRAIN_ACK',
      'ackedEventIds': ackedIds,
    });
  }

  // ── Public Broadcasting ──────────────────────────────────────

  /// Broadcasts an event to all connected sub-terminals and peers across the network mesh.
  void broadcastEvent(String eventType, Map<String, dynamic> payload) {
    if (!_isSyncEnabled) return;

    // Send through PeerMeshSyncService (which handles outbound peer servers & local server clients)
    PeerMeshSyncService.instance.broadcastEvent(eventType, payload);
  }

  void _sendToClient(ConnectedClient client, Map<String, dynamic> message) {
    try {
      client.socket.add(jsonEncode(message));
    } catch (e) {
      debugPrint('[LocalSyncServer] Send error to ${client.remoteAddress}: $e');
    }
  }

  /// Manually synchronizes all local caches and broadcasts state to all peers.
  Future<bool> performManualDataSync() async {
    try {
      debugPrint('[LocalSyncServer] 🔄 Manual Data Sync triggered...');

      // 1. Refresh Floor Plan State from local SQLite
      await FloorPlanState.instance.refresh();

      // 2. Refresh Product Catalog State from local SQLite
      await ProductCatalog.instance.refresh();

      // 3. Broadcast snapshot to all active connected peers
      for (final client in _clients) {
        await _handleFullSyncRequest(client);
      }

      notifyListeners();
      debugPrint('[LocalSyncServer] ✅ Manual Data Sync complete.');
      return true;
    } catch (e) {
      debugPrint('[LocalSyncServer] Manual data sync error: $e');
      return false;
    }
  }

  /// Shuts down the local server.
  Future<void> stop() async {
    for (final client in _clients) {
      try {
        await client.socket.close();
      } catch (_) {}
    }
    _clients.clear();

    await _server?.close(force: true);
    _server = null;
    _isRunning = false;
    notifyListeners();
    debugPrint('[LocalSyncServer] 🛑 Primary Sync Server stopped.');
  }
}
