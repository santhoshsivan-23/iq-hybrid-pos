import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../../constants/app_constants.dart';
import '../../data/database_service.dart';
import '../../state/floor_plan_state.dart';
import '../../state/product_catalog.dart';
import '../notification_sound.dart';
import '../socket_service.dart';
import '../terminal_service.dart';
import 'local_sync_server.dart';
import 'peer_sync_service.dart';

/// Connection state for an individual peer connection.
enum PeerConnectionState {
  connecting,
  connected,
  disconnected,
}

/// Active outbound peer WebSocket connection holder.
class OutboundPeerConnection {
  final String peerIp;
  final int port;
  WebSocket? socket;
  Timer? heartbeatTimer;
  PeerConnectionState state;
  String terminalCode;
  String terminalName;
  DateTime connectedAt;

  OutboundPeerConnection({
    required this.peerIp,
    required this.port,
    this.socket,
    this.state = PeerConnectionState.connecting,
    this.terminalCode = 'POS-PEER',
    this.terminalName = 'Peer POS',
    DateTime? connectedAt,
  }) : connectedAt = connectedAt ?? DateTime.now();

  void dispose() {
    heartbeatTimer?.cancel();
    socket?.close();
    socket = null;
    state = PeerConnectionState.disconnected;
  }
}

/// Continuous Real-Time Peer Mesh Synchronization Service.
///
/// Automatically discovers other POS terminals on the local network (Wi-Fi / LAN / Hotspot),
/// maintains persistent bi-directional WebSocket connections, synchronizes all database changes,
/// and feeds reactive streams so that Kitchen In, ODS, Dine-In, and Quick Sale boards
/// update immediately across all connected devices.
class PeerMeshSyncService extends ChangeNotifier {
  PeerMeshSyncService._();
  static final PeerMeshSyncService instance = PeerMeshSyncService._();

  static const int defaultWsPort = 8080;
  static const int defaultDiscoveryPort = 8888;
  static const String prefDeviceId = 'pref_pos_sync_device_id';

  String _deviceId = '';
  String get deviceId => _deviceId;

  final Map<String, OutboundPeerConnection> _outboundPeers = {};
  Timer? _discoveryLoopTimer;
  bool _isRunning = false;
  bool get isRunning => _isRunning;

  int get outboundConnectedCount =>
      _outboundPeers.values.where((p) => p.state == PeerConnectionState.connected).length;

  int get totalPeerCount {
    final inboundIps = LocalSyncServer.instance.clients.map((c) => c.remoteAddress).toSet();
    final outboundIps = _outboundPeers.entries
        .where((e) => e.value.state == PeerConnectionState.connected)
        .map((e) => e.key)
        .toSet();
    return inboundIps.union(outboundIps).length;
  }

  /// Initializes the service and starts continuous discovery loop.
  Future<void> start() async {
    if (_isRunning) return;
    _isRunning = true;

    final prefs = await SharedPreferences.getInstance();
    _deviceId = prefs.getString(prefDeviceId) ?? '';
    if (_deviceId.isEmpty) {
      _deviceId = _generateUuid();
      await prefs.setString(prefDeviceId, _deviceId);
    }

    debugPrint('[PeerMeshSyncService] 🚀 Starting Peer Mesh Sync (Device ID: $_deviceId)');

    // Start discovery and connect to peers immediately
    await connectToPeers();

    // Periodic discovery check every 8 seconds to find new devices joining the network
    _discoveryLoopTimer?.cancel();
    _discoveryLoopTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (_isRunning && LocalSyncServer.instance.isSyncEnabled) {
        connectToPeers(silent: true);
      }
    });

    notifyListeners();
  }

  /// Discovers and connects to all active POS peers on the local network.
  Future<void> connectToPeers({bool silent = false}) async {
    if (!LocalSyncServer.instance.isSyncEnabled) return;

    try {
      final myIps = await PeerSyncService.instance.getLocalIpAddresses();
      final peerIps = await PeerSyncService.instance.discoverPeerIps(
        timeout: const Duration(milliseconds: 1500),
      );

      for (final ip in peerIps) {
        if (myIps.contains(ip) || ip == '127.0.0.1') continue;

        // If not already connected or connecting, establish connection
        final existing = _outboundPeers[ip];
        if (existing == null || existing.state == PeerConnectionState.disconnected) {
          _connectToPeer(ip, defaultWsPort);
        }
      }
    } catch (e) {
      if (!silent) {
        debugPrint('[PeerMeshSyncService] Peer connection scan error: $e');
      }
    }
  }

  /// Connects an outbound WebSocket client to a peer POS server.
  Future<void> _connectToPeer(String peerIp, int port) async {
    final existing = _outboundPeers[peerIp];
    if (existing != null && existing.state == PeerConnectionState.connected) {
      return;
    }

    final peerConn = OutboundPeerConnection(peerIp: peerIp, port: port);
    _outboundPeers[peerIp] = peerConn;
    peerConn.state = PeerConnectionState.connecting;
    notifyListeners();

    final wsUri = 'ws://$peerIp:$port/ws';
    debugPrint('[PeerMeshSyncService] 🔌 Establishing mesh connection to $wsUri...');

    try {
      final socket = await WebSocket.connect(wsUri).timeout(const Duration(seconds: 4));
      peerConn.socket = socket;
      peerConn.state = PeerConnectionState.connected;
      peerConn.connectedAt = DateTime.now();

      debugPrint('[PeerMeshSyncService] ✅ Mesh connection connected to peer at $peerIp');
      notifyListeners();

      // Start ping heartbeat
      _startPeerHeartbeat(peerConn);

      // Listen to peer incoming messages
      socket.listen(
        (data) => _handleInboundPeerMessage(peerConn, data),
        onDone: () => _handlePeerDisconnected(peerConn),
        onError: (err) {
          debugPrint('[PeerMeshSyncService] ⚠️ Peer socket error ($peerIp): $err');
          _handlePeerDisconnected(peerConn);
        },
      );

      // Send initial handshake
      final currentTerminal = TerminalService.instance.current;
      _sendToPeer(peerConn, {
        'type': 'HANDSHAKE',
        'deviceId': _deviceId,
        'terminalCode': currentTerminal?.terminalCode ?? 'POS-NODE',
        'payload': {
          'device_id': _deviceId,
          'terminal_code': currentTerminal?.terminalCode ?? 'POS-NODE',
          'terminal_name': currentTerminal?.terminalName ?? 'POS Device',
        },
      });
    } catch (e) {
      debugPrint('[PeerMeshSyncService] Failed to connect to peer $peerIp: $e');
      peerConn.dispose();
      notifyListeners();
    }
  }

  void _startPeerHeartbeat(OutboundPeerConnection conn) {
    conn.heartbeatTimer?.cancel();
    conn.heartbeatTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (conn.state == PeerConnectionState.connected && conn.socket != null) {
        _sendToPeer(conn, {
          'type': 'SYNC_PING',
          'deviceId': _deviceId,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
      }
    });
  }

  void _handlePeerDisconnected(OutboundPeerConnection conn) {
    debugPrint('[PeerMeshSyncService] 🔌 Peer disconnected: ${conn.peerIp}');
    conn.dispose();
    notifyListeners();
  }

  void _sendToPeer(OutboundPeerConnection conn, Map<String, dynamic> msg) {
    if (conn.socket != null && conn.state == PeerConnectionState.connected) {
      try {
        conn.socket!.add(jsonEncode(msg));
      } catch (e) {
        debugPrint('[PeerMeshSyncService] Error sending to peer ${conn.peerIp}: $e');
      }
    }
  }

  // ── Unified Inbound Message Processing ──────────────────────

  /// Ingests and processes an incoming message received from an outbound peer socket.
  Future<void> _handleInboundPeerMessage(OutboundPeerConnection conn, dynamic rawData) async {
    try {
      final text = rawData.toString();
      final message = jsonDecode(text) as Map<String, dynamic>;
      final eventType = message['type'] as String? ?? '';
      final eventId = message['eventId'] as String?;
      final originDeviceId = message['deviceId'] as String?;
      final payload = (message['payload'] as Map<String, dynamic>?) ?? {};

      // Ignore echoes from self
      if (originDeviceId != null && originDeviceId == _deviceId) {
        return;
      }

      if (eventType == 'SYNC_PING') {
        _sendToPeer(conn, {
          'type': 'SYNC_PONG',
          'deviceId': _deviceId,
          'serverTime': DateTime.now().millisecondsSinceEpoch,
        });
        return;
      }

      if (eventType == 'SYNC_PONG' || eventType == 'HANDSHAKE_ACK') {
        return;
      }

      if (eventType == 'ACK') {
        return;
      }

      // Ingest and apply event locally
      await ingestPeerEvent(
        eventType: eventType,
        eventId: eventId,
        originDeviceId: originDeviceId,
        payload: payload,
      );

      // Send ACK back
      if (eventId != null) {
        _sendToPeer(conn, {
          'type': 'ACK',
          'eventId': eventId,
          'status': 'SUCCESS',
        });
      }
    } catch (e) {
      debugPrint('[PeerMeshSyncService] Error handling inbound peer message: $e');
    }
  }

  /// Core database ingestion and reactive UI dispatch pipeline for all POS events.
  /// Shared by both [PeerMeshSyncService] and [LocalSyncServer].
  Future<void> ingestPeerEvent({
    required String eventType,
    String? eventId,
    String? originDeviceId,
    required Map<String, dynamic> payload,
  }) async {
    // 1. Idempotency check: skip already processed events
    if (eventId != null && await _isEventProcessed(eventId)) {
      debugPrint('[PeerMeshSyncService] ℹ️ Skipping duplicate event $eventId ($eventType)');
      return;
    }

    debugPrint('[PeerMeshSyncService] 📥 Processing inbound mesh event "$eventType" (ID: $eventId)');
    final db = DatabaseService.instance.db;

    try {
      switch (eventType) {
        case 'ORDER_CREATED':
        case 'ORDER_UPDATED':
          await _ingestOrderEvent(payload, eventType);
          break;

        case 'ORDER_STATUS_CHANGED':
          await _ingestOrderStatusChanged(payload);
          break;

        case 'KITCHEN_TICKET_UPDATED':
          await _ingestKitchenTicketUpdated(payload);
          break;

        case 'TABLE_STATUS_CHANGED':
          await _ingestTableStatusChanged(payload);
          break;

        case 'PRODUCT_CREATED':
        case 'PRODUCT_UPDATED':
        case 'PRODUCT_STOCK_CHANGED':
        case 'PRODUCT_DELETED':
          await _ingestProductEvent(eventType, payload);
          break;

        case 'CATEGORY_CREATED':
        case 'CATEGORY_UPDATED':
        case 'CATEGORY_DELETED':
          await _ingestCategoryEvent(eventType, payload);
          break;

        case 'FLOOR_CREATED':
        case 'FLOOR_UPDATED':
        case 'FLOOR_DELETED':
        case 'TABLE_CREATED':
        case 'TABLE_UPDATED':
        case 'TABLE_DELETED':
          await _ingestFloorTableEvent(eventType, payload);
          break;

        case 'SETTING_CHANGED':
          await _ingestSettingChanged(payload);
          break;

        case 'TERMINAL_CREATED':
        case 'TERMINAL_UPDATED':
          await _ingestTerminalEvent(eventType, payload);
          break;

        default:
          debugPrint('[PeerMeshSyncService] Unhandled event: $eventType');
      }

      // 2. Mark event as processed
      if (eventId != null) {
        await _markEventProcessed(eventId, eventType, originDeviceId ?? 'PEER');
      }
    } catch (e) {
      debugPrint('[PeerMeshSyncService] Ingest error for event $eventType: $e');
    }
  }

  // ── Specific Event Ingest Handlers ───────────────────────────

  Future<void> _ingestOrderEvent(Map<String, dynamic> payload, String eventType) async {
    final db = DatabaseService.instance.db;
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
    final terminalName = orderData['terminal_name'] as String? ?? 'Peer Terminal';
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
    final createdAt = (orderData['created_at'] as String?) ?? DateTime.now().toIso8601String();
    final updatedAt = DateTime.now().toIso8601String();

    int orderId = 0;

    // Check if table has active DineIn order or existing order number
    final existingOrders = await db.query(
      'orders',
      where: 'order_number = ?',
      whereArgs: [orderNumber],
      limit: 1,
    );

    if (existingOrders.isNotEmpty) {
      orderId = existingOrders.first['id'] as int;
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
          'order_status': orderStatus,
          'customer_name': customerName,
          'payment_method': paymentMethod,
          'updated_at': updatedAt,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );
      await db.delete('order_items', where: 'order_id = ?', whereArgs: [orderId]);
    } else {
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
        'created_at': createdAt,
        'updated_at': updatedAt,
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

    // Insert or update Kitchen Ticket
    final itemsJson = jsonEncode(items);
    final existingTicket = await db.query(
      'kitchen_tickets',
      where: 'order_id = ?',
      whereArgs: [orderId],
      limit: 1,
    );

    int ticketId = 0;
    if (existingTicket.isNotEmpty) {
      ticketId = existingTicket.first['id'] as int;
      await db.update(
        'kitchen_tickets',
        {
          'kitchen_ticket_status': 'KitchenIn',
          'items': itemsJson,
          'updated_at': updatedAt,
        },
        where: 'id = ?',
        whereArgs: [ticketId],
      );
    } else {
      ticketId = await db.insert('kitchen_tickets', {
        'order_id': orderId,
        'order_number': orderNumber,
        'order_type': orderType,
        'business_id': '100',
        'table_id': tableId,
        'table_name': tableName,
        'customer_name': customerName,
        'kitchen_ticket_status': 'KitchenIn',
        'items': itemsJson,
        'created_at': createdAt,
        'updated_at': updatedAt,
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

      FloorPlanState.instance.onTableOrderPlaced(
        tableId: tableId,
        orderId: orderId,
        orderNumber: orderNumber,
      );
    }

    // Play chime sound
    try {
      NotificationSound.instance.playNewOrder();
    } catch (_) {}

    // Dispatch to local reactive UI streams
    final orderEvent = OrderEvent(
      orderId: orderId,
      orderNumber: orderNumber,
      terminalId: terminalId,
      terminalName: terminalName,
      terminalType: terminalType,
      orderType: orderType,
      orderStatus: orderStatus,
      tableId: tableId,
      tableName: tableName,
      customerName: customerName,
      username: username,
      itemCount: items.length,
      grandTotal: grandTotal,
      receivedAt: DateTime.now(),
    );

    final ticketEvent = KitchenTicketEvent(
      ticketId: ticketId,
      orderId: orderId,
      orderNumber: orderNumber,
      orderType: orderType,
      tableId: tableId,
      tableName: tableName,
      customerName: customerName,
      kitchenTicketStatus: 'KitchenIn',
      receivedAt: DateTime.now(),
    );

    SocketService.instance.dispatchOrderCreated(orderEvent, isFromPeer: true);
    SocketService.instance.dispatchTicketCreated(ticketEvent);
  }

  Future<void> _ingestOrderStatusChanged(Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    final orderId = int.tryParse(payload['order_id'].toString()) ?? 0;
    final newStatus = payload['order_status'] as String? ?? 'Completed';
    final tableId = payload['table_id'] != null ? int.tryParse(payload['table_id'].toString()) : null;

    if (orderId <= 0) return;

    await db.update(
      'orders',
      {'order_status': newStatus, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [orderId],
    );

    // If completed or cancelled, free the table
    if (newStatus == 'Completed' || newStatus == 'Cancelled') {
      if (tableId != null) {
        await db.update('tables', {'status': 'Available'}, where: 'id = ?', whereArgs: [tableId]);
        FloorPlanState.instance.setTableStatus(tableId, 'Available');
      }
    }

    // Fetch order details and dispatch to UI
    final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
    if (rows.isNotEmpty) {
      final r = rows.first;
      final event = OrderEvent.fromJson(Map<String, dynamic>.from(r));
      SocketService.instance.dispatchOrderChanged(event);
    }
  }

  Future<void> _ingestKitchenTicketUpdated(Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    final ticketId = int.tryParse(payload['ticket_id'].toString()) ?? 0;
    final status = payload['status'] as String? ?? 'Ready';
    final orderId = int.tryParse(payload['order_id']?.toString() ?? '0') ?? 0;

    if (ticketId > 0) {
      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': status, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [ticketId],
      );
    } else if (orderId > 0) {
      await db.update(
        'kitchen_tickets',
        {'kitchen_ticket_status': status, 'updated_at': DateTime.now().toIso8601String()},
        where: 'order_id = ?',
        whereArgs: [orderId],
      );
    }

    final ticketRows = await db.query(
      'kitchen_tickets',
      where: ticketId > 0 ? 'id = ?' : 'order_id = ?',
      whereArgs: [ticketId > 0 ? ticketId : orderId],
      limit: 1,
    );

    if (ticketRows.isNotEmpty) {
      final r = ticketRows.first;
      final ticketEvent = KitchenTicketEvent(
        ticketId: r['id'] as int,
        orderId: r['order_id'] as int,
        orderNumber: r['order_number'] as String? ?? '',
        orderType: r['order_type'] as String? ?? 'QuickSale',
        tableId: r['table_id'] as int?,
        tableName: r['table_name'] as String?,
        customerName: r['customer_name'] as String?,
        kitchenTicketStatus: status,
        receivedAt: DateTime.now(),
      );

      if (status == 'Ready') {
        SocketService.instance.dispatchTicketReady(ticketEvent);
      } else if (status == 'Closed') {
        SocketService.instance.dispatchTicketClosed(ticketEvent);
      } else {
        SocketService.instance.dispatchTicketCreated(ticketEvent);
      }
    }
  }

  Future<void> _ingestTableStatusChanged(Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    final tableId = int.tryParse(payload['table_id'].toString());
    final status = payload['status'] as String?;

    if (tableId != null && status != null) {
      await db.update(
        'tables',
        {'status': status, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [tableId],
      );

      FloorPlanState.instance.setTableStatus(tableId, status);
      SocketService.instance.dispatchTableUpdated(payload);
    }
  }

  Future<void> _ingestProductEvent(String eventType, Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    if (eventType == 'PRODUCT_DELETED') {
      final id = int.tryParse(payload['id'].toString());
      if (id != null) {
        await db.delete('products', where: 'id = ?', whereArgs: [id]);
      }
    } else if (eventType == 'PRODUCT_STOCK_CHANGED') {
      final id = int.tryParse(payload['id'].toString());
      final stock = int.tryParse(payload['stock'].toString()) ?? 0;
      final stockStatus = payload['stock_status'] as String? ?? 'InStock';
      if (id != null) {
        await db.update(
          'products',
          {'stock': stock, 'stock_status': stockStatus},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    } else {
      // PRODUCT_CREATED / PRODUCT_UPDATED
      await db.insert('products', payload, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await ProductCatalog.instance.refresh();
  }

  Future<void> _ingestCategoryEvent(String eventType, Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    if (eventType == 'CATEGORY_DELETED') {
      final id = int.tryParse(payload['id'].toString());
      if (id != null) {
        await db.delete('categories', where: 'id = ?', whereArgs: [id]);
      }
    } else {
      await db.insert('categories', payload, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await ProductCatalog.instance.refresh();
  }

  Future<void> _ingestFloorTableEvent(String eventType, Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    if (eventType == 'FLOOR_DELETED') {
      final id = int.tryParse(payload['id'].toString());
      if (id != null) await db.delete('floors', where: 'id = ?', whereArgs: [id]);
    } else if (eventType.startsWith('FLOOR_')) {
      await db.insert('floors', payload, conflictAlgorithm: ConflictAlgorithm.replace);
    } else if (eventType == 'TABLE_DELETED') {
      final id = int.tryParse(payload['id'].toString());
      if (id != null) await db.delete('tables', where: 'id = ?', whereArgs: [id]);
    } else if (eventType.startsWith('TABLE_')) {
      await db.insert('tables', payload, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await FloorPlanState.instance.refresh();
  }

  Future<void> _ingestSettingChanged(Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    final key = payload['setting_key'] as String?;
    final value = payload['setting_value']?.toString();
    if (key != null && value != null) {
      await db.rawInsert(
        'INSERT OR REPLACE INTO settings (setting_key, setting_value) VALUES (?, ?)',
        [key, value],
      );
    }
  }

  Future<void> _ingestTerminalEvent(String eventType, Map<String, dynamic> payload) async {
    final db = DatabaseService.instance.db;
    await db.insert('terminals', payload, conflictAlgorithm: ConflictAlgorithm.replace);
    SocketService.instance.dispatchTerminalUpdated(payload);
  }

  // ── Unified Outbound Event Broadcast ─────────────────────────

  /// Transmits an event to ALL active peer POS devices on the local network
  /// (both outbound WebSocket client connections and inbound WebSocket server clients).
  void broadcastEvent(String eventType, Map<String, dynamic> payload) {
    if (!LocalSyncServer.instance.isSyncEnabled) return;

    final eventId = _generateUuid();
    final message = jsonEncode({
      'type': eventType,
      'eventId': eventId,
      'deviceId': _deviceId,
      'timestamp': DateTime.now().toIso8601String(),
      'payload': payload,
    });

    // 1. Send to all outbound connected peer servers
    for (final conn in _outboundPeers.values) {
      if (conn.state == PeerConnectionState.connected && conn.socket != null) {
        try {
          conn.socket!.add(message);
        } catch (e) {
          debugPrint('[PeerMeshSyncService] Outbound broadcast error to ${conn.peerIp}: $e');
        }
      }
    }

    // 2. Send to all inbound connected clients on local server
    for (final client in LocalSyncServer.instance.clients) {
      try {
        client.socket.add(message);
      } catch (e) {
        debugPrint('[PeerMeshSyncService] Inbound broadcast error to ${client.remoteAddress}: $e');
      }
    }

    // 3. Mark event as processed so this device ignores its own echo
    _markEventProcessed(eventId, eventType, _deviceId);
  }

  // ── Utilities ────────────────────────────────────────────────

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

  static String _generateUuid() {
    final rand = Random();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // v4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  void dispose() {
    _discoveryLoopTimer?.cancel();
    for (final p in _outboundPeers.values) {
      p.dispose();
    }
    _outboundPeers.clear();
    _isRunning = false;
    super.dispose();
  }
}
