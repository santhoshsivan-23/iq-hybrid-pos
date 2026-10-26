import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../constants/app_constants.dart';
import '../state/floor_plan_state.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'order_service.dart';
import 'terminal_service.dart';

/// A live order pushed from the backend when another terminal rings one up.
class OrderEvent {
  final int orderId;
  final String orderNumber;
  final int? terminalId;
  final String terminalName;

  /// Which kind of station rang it — 'Primary' or 'Sub', mirroring
  /// `terminals.terminal_type`.
  ///
  /// Null for an order placed before terminals existed, or by a caller with no
  /// terminal selected. Read by the header's notification list, which is about
  /// orders arriving from the floor: an order the counter rang itself is not
  /// news to the counter.
  final String? terminalType;

  final String orderType;

  /// The status that triggered this event (e.g. 'Completed', 'KitchenIn').
  /// Used by [ReceiptAutoPrint] to detect when an order is fully paid.
  final String orderStatus;

  /// Whether the originating terminal has receipt printing enabled.
  /// Forwarded from the backend `print_receipt` column so the Primary Terminal
  /// can decide whether to print a customer receipt without an extra DB lookup.
  final bool printReceipt;

  /// The dine-in table this order is for, when it has one.
  ///
  /// Carried alongside the name because that is what screens actually key on —
  /// two floors may both have a "Table 1", and refreshing the wrong one is
  /// indistinguishable from not refreshing at all.
  final int? tableId;

  final String? tableName;
  final String? customerName;
  final String? username;
  final int itemCount;
  final double grandTotal;
  final DateTime receivedAt;

  const OrderEvent({
    required this.orderId,
    required this.orderNumber,
    required this.terminalId,
    required this.terminalName,
    required this.terminalType,
    required this.orderType,
    required this.orderStatus,
    this.printReceipt = true,
    required this.tableId,
    required this.tableName,
    required this.customerName,
    required this.username,
    required this.itemCount,
    required this.grandTotal,
    required this.receivedAt,
  });

  bool get isDineIn => orderType == 'DineIn';

  /// Whether the order is fully completed (paid/closed).
  bool get isCompleted => orderStatus == 'Completed';

  /// Whether a Sub terminal — a waiter's handheld — rang this order.
  ///
  /// Case-insensitive so a backend returning 'sub' or 'SUB' is still
  /// recognized — the column is an enum on MySQL but free text on Firestore.
  bool get isFromSubTerminal {
    if (terminalType != null) {
      final t = terminalType!.toLowerCase().trim();
      if (t == 'sub' || t == 'subterminal' || t == 'sub_terminal' || t.contains('sub')) {
        return true;
      }
    }
    final n = terminalName.toLowerCase().trim();
    return n.contains('sub') || n.contains('handheld') || n.contains('waiter');
  }

  /// Whether Smart Ordering placed this order directly from the diner portal.
  bool get isSmartOrdering {
    if (terminalType != null) {
      final t = terminalType!.toLowerCase().trim();
      if (t.contains('smart') || t.contains('portal') || t.contains('web')) {
        return true;
      }
    }
    final n = terminalName.toLowerCase().trim();
    return n.contains('smart') || n.contains('portal') || n.contains('diner') || n.contains('customer');
  }

  /// True when the order did not originate on this machine or [localTerminalId].
  ///
  /// Broader than [isFromSubTerminal]: catches Smart Ordering, a second
  /// Primary, or any future station type. Used by auto-print and notification
  /// services that must react to *every* external order, not just Sub ones.
  bool isExternalOrder([int? localTerminalId]) {
    if (OrderService.instance.wasLocallyPlaced(orderId)) return false;
    if (isFromSubTerminal || isSmartOrdering) return true;
    if (terminalId != null && localTerminalId != null) {
      return terminalId != localTerminalId;
    }
    if (terminalType != null &&
        (terminalType!.toLowerCase().contains('primary') ||
            terminalType!.toLowerCase() == 'main')) {
      if (terminalId != null && localTerminalId != null) {
        return terminalId != localTerminalId;
      }
      return false;
    }
    return true;
  }

  /// "Table 4" for dine-in, the customer's name for a quick sale, and the
  /// order number when neither is known — always something to show.
  String get subjectLabel {
    if (isDineIn && (tableName?.isNotEmpty ?? false)) return tableName!;
    if (customerName?.isNotEmpty ?? false) return customerName!;
    return orderNumber;
  }

  factory OrderEvent.fromJson(Map<String, dynamic> json) {
    // parse print_receipt — backend sends bool or int 0/1
    bool parsePR(dynamic v) {
      if (v == null) return true;
      if (v is bool) return v;
      return v != 0;
    }

    final idVal = json['order_id'] ?? json['orderId'] ?? json['id'];
    final tIdVal = json['terminal_id'] ?? json['terminalId'];
    final tblIdVal = json['table_id'] ?? json['tableId'];
    final tType = (json['terminal_type'] ?? json['terminalType'])?.toString();
    final isSub = tType != null &&
        (tType.toLowerCase().trim() == 'sub' ||
            tType.toLowerCase().trim() == 'subterminal' ||
            tType.toLowerCase().contains('sub'));
    final rawTerminalName = (json['terminal_name'] ?? json['terminalName'])?.toString();

    final hasTable = tblIdVal != null && tblIdVal.toString().trim().isNotEmpty && tblIdVal.toString() != '0';
    final isSmart = (rawTerminalName != null && rawTerminalName.toLowerCase().contains('smart')) ||
        (tType != null && tType.toLowerCase().contains('smart')) ||
        (hasTable && tIdVal == null && !isSub);

    final defaultTerminalName = isSub
        ? 'Subterminal'
        : (isSmart ? 'Smart Ordering' : 'Unknown terminal');
    final effectiveTerminalType = tType ?? (isSub ? 'Sub' : (isSmart ? 'SmartOrdering' : null));

    // Determine orderType: If table_id is provided, it is DineIn even if order_type was omitted!
    String resolvedOrderType = (json['order_type'] ?? json['orderType'])?.toString() ?? '';
    if (resolvedOrderType.isEmpty) {
      resolvedOrderType = hasTable ? 'DineIn' : 'QuickSale';
    }

    // Resolve robust order ID (handle string doc IDs and order numbers)
    int resolvedOrderId = AppConstants.parseInt(idVal);
    if (resolvedOrderId <= 0) {
      resolvedOrderId = int.tryParse(json['order_number']?.toString() ?? '') ??
          int.tryParse(json['orderNumber']?.toString() ?? '') ??
          ((idVal?.toString().hashCode.abs() ?? 0) % 1000000);
    }
    if (resolvedOrderId <= 0) {
      resolvedOrderId = (DateTime.now().millisecondsSinceEpoch % 1000000);
    }

    // Resolve robust table ID
    int? resolvedTableId;
    if (hasTable) {
      resolvedTableId = int.tryParse(tblIdVal.toString()) ??
          ((tblIdVal.toString().hashCode.abs() % 900000) + 100000);
    }

    // Resolve robust table name
    String? resolvedTableName = (json['table_name'] ?? json['tableName'])?.toString();
    if (resolvedTableName == null || resolvedTableName.isEmpty) {
      final tblNum = (json['table_number'] ?? json['tableNumber'])?.toString();
      if (tblNum != null && tblNum.isNotEmpty) {
        resolvedTableName = tblNum.startsWith('Table') ? tblNum : 'Table $tblNum';
      } else if (resolvedTableId != null && resolvedTableId > 0) {
        resolvedTableName = 'Table $resolvedTableId';
      }
    }

    // Resolve item count
    int resolvedItemCount = AppConstants.parseInt(json['item_count'] ?? json['itemCount']);
    if (resolvedItemCount <= 0 && json['items'] is List) {
      final itemsList = json['items'] as List;
      resolvedItemCount = itemsList.fold<int>(0, (total, i) {
        if (i is Map) {
          final q = AppConstants.parseInt(i['quantity'] ?? i['qty'], 1);
          return total + (q > 0 ? q : 1);
        }
        return total + 1;
      });
    }

    return OrderEvent(
      orderId: resolvedOrderId,
      orderNumber: (json['order_number'] ?? json['orderNumber'])?.toString() ?? 'ORD-$resolvedOrderId',
      terminalId: tIdVal == null
          ? null
          : AppConstants.parseInt(tIdVal),
      terminalName: (rawTerminalName != null && rawTerminalName.trim().isNotEmpty)
          ? rawTerminalName
          : defaultTerminalName,
      terminalType: effectiveTerminalType,
      orderType: resolvedOrderType,
      orderStatus: (json['order_status'] ?? json['orderStatus'])?.toString() ?? '',
      printReceipt: parsePR(json['print_receipt'] ?? json['printReceipt']),
      tableId: resolvedTableId,
      tableName: resolvedTableName,
      customerName: (json['customer_name'] ?? json['customerName'])?.toString(),
      username: json['username']?.toString(),
      itemCount: resolvedItemCount,
      grandTotal: AppConstants.parseDouble(json['grand_total'] ?? json['grandTotal']),
      receivedAt: DateTime.now(),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  KITCHEN TICKET EVENT
//  Represents a push from the backend's kitchen_ticket_* events.
//  Lifecycle is independent of POS order_status.
// ─────────────────────────────────────────────────────────────

class KitchenTicketEvent {
  final int ticketId;
  final int orderId;
  final String orderNumber;
  final String orderType;      // 'DineIn' | 'QuickSale'
  final int? tableId;
  final String? tableName;
  final String? customerName;

  /// 'KitchenIn' | 'Ready' | 'Closed'
  final String kitchenTicketStatus;
  final DateTime receivedAt;

  const KitchenTicketEvent({
    required this.ticketId,
    required this.orderId,
    required this.orderNumber,
    required this.orderType,
    required this.tableId,
    required this.tableName,
    required this.customerName,
    required this.kitchenTicketStatus,
    required this.receivedAt,
  });

  bool get isDineIn => orderType == 'DineIn';
  String get status => kitchenTicketStatus;

  factory KitchenTicketEvent.fromJson(Map<String, dynamic> json) {
    final tktId = json['ticket_id'] ?? json['ticketId'] ?? json['id'];
    final ordId = json['order_id'] ?? json['orderId'];
    final tblId = json['table_id'] ?? json['tableId'];

    return KitchenTicketEvent(
      ticketId:             AppConstants.parseInt(tktId),
      orderId:              AppConstants.parseInt(ordId),
      orderNumber:          (json['order_number'] ?? json['orderNumber'])?.toString() ?? '',
      orderType:            (json['order_type'] ?? json['orderType'])?.toString() ?? 'QuickSale',
      tableId:              tblId == null
                              ? null
                              : AppConstants.parseInt(tblId),
      tableName:            (json['table_name'] ?? json['tableName'])?.toString(),
      customerName:         (json['customer_name'] ?? json['customerName'])?.toString(),
      kitchenTicketStatus:  (json['kitchen_ticket_status'] ?? json['kitchenTicketStatus'])?.toString() ?? 'KitchenIn',
      receivedAt:           DateTime.now(),
    );
  }
}

/// Keeps one authenticated Socket.IO connection open for the whole app.
///
/// Only the Primary terminal acts on the order stream, but every terminal
/// connects: the connection is also how a Sub terminal will receive future
/// broadcasts, and joining is cheap. Filtering happens where the events are
/// consumed rather than here, so the stream stays a faithful mirror of what
/// the business is doing.
class SocketService {
  SocketService._();
  static final SocketService instance = SocketService._();

  io.Socket? _socket;

  // ── FloorPlanState subscriptions ─────────────────────
  // Subscriptions that forward live table/order events into in-memory state.
  // Stored here so they can be cancelled if the socket is rebuilt.
  StreamSubscription<Map<String, dynamic>>? _tableUpdateSub;
  StreamSubscription<OrderEvent>? _orderChangedFloorSub;
  // ─────────────────────────────────────────────────────

  // ── Firebase real-time stream subscriptions ──────────
  StreamSubscription? _fbOrdersSub;
  StreamSubscription? _fbTicketsSub;
  StreamSubscription? _fbTablesSub;
  StreamSubscription? _fbTerminalsSub;
  // ─────────────────────────────────────────────────────

  final _orderCreatedCtrl = StreamController<OrderEvent>.broadcast();
  final _orderChangedCtrl = StreamController<OrderEvent>.broadcast();
  final _connectionCtrl   = StreamController<bool>.broadcast();

  // ── Kitchen-ticket & Table streams ───────────────────────
  // Additive — the existing order streams above are untouched.
  final _ticketCreatedCtrl = StreamController<KitchenTicketEvent>.broadcast();
  final _ticketUpdatedCtrl = StreamController<KitchenTicketEvent>.broadcast();
  final _ticketReadyCtrl   = StreamController<KitchenTicketEvent>.broadcast();
  final _ticketClosedCtrl  = StreamController<KitchenTicketEvent>.broadcast();
  final _tableUpdatedCtrl  = StreamController<Map<String, dynamic>>.broadcast();

  // Terminal-level config changes (e.g. print_receipt toggled by the operator).
  final _terminalUpdatedCtrl = StreamController<Map<String, dynamic>>.broadcast();

  /// Orders rung up elsewhere in the business. Events from this device's own
  /// terminal are filtered out — the screen that placed the order already knows.
  Stream<OrderEvent> get onOrderCreated => _orderCreatedCtrl.stream;

  @visibleForTesting
  void emitOrderCreated(OrderEvent event) => _orderCreatedCtrl.add(event);

  /// Every order write in the business: new orders and additions to an already
  /// open one, this terminal's included.
  ///
  /// Separate from [onOrderCreated] because the two answer different questions.
  /// That one asks "should I announce this to the cashier", which is why it
  /// drops your own orders and updates. This one asks "is the list on screen
  /// still true", and the answer is no for a second round of drinks sent to a
  /// table just as much as for a brand-new ticket. Refetching after your own
  /// write is harmless; missing someone else's is a stale board.
  Stream<OrderEvent> get onOrderChanged => _orderChangedCtrl.stream;

  /// Connection state, for the header's live/offline indicator.
  Stream<bool> get onConnectionChange => _connectionCtrl.stream;

  /// Real-time table status updates (Reserved, Available, etc.)
  Stream<Map<String, dynamic>> get onTableUpdated => _tableUpdatedCtrl.stream;

  /// Terminal config changes — e.g. print_receipt toggled on another station.
  Stream<Map<String, dynamic>> get onTerminalUpdated => _terminalUpdatedCtrl.stream;

  // ── Kitchen-ticket streams ────────────────────────────────

  /// A new kitchen ticket was created (fired immediately after an order is
  /// placed). The ticket starts at KitchenIn status.
  Stream<KitchenTicketEvent> get onTicketCreated => _ticketCreatedCtrl.stream;

  /// A kitchen ticket was updated with item changes, quantity reductions, or voids.
  Stream<KitchenTicketEvent> get onTicketUpdated => _ticketUpdatedCtrl.stream;

  /// Kitchen staff tapped Ready — the ticket moved KitchenIn → Ready.
  Stream<KitchenTicketEvent> get onTicketReady => _ticketReadyCtrl.stream;

  /// Kitchen staff closed the ticket — remove it from all KDS/ODS boards.
  Stream<KitchenTicketEvent> get onTicketClosed => _ticketClosedCtrl.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  // ── Deduplication tracking ──────────────────────────────────
  final Map<String, DateTime> _recentlyHandledOrderKeys = <String, DateTime>{};

  bool _isDuplicateEvent(String key) {
    final now = DateTime.now();
    _recentlyHandledOrderKeys.removeWhere((_, time) => now.difference(time).inSeconds > 30);
    final last = _recentlyHandledOrderKeys[key];
    if (last != null && now.difference(last).inSeconds < 15) {
      return true;
    }
    return false;
  }

  void _recordEventHandled(String key) {
    _recentlyHandledOrderKeys[key] = DateTime.now();
  }

  /// Opens the connection using the stored session. Safe to call more than
  /// once; a second call while already connected is a no-op.
  Future<void> connect() async {
    await disconnect();

    // Ensure FloorPlanState listens to all live order changes
    await _orderChangedFloorSub?.cancel();
    _orderChangedFloorSub = _orderChangedCtrl.stream.listen((event) {
      FloorPlanState.instance.handleLiveOrderEvent(event);
    });

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      await _connectFirebase();
      // Also establish Socket.IO connection to receive events from pos_backend (e.g. Subterminal app)
      unawaited(_connectSocketIo());
      return;
    }

    await _connectSocketIo();
  }

  Future<void> _connectSocketIo() async {
    if (_socket != null && _socket!.connected) return;

    final token = await AuthService.instance.getToken();
    final terminal = TerminalService.instance.current;

    final socket = io.io(
      AppConstants.baseUrl,
      io.OptionBuilder()
          // Allow WebSocket with HTTP long-polling as a fallback.
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .enableReconnection()
          .setReconnectionDelay(500)
          .setReconnectionDelayMax(2000)
          .setExtraHeaders({
            'ngrok-skip-browser-warning': 'true',
            'bypass-tunnel-reminder': 'true',
          })
          .setAuth({
            if (token != null && token.isNotEmpty) 'token': token,
            if (terminal != null)
              'terminal': {
                'id': terminal.id,
                'name': terminal.terminalName,
                'type': terminal.terminalType,
              },
          })
          .build(),
    );

    socket.onConnect((_) {
      _connected = true;
      _connectionCtrl.add(true);
      final current = TerminalService.instance.current;
      if (current != null) {
        socket.emit('terminal.register', {
          'id': current.id,
          'name': current.terminalName,
          'type': current.terminalType,
        });
      }
      debugPrint('[SocketService] Connected to Socket.IO at ${AppConstants.baseUrl}');
    });

    socket.onDisconnect((reason) {
      if (!AppConstants.useFirebaseBackend) {
        _connected = false;
        _connectionCtrl.add(false);
      }
      debugPrint('[SocketService] Socket.IO disconnected ($reason)');
    });

    socket.onConnectError((err) {
      if (!AppConstants.useFirebaseBackend) {
        _connected = false;
        _connectionCtrl.add(false);
      }
      debugPrint('[SocketService] Socket.IO connect error: $err');
    });

    socket.on('order.created', (data) {
      final event = _parseOrder(data);
      if (event == null) return;

      _orderChangedCtrl.add(event);

      final dedupeKey = '${event.orderId}:${event.orderStatus}:${event.itemCount}';
      if (_isDuplicateEvent(dedupeKey)) return;

      final mine = TerminalService.instance.current?.id;
      if (mine != null && event.terminalId == mine && !event.isFromSubTerminal && !event.isSmartOrdering) return;
      if (OrderService.instance.wasLocallyPlaced(event.orderId)) return;

      _recordEventHandled(dedupeKey);
      _orderCreatedCtrl.add(event);

      // If operating in Firebase mode, sync external order into Firestore so all devices stay in sync
      if (AppConstants.useFirebaseBackend && data is Map) {
        unawaited(OrderService.instance.syncExternalOrderToFirebase(
          event,
          Map<String, dynamic>.from(data),
        ));
      }
    });

    socket.on('order.updated', (data) {
      final event = _parseOrder(data);
      if (event == null) return;

      _orderChangedCtrl.add(event);

      final dedupeKey = '${event.orderId}:${event.orderStatus}:${event.itemCount}';
      if (_isDuplicateEvent(dedupeKey)) return;

      final mine = TerminalService.instance.current?.id;
      if (mine != null && event.terminalId == mine && !event.isFromSubTerminal && !event.isSmartOrdering) return;
      if (OrderService.instance.wasLocallyPlaced(event.orderId)) return;

      _recordEventHandled(dedupeKey);
      _orderCreatedCtrl.add(event);

      if (AppConstants.useFirebaseBackend && data is Map) {
        unawaited(OrderService.instance.syncExternalOrderToFirebase(
          event,
          Map<String, dynamic>.from(data),
        ));
      }
    });

    socket.on('order.completed', (data) {
      final event = _parseOrder(data);
      if (event == null) return;

      _orderChangedCtrl.add(event);

      final dedupeKey = '${event.orderId}:${event.orderStatus}:${event.itemCount}';
      if (_isDuplicateEvent(dedupeKey)) return;

      final mine = TerminalService.instance.current?.id;
      if (mine != null && event.terminalId == mine && !event.isFromSubTerminal && !event.isSmartOrdering) return;
      if (OrderService.instance.wasLocallyPlaced(event.orderId)) return;

      _recordEventHandled(dedupeKey);
      _orderCreatedCtrl.add(event);

      if (AppConstants.useFirebaseBackend && data is Map) {
        unawaited(OrderService.instance.syncExternalOrderToFirebase(
          event,
          Map<String, dynamic>.from(data),
        ));
      }
    });

    socket.on('kitchen_ticket_created', (data) {
      final event = _parseTicket(data);
      if (event != null) _ticketCreatedCtrl.add(event);
    });

    socket.on('kitchen_ticket_updated', (data) {
      final event = _parseTicket(data);
      if (event != null) _ticketUpdatedCtrl.add(event);
    });

    socket.on('kitchen_ticket_ready', (data) {
      final event = _parseTicket(data);
      if (event != null) _ticketReadyCtrl.add(event);
    });

    socket.on('kitchen_ticket_closed', (data) {
      final event = _parseTicket(data);
      if (event != null) _ticketClosedCtrl.add(event);
    });

    socket.on('table.updated', (data) {
      if (data is Map) {
        final payload = Map<String, dynamic>.from(data);
        _tableUpdatedCtrl.add(payload);
        FloorPlanState.instance.handleLiveTableUpdate(payload);
      }
    });

    socket.on('terminal.updated', (data) {
      if (data is Map) {
        _terminalUpdatedCtrl.add(Map<String, dynamic>.from(data));
      }
    });

    _socket = socket;
  }

  /// Decodes a broadcast payload, or null when it is not the map we expect.
  static OrderEvent? _parseOrder(dynamic data) {
    if (data is! Map) return null;
    return OrderEvent.fromJson(Map<String, dynamic>.from(data));
  }

  /// Decodes a kitchen-ticket broadcast payload.
  static KitchenTicketEvent? _parseTicket(dynamic data) {
    if (data is! Map) return null;
    return KitchenTicketEvent.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> disconnect() async {
    // Cancel FloorPlanState subscriptions first
    await _tableUpdateSub?.cancel();
    await _orderChangedFloorSub?.cancel();
    _tableUpdateSub = null;
    _orderChangedFloorSub = null;

    // Cancel Firebase snapshot listeners
    await _fbOrdersSub?.cancel();
    _fbOrdersSub = null;
    await _fbTicketsSub?.cancel();
    _fbTicketsSub = null;
    await _fbTablesSub?.cancel();
    _fbTablesSub = null;
    await _fbTerminalsSub?.cancel();
    _fbTerminalsSub = null;

    final socket = _socket;
    if (socket != null) {
      socket.clearListeners();
      socket.dispose();
      _socket = null;
    }

    if (_connected) {
      _connected = false;
      _connectionCtrl.add(false);
    }
  }

  /// Connects directly to Cloud Firestore real-time snapshot streams
  /// when Firebase backend is enabled.
  Future<void> _connectFirebase() async {
    final user = await AuthService.instance.getStoredUser();
    final businessId = user?.businessId.trim() ?? '';
    final effectiveBusinessId = businessId.isEmpty ? '100' : businessId;
    final firestore = PosFirebaseService.instance.firestore;

    // Gate: orders written before connectTime are part of the initial Firestore
    // snapshot backfill and must NOT be forwarded to _orderCreatedCtrl — doing
    // so would flood the notification bell with yesterday's orders and trigger
    // auto-print for tickets already on paper.
    final connectTime = DateTime.now().subtract(const Duration(seconds: 15));
    bool initialOrderSnapshotDone = false;

    // 1. Orders collection real-time stream
    _fbOrdersSub = firestore
        .collection('businesses')
        .doc(effectiveBusinessId)
        .collection('orders')
        .snapshots()
        .listen((snapshot) {
      _connected = true;
      _connectionCtrl.add(true);

      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (data == null) continue;
        final docId = change.doc.id;
        final event = OrderEvent.fromJson({
          ...data,
          'order_id': data['id'] ?? data['order_id'] ?? (int.tryParse(docId) ?? (docId.hashCode.abs() % 1000000)),
          'doc_id': docId,
        });

        // Always update order changes stream (for floor plan table status and open cart)
        _orderChangedCtrl.add(event);

        // Skip historical documents that arrive as 'added' in the very first snapshot
        if (!initialOrderSnapshotDone && change.type == DocumentChangeType.added) {
          final updatedAtRaw = data['updated_at'] ?? data['updatedAt'] ?? data['created_at'] ?? data['createdAt'];
          DateTime? updatedAt;
          if (updatedAtRaw is Timestamp) {
            updatedAt = updatedAtRaw.toDate();
          } else if (updatedAtRaw is String) {
            updatedAt = DateTime.tryParse(updatedAtRaw);
          }
          if (updatedAt != null && updatedAt.isBefore(connectTime)) continue;
          if (updatedAt == null) continue; // No timestamp on initial snapshot → historical
        }

        if (change.type == DocumentChangeType.added || change.type == DocumentChangeType.modified) {
          final isLocallyPlaced = OrderService.instance.wasLocallyPlaced(event.orderId);
          if (isLocallyPlaced) continue;

          final mine = TerminalService.instance.current?.id;
          if (mine != null && event.terminalId == mine && !event.isFromSubTerminal && !event.isSmartOrdering) {
            continue;
          }

          final dedupeKey = '${event.orderId}:${event.orderStatus}:${event.itemCount}';
          if (_isDuplicateEvent(dedupeKey)) continue;

          _recordEventHandled(dedupeKey);
          _orderCreatedCtrl.add(event);

          // If this is a Smart Ordering order with active status, automatically ensure a kitchen ticket exists!
          if (event.isSmartOrdering &&
              (event.orderStatus == 'Placed' || event.orderStatus == 'Processing' || event.orderStatus == 'KitchenIn')) {
            unawaited(OrderService.instance.ensureKitchenTicketForOrder(
              businessId: effectiveBusinessId,
              orderData: {
                ...data,
                'id': event.orderId,
                'order_id': event.orderId,
                'order_number': event.orderNumber,
                'order_type': event.orderType,
                'table_id': event.tableId,
                'table_name': event.tableName,
                'customer_name': event.customerName,
                'terminal_name': event.terminalName,
                'terminal_type': event.terminalType,
              },
            ));
          }
        }
      }
      initialOrderSnapshotDone = true;
    }, onError: (err) {
      debugPrint('[SocketService-Firebase] orders snapshot error: $err');
      _connected = false;
      _connectionCtrl.add(false);
      // Auto-reconnect after brief delay
      Future.delayed(const Duration(seconds: 4), () {
        if (!_connected) _connectFirebase();
      });
    });

    // 2. Kitchen tickets real-time stream
    _fbTicketsSub = firestore
        .collection('businesses')
        .doc(effectiveBusinessId)
        .collection('kitchen_tickets')
        .snapshots()
        .listen((snapshot) {
      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (data == null) continue;
        final event = KitchenTicketEvent.fromJson({
          ...data,
          'ticket_id': data['ticket_id'] ?? (int.tryParse(change.doc.id) ?? (change.doc.id.hashCode.abs() % 1000000)),
        });

        if (change.type == DocumentChangeType.added) {
          _ticketCreatedCtrl.add(event);
        } else if (change.type == DocumentChangeType.modified) {
          if (event.kitchenTicketStatus == 'Ready') {
            _ticketReadyCtrl.add(event);
          } else if (event.kitchenTicketStatus == 'Closed') {
            _ticketClosedCtrl.add(event);
          } else {
            _ticketUpdatedCtrl.add(event);
          }
        }
      }
    }, onError: (err) {
      debugPrint('[SocketService-Firebase] tickets snapshot error: $err');
    });

    // 3. Tables real-time stream
    _fbTablesSub = firestore
        .collection('businesses')
        .doc(effectiveBusinessId)
        .collection('tables')
        .snapshots()
        .listen((snapshot) {
      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (data == null) continue;
        final docId = change.doc.id;
        final payload = {
          ...data,
          'id': data['id'] ?? (int.tryParse(docId) ?? ((docId.hashCode.abs() % 900000) + 100000)),
          'doc_id': docId,
        };
        _tableUpdatedCtrl.add(payload);
        FloorPlanState.instance.handleLiveTableUpdate(payload);
      }
    }, onError: (err) {
      debugPrint('[SocketService-Firebase] tables snapshot error: $err');
    });

    // 4. Terminals real-time stream
    _fbTerminalsSub = firestore
        .collection('businesses')
        .doc(effectiveBusinessId)
        .collection('terminals')
        .snapshots()
        .listen((snapshot) {
      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (data == null) continue;
        final docId = change.doc.id;
        final payload = {
          ...data,
          'id': data['id'] ?? (int.tryParse(docId) ?? ((docId.hashCode.abs() % 900000) + 100000)),
        };
        _terminalUpdatedCtrl.add(payload);
      }
    }, onError: (err) {
      debugPrint('[SocketService-Firebase] terminals snapshot error: $err');
    });

    _connected = true;
    _connectionCtrl.add(true);
  }
}
