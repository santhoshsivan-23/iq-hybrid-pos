import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/database_service.dart';
import 'offline_sync_queue.dart';
import 'udp_discovery_client.dart';

enum SyncConnectionState {
  offline,
  connecting,
  connected,
  syncing,
  synced,
  connectionLost,
}

/// Sub-Terminal WebSocket Client.
///
/// Communicates directly with Primary POS over local Wi-Fi / Hotspot.
class LocalSyncClient extends ChangeNotifier {
  LocalSyncClient._();
  static final LocalSyncClient instance = LocalSyncClient._();

  static const String prefPrimaryIp = 'primary_server_ip';
  static const String prefPrimaryPort = 'primary_server_port';
  static const String prefTerminalCode = 'terminal_code';
  static const String prefTerminalName = 'terminal_name';
  static const String prefLastSyncedAt = 'pref_last_synced_at';

  WebSocket? _socket;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  bool _isDisposed = false;

  SyncConnectionState _state = SyncConnectionState.offline;
  SyncConnectionState get state => _state;

  String _serverIp = '';
  int _serverPort = 8080;
  String get serverIp => _serverIp;
  int get serverPort => _serverPort;

  String _terminalCode = 'SUB-01';
  String _terminalName = 'Mobile POS';
  String get terminalCode => _terminalCode;
  String get terminalName => _terminalName;

  DateTime? _lastSyncTime;
  DateTime? get lastSyncTime => _lastSyncTime;

  // Stream for local UI subscribers to react to incoming server events
  final StreamController<Map<String, dynamic>> _inboundEvents =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get inboundEvents => _inboundEvents.stream;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _serverIp = prefs.getString(prefPrimaryIp) ?? '';
    _serverPort = prefs.getInt(prefPrimaryPort) ?? 8080;
    _terminalCode = prefs.getString(prefTerminalCode) ?? 'SUB-01';
    _terminalName = prefs.getString(prefTerminalName) ?? 'Mobile POS';
    
    final lastSyncStr = prefs.getString(prefLastSyncedAt);
    if (lastSyncStr != null && lastSyncStr.isNotEmpty) {
      _lastSyncTime = DateTime.tryParse(lastSyncStr);
    }

    // Start discovery and connect
    connect();
  }

  void _setState(SyncConnectionState newState) {
    if (_state != newState) {
      _state = newState;
      notifyListeners();
    }
  }

  /// Sets Primary Server address manually or from discovery.
  Future<void> setServerAddress(String ip, {int port = 8080}) async {
    _serverIp = ip.trim();
    _serverPort = port;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefPrimaryIp, _serverIp);
    await prefs.setInt(prefPrimaryPort, _serverPort);
    notifyListeners();
    reconnect();
  }

  /// Connects to the Primary POS.
  Future<void> connect() async {
    if (_state == SyncConnectionState.connected || _state == SyncConnectionState.syncing) {
      return;
    }

    _setState(SyncConnectionState.connecting);

    // If no IP is saved, run UDP discovery first
    if (_serverIp.isEmpty) {
      debugPrint('[LocalSyncClient] 🔍 Running UDP Discovery for Primary POS...');
      final discovered = await UdpDiscoveryClient.instance.discoverPrimary();
      if (discovered != null) {
        _serverIp = discovered.ip;
        _serverPort = discovered.port;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(prefPrimaryIp, _serverIp);
        await prefs.setInt(prefPrimaryPort, _serverPort);
      }
    }

    if (_serverIp.isEmpty) {
      debugPrint('[LocalSyncClient] ⚠️ No Primary POS IP configured or discovered. Remaining offline.');
      _setState(SyncConnectionState.offline);
      _scheduleReconnect(delaySeconds: 6);
      return;
    }

    final wsUri = 'ws://$_serverIp:$_serverPort/ws';
    debugPrint('[LocalSyncClient] 🔌 Connecting to Primary POS at $wsUri...');

    try {
      _socket = await WebSocket.connect(wsUri).timeout(const Duration(seconds: 4));
      _setState(SyncConnectionState.connected);
      debugPrint('[LocalSyncClient] ✅ Connected to Primary POS at $wsUri');

      _startHeartbeat();

      // Listen to server messages
      _socket!.listen(
        _onMessageReceived,
        onDone: _onDisconnected,
        onError: (err) {
          debugPrint('[LocalSyncClient] ⚠️ Socket error: $err');
          _onDisconnected();
        },
      );

      // Send handshake
      _send({
        'type': 'HANDSHAKE',
        'terminalCode': _terminalCode,
        'payload': {
          'terminal_code': _terminalCode,
          'terminal_name': _terminalName,
        },
      });

      // Trigger automatic catch-up sync
      await syncNow();
    } catch (e) {
      debugPrint('[LocalSyncClient] ❌ Connection failed: $e');
      _setState(SyncConnectionState.connectionLost);
      _scheduleReconnect(delaySeconds: 5);
    }
  }

  void _onDisconnected() {
    _heartbeatTimer?.cancel();
    _socket = null;
    _setState(SyncConnectionState.connectionLost);
    debugPrint('[LocalSyncClient] 🔌 Disconnected from Primary POS');
    _scheduleReconnect(delaySeconds: 4);
  }

  void _scheduleReconnect({int delaySeconds = 4}) {
    _reconnectTimer?.cancel();
    if (_isDisposed) return;
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      connect();
    });
  }

  void reconnect() {
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _socket?.close();
    _socket = null;
    connect();
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (_socket != null && _state != SyncConnectionState.offline) {
        _send({'type': 'SYNC_PING', 'terminalCode': _terminalCode});
      }
    });
  }

  void _send(Map<String, dynamic> msg) {
    if (_socket != null) {
      try {
        _socket!.add(jsonEncode(msg));
      } catch (e) {
        debugPrint('[LocalSyncClient] Error sending message: $e');
      }
    }
  }

  // ── Inbound Message Router ───────────────────────────────────

  Future<void> _onMessageReceived(dynamic rawData) async {
    try {
      final text = rawData.toString();
      final msg = jsonDecode(text) as Map<String, dynamic>;
      final type = msg['type'] as String? ?? '';
      final payload = (msg['payload'] as Map<String, dynamic>?) ?? {};

      debugPrint('[LocalSyncClient] 📩 Inbound event: $type');

      switch (type) {
        case 'SYNC_PONG':
          break;

        case 'HANDSHAKE_ACK':
          debugPrint('[LocalSyncClient] 🤝 Handshake confirmed with Primary POS');
          break;

        case 'SYNC_FULL_RESPONSE':
        case 'CATCHUP_SYNC_RESPONSE':
          await _ingestFullSync(payload);
          break;

        case 'ACK':
          final eventId = msg['eventId'] as String?;
          if (eventId != null) {
            await OfflineSyncQueue.instance.acknowledgeEvents([eventId]);
          }
          break;

        case 'QUEUE_DRAIN_ACK':
          final acked = (msg['ackedEventIds'] as List?)?.map((e) => e.toString()).toList() ?? [];
          await OfflineSyncQueue.instance.acknowledgeEvents(acked);
          await _updateLastSyncTimestamp();
          _setState(SyncConnectionState.synced);
          notifyListeners();
          break;

        case 'TABLE_STATUS_CHANGED':
          await _updateLocalTableStatus(payload);
          _inboundEvents.add({'type': type, 'payload': payload});
          break;

        case 'ORDER_CREATED':
        case 'ORDER_UPDATED':
          _inboundEvents.add({'type': type, 'payload': payload});
          break;

        default:
          _inboundEvents.add({'type': type, 'payload': payload});
      }
    } catch (e) {
      debugPrint('[LocalSyncClient] Error processing message: $e');
    }
  }

  Future<void> _updateLastSyncTimestamp() async {
    _lastSyncTime = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefLastSyncedAt, _lastSyncTime!.toIso8601String());
  }

  Future<void> _ingestFullSync(Map<String, dynamic> payload) async {
    try {
      final db = DatabaseService.instance.db;

      await db.transaction((txn) async {
        // 1. Categories (Upsert)
        final categories = (payload['categories'] as List?) ?? [];
        for (final c in categories) {
          final row = c as Map<String, dynamic>;
          await txn.insert('categories', {
            'id': row['id'],
            'name': row['name'],
            'description': row['description'],
            'status': row['status'] ?? 'Active',
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // 2. Products (Upsert)
        final products = (payload['products'] as List?) ?? [];
        for (final p in products) {
          final row = p as Map<String, dynamic>;
          await txn.insert('products', {
            'id': row['id'],
            'name': row['name'],
            'subtitle': row['subtitle'],
            'category_id': row['category_id'],
            'sku': row['sku'],
            'barcode': row['barcode'],
            'brand': row['brand'],
            'price': row['price'],
            'stock': row['stock'],
            'stock_status': row['stock_status'] ?? 'InStock',
            'product_type': row['product_type'] ?? 'normal',
            'status': row['status'] ?? 'Active',
            'image_url': row['image_url'],
            'local_image_path': row['local_image_path'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // 3. Modifiers & Combos (Upsert)
        final modifiers = (payload['modifiers'] as List?) ?? (payload['product_modifiers'] as List?) ?? [];
        for (final m in modifiers) {
          final row = m as Map<String, dynamic>;
          await txn.insert('product_modifiers', {
            'id': row['id'],
            'product_id': row['product_id'],
            'name': row['name'],
            'price': row['price'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        final combos = (payload['combo_items'] as List?) ?? [];
        for (final cb in combos) {
          final row = cb as Map<String, dynamic>;
          await txn.insert('combo_items', {
            'id': row['id'],
            'combo_id': row['combo_id'],
            'item_product_id': row['item_product_id'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // 4. Floors & Tables (Upsert)
        final floors = (payload['floors'] as List?) ?? [];
        for (final f in floors) {
          final row = f as Map<String, dynamic>;
          await txn.insert('floors', {
            'id': row['id'],
            'name': row['name'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        final tables = (payload['tables'] as List?) ?? [];
        for (final t in tables) {
          final row = t as Map<String, dynamic>;
          await txn.insert('tables', {
            'id': row['id'],
            'floor_id': row['floor_id'],
            'table_name': row['table_name'],
            'status': row['status'] ?? 'Available',
            'has_active_order': row['has_active_order'] ?? 0,
            'active_order_id': row['active_order_id'],
            'active_order_number': row['active_order_number'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // 5. Orders & Line Items (Last-Write-Wins)
        final orders = (payload['orders'] as List?) ?? [];
        final orderItems = (payload['order_items'] as List?) ?? [];
        final itemsByIncomingOrderId = <dynamic, List<Map<String, dynamic>>>{};
        for (final item in orderItems) {
          final iMap = Map<String, dynamic>.from(item as Map);
          itemsByIncomingOrderId.putIfAbsent(iMap['order_id'], () => []).add(iMap);
        }

        for (final o in orders) {
          final oMap = Map<String, dynamic>.from(o as Map);
          final orderNum = oMap['order_number'] as String?;
          if (orderNum == null || orderNum.isEmpty) continue;

          final incomingId = oMap['id'];
          final incomingUpdatedAt = oMap['updated_at'] as String? ?? oMap['created_at'] as String? ?? '';

          final existingOrders = await txn.query('orders', where: 'order_number = ?', whereArgs: [orderNum], limit: 1);
          int localOrderId = 0;

          if (existingOrders.isNotEmpty) {
            final localOrder = existingOrders.first;
            localOrderId = localOrder['id'] as int;
            final localUpdatedAt = localOrder['updated_at'] as String? ?? localOrder['created_at'] as String? ?? '';

            if (incomingUpdatedAt.compareTo(localUpdatedAt) >= 0) {
              final updatePayload = Map<String, dynamic>.from(oMap);
              updatePayload.remove('id');
              await txn.update('orders', updatePayload, where: 'id = ?', whereArgs: [localOrderId]);
              await txn.delete('order_items', where: 'order_id = ?', whereArgs: [localOrderId]);

              final lineItems = itemsByIncomingOrderId[incomingId] ?? [];
              for (final item in lineItems) {
                final itemToInsert = Map<String, dynamic>.from(item);
                itemToInsert.remove('id');
                itemToInsert['order_id'] = localOrderId;
                await txn.insert('order_items', itemToInsert);
              }
            }
          } else {
            final insertPayload = Map<String, dynamic>.from(oMap);
            insertPayload.remove('id');
            localOrderId = await txn.insert('orders', insertPayload);

            final lineItems = itemsByIncomingOrderId[incomingId] ?? [];
            for (final item in lineItems) {
              final itemToInsert = Map<String, dynamic>.from(item);
              itemToInsert.remove('id');
              itemToInsert['order_id'] = localOrderId;
              await txn.insert('order_items', itemToInsert);
            }
          }
        }

        // 6. Settings
        final settings = payload['settings'];
        if (settings is Map) {
          for (final entry in settings.entries) {
            await txn.rawInsert(
              'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
              [entry.key, entry.value.toString()],
            );
          }
        } else if (settings is List) {
          for (final s in settings) {
            final row = s as Map<String, dynamic>;
            await txn.rawInsert(
              'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
              [row['setting_key'], row['setting_value'].toString()],
            );
          }
        }
      });

      await _updateLastSyncTimestamp();
      _setState(SyncConnectionState.synced);
      debugPrint('[LocalSyncClient] 📥 Snapshot merged cleanly (${products.length} products, ${tables.length} tables) at ${_lastSyncTime!.toIso8601String()}');
      notifyListeners();
    } catch (e) {
      debugPrint('[LocalSyncClient] Error ingesting full sync: $e');
    }
  }

  Future<void> _updateLocalTableStatus(Map<String, dynamic> payload) async {
    try {
      final db = DatabaseService.instance.db;
      final tableId = int.tryParse(payload['table_id'].toString());
      final status = payload['status'] as String? ?? 'Available';
      if (tableId != null) {
        await db.update('tables', {'status': status}, where: 'id = ?', whereArgs: [tableId]);
        notifyListeners();
      }
    } catch (_) {}
  }

  // ── Outbound Action Dispatcher ───────────────────────────────

  /// Triggers immediate synchronization of queue and catalog.
  Future<void> syncNow() async {
    if (_state == SyncConnectionState.offline || _socket == null) {
      connect();
      return;
    }

    _setState(SyncConnectionState.syncing);

    // 1. Flush outbound queue
    final pending = await OfflineSyncQueue.instance.getPendingEvents();
    if (pending.isNotEmpty) {
      debugPrint('[LocalSyncClient] 📤 Draining ${pending.length} pending events to Primary...');
      _send({
        'type': 'QUEUE_DRAIN',
        'terminalCode': _terminalCode,
        'payload': {
          'events': pending.map((e) => e.toMap()).toList(),
        },
      });
    }

    // 2. Request catchup or full catalog & table snapshot based on lastSyncTime
    _send({
      'type': 'REQUEST_CATCHUP_SYNC',
      'terminalCode': _terminalCode,
      'since': _lastSyncTime?.toIso8601String(),
    });
    _send({
      'type': 'SYNC_FULL_REQUEST',
      'terminalCode': _terminalCode,
    });
  }

  /// Sends an order or table action to Primary POS (and writes to local queue first).
  Future<String> dispatchEvent(String eventType, Map<String, dynamic> payload) async {
    // 1. Always persist in local offline queue first
    final eventId = await OfflineSyncQueue.instance.enqueueEvent(eventType, payload);

    // 2. If currently connected, transmit immediately
    if (_socket != null && (_state == SyncConnectionState.connected || _state == SyncConnectionState.synced)) {
      _send({
        'type': eventType,
        'eventId': eventId,
        'terminalCode': _terminalCode,
        'payload': payload,
      });
    }

    return eventId;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _heartbeatTimer?.cancel();
    _reconnectTimer?.cancel();
    _socket?.close();
    super.dispose();
  }
}
