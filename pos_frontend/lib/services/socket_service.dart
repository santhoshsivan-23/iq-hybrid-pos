import 'dart:async';
import '../constants/app_constants.dart';
import '../state/floor_plan_state.dart';

/// A live order pushed from another terminal (or sub-terminal) via local dispatch.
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
  final bool printReceipt;

  /// The dine-in table this order is for, when it has one.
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
  bool get isFromSubTerminal => terminalType == 'Sub';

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

    return OrderEvent(
      orderId: AppConstants.parseInt(json['order_id']),
      orderNumber: json['order_number']?.toString() ?? '',
      terminalId: json['terminal_id'] == null
          ? null
          : AppConstants.parseInt(json['terminal_id']),
      terminalName: json['terminal_name']?.toString() ?? 'Unknown terminal',
      terminalType: json['terminal_type']?.toString(),
      orderType: json['order_type']?.toString() ?? 'QuickSale',
      orderStatus: json['order_status']?.toString() ?? '',
      printReceipt: parsePR(json['print_receipt']),
      tableId: json['table_id'] == null
          ? null
          : AppConstants.parseInt(json['table_id']),
      tableName: json['table_name']?.toString(),
      customerName: json['customer_name']?.toString(),
      username: json['username']?.toString(),
      itemCount: AppConstants.parseInt(json['item_count']),
      grandTotal: AppConstants.parseDouble(json['grand_total']),
      receivedAt: DateTime.now(),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  KITCHEN TICKET EVENT
//  Represents a kitchen ticket state change pushed via local event bus.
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

  factory KitchenTicketEvent.fromJson(Map<String, dynamic> json) {
    return KitchenTicketEvent(
      ticketId:             AppConstants.parseInt(json['ticket_id']),
      orderId:              AppConstants.parseInt(json['order_id']),
      orderNumber:          json['order_number']?.toString() ?? '',
      orderType:            json['order_type']?.toString() ?? 'QuickSale',
      tableId:              json['table_id'] == null
                              ? null
                              : AppConstants.parseInt(json['table_id']),
      tableName:            json['table_name']?.toString(),
      customerName:         json['customer_name']?.toString(),
      kitchenTicketStatus:  json['kitchen_ticket_status']?.toString() ?? 'KitchenIn',
      receivedAt:           DateTime.now(),
    );
  }
}

/// Local in-memory event bus for real-time UI updates within a single device.
///
/// In offline single-device mode, the remote Socket.IO connection to an
/// external backend has been completely removed. All event dispatching is
/// 100% local — services write to SQLite and then call the appropriate
/// dispatch method here; all subscribed screens receive the update instantly
/// without any network round-trip.
///
/// The public API (streams, dispatchers, connect/disconnect) is preserved
/// identically so that every screen and service that subscribes to these
/// streams continues to work without modification.
class SocketService {
  SocketService._();
  static final SocketService instance = SocketService._();

  // ── FloorPlanState subscription ───────────────────────────────
  StreamSubscription<OrderEvent>? _orderChangedFloorSub;

  // ── In-memory event streams ───────────────────────────────────
  final _orderCreatedCtrl = StreamController<OrderEvent>.broadcast();
  final _orderChangedCtrl = StreamController<OrderEvent>.broadcast();
  final _connectionCtrl   = StreamController<bool>.broadcast();

  final _ticketCreatedCtrl = StreamController<KitchenTicketEvent>.broadcast();
  final _ticketReadyCtrl   = StreamController<KitchenTicketEvent>.broadcast();
  final _ticketClosedCtrl  = StreamController<KitchenTicketEvent>.broadcast();
  final _tableUpdatedCtrl  = StreamController<Map<String, dynamic>>.broadcast();
  final _terminalUpdatedCtrl = StreamController<Map<String, dynamic>>.broadcast();

  // ── Public stream getters (identical to original API) ─────────

  /// Orders rung up on this same device (from any terminal).
  Stream<OrderEvent> get onOrderCreated => _orderCreatedCtrl.stream;

  /// Every order write: new orders and additions to an already open one.
  Stream<OrderEvent> get onOrderChanged => _orderChangedCtrl.stream;

  /// Connection state — always true in offline mode once connect() is called.
  Stream<bool> get onConnectionChange => _connectionCtrl.stream;

  /// Real-time table status updates.
  Stream<Map<String, dynamic>> get onTableUpdated => _tableUpdatedCtrl.stream;

  /// Terminal config changes.
  Stream<Map<String, dynamic>> get onTerminalUpdated => _terminalUpdatedCtrl.stream;

  /// A new kitchen ticket was created (KitchenIn status).
  Stream<KitchenTicketEvent> get onTicketCreated => _ticketCreatedCtrl.stream;

  /// Kitchen staff tapped Ready — ticket moved KitchenIn → Ready.
  Stream<KitchenTicketEvent> get onTicketReady => _ticketReadyCtrl.stream;

  /// Kitchen staff closed the ticket.
  Stream<KitchenTicketEvent> get onTicketClosed => _ticketClosedCtrl.stream;

  // ── Public Dispatchers — local in-memory broadcast ────────────

  /// Pushes an order creation event to local streams.
  void dispatchOrderCreated(OrderEvent event, {bool isFromPeer = false}) {
    _orderChangedCtrl.add(event);
    _orderCreatedCtrl.add(event);
  }

  /// Pushes an order change / update event to local streams.
  void dispatchOrderChanged(OrderEvent event) {
    _orderChangedCtrl.add(event);
  }

  /// Pushes a kitchen ticket creation event (KitchenIn status) to local streams.
  void dispatchTicketCreated(KitchenTicketEvent event) {
    _ticketCreatedCtrl.add(event);
  }

  /// Pushes a ticket ready event to local streams (ODS / KDS).
  void dispatchTicketReady(KitchenTicketEvent event) {
    _ticketReadyCtrl.add(event);
  }

  /// Pushes a ticket closed event to local streams (ODS / KDS).
  void dispatchTicketClosed(KitchenTicketEvent event) {
    _ticketClosedCtrl.add(event);
  }

  /// Pushes a table status update event to local streams and FloorPlanState.
  void dispatchTableUpdated(Map<String, dynamic> payload) {
    _tableUpdatedCtrl.add(payload);
    FloorPlanState.instance.handleLiveTableUpdate(payload);
  }

  /// Pushes a terminal update event to local streams.
  void dispatchTerminalUpdated(Map<String, dynamic> payload) {
    _terminalUpdatedCtrl.add(payload);
  }

  bool _connected = false;
  bool get isConnected => _connected;

  /// Activates the local event bus.
  ///
  /// In offline mode there is no remote Socket.IO server to connect to.
  /// Calling this method marks the service as "connected" so that all
  /// subscribed screens treat the local event bus as active.
  Future<void> connect() async {
    if (_connected) return;
    _connected = true;
    _connectionCtrl.add(true);

    // Subscribe orderChanged → FloorPlanState so Dine-In table statuses
    // update instantly on every order event dispatched locally.
    await _orderChangedFloorSub?.cancel();
    _orderChangedFloorSub = _orderChangedCtrl.stream.listen((event) {
      FloorPlanState.instance.handleLiveOrderEvent(event);
    });
  }

  /// Deactivates the local event bus.
  Future<void> disconnect() async {
    await _orderChangedFloorSub?.cancel();
    _orderChangedFloorSub = null;

    if (_connected) {
      _connected = false;
      _connectionCtrl.add(false);
    }
  }
}
