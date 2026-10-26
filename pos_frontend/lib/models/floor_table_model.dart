class FloorModel {
  final int id;
  final String name;
  final int tableCount;
  final String? createdAt;
  final String? docId;

  FloorModel({
    required this.id,
    required this.name,
    this.tableCount = 0,
    this.createdAt,
    this.docId,
  });

  factory FloorModel.fromJson(Map<String, dynamic> json) {
    final rawDocId = (json['doc_id'] ?? json['docId'])?.toString();
    final rawId = json['id'] ?? rawDocId;
    int parsedId;
    if (rawId is int) {
      parsedId = rawId;
    } else if (rawId != null && int.tryParse(rawId.toString()) != null) {
      parsedId = int.parse(rawId.toString());
    } else if (rawId != null && rawId.toString().trim().isNotEmpty) {
      parsedId = (rawId.toString().hashCode.abs() % 900000) + 100000;
    } else {
      parsedId = 0;
    }

    final rawCount = json['table_count'] ?? json['tableCount'];
    return FloorModel(
      id: parsedId,
      name: (json['name'] ?? json['floor_name'] ?? json['floorName'] ?? '')
          .toString()
          .trim(),
      tableCount: rawCount is int
          ? rawCount
          : int.tryParse(rawCount?.toString() ?? '0') ?? 0,
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
      docId: rawDocId ?? rawId?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'table_count': tableCount,
      'created_at': createdAt,
      if (docId != null) 'doc_id': docId,
    };
  }
}

class TableModel {
  final int id;
  final int floorId;
  final String? floorName;
  final String tableName;
  final String status; // 'Available' | 'Reserved'
  final bool hasActiveOrder;
  final int? activeOrderId;
  final String? activeOrderNumber;
  final String? qrUrl;
  final String? qrDataUrl;
  final String? createdAt;
  final String? docId;
  final String? floorDocId;

  TableModel({
    required this.id,
    required this.floorId,
    this.floorName,
    required this.tableName,
    this.status = 'Available',
    this.hasActiveOrder = false,
    this.activeOrderId,
    this.activeOrderNumber,
    this.qrUrl,
    this.qrDataUrl,
    this.createdAt,
    this.docId,
    this.floorDocId,
  });

  factory TableModel.fromJson(Map<String, dynamic> json) {
    final rawDocId = (json['doc_id'] ?? json['docId'])?.toString();
    final rawId = json['id'] ?? rawDocId;
    int parsedId;
    if (rawId is int) {
      parsedId = rawId;
    } else if (rawId != null && int.tryParse(rawId.toString()) != null) {
      parsedId = int.parse(rawId.toString());
    } else if (rawId != null && rawId.toString().trim().isNotEmpty) {
      parsedId = (rawId.toString().hashCode.abs() % 900000) + 100000;
    } else {
      parsedId = 0;
    }

    final rawFloorDocId =
        (json['floor_doc_id'] ?? json['floorDocId'])?.toString();
    final rawFloorId = json['floor_id'] ?? json['floorId'] ?? rawFloorDocId;
    int parsedFloorId;
    if (rawFloorId is int) {
      parsedFloorId = rawFloorId;
    } else if (rawFloorId != null &&
        int.tryParse(rawFloorId.toString()) != null) {
      parsedFloorId = int.parse(rawFloorId.toString());
    } else if (rawFloorId != null && rawFloorId.toString().trim().isNotEmpty) {
      parsedFloorId = (rawFloorId.toString().hashCode.abs() % 900000) + 100000;
    } else {
      parsedFloorId = 0;
    }

    final rawStatus = (json['status'] ?? json['table_status'] ?? 'Available').toString();

    final rawActiveOrderId = json['active_order_id'] ?? json['activeOrderId'];
    int? parsedActiveOrderId;
    if (rawActiveOrderId is int) {
      parsedActiveOrderId = rawActiveOrderId;
    } else if (rawActiveOrderId != null &&
        int.tryParse(rawActiveOrderId.toString()) != null) {
      parsedActiveOrderId = int.parse(rawActiveOrderId.toString());
    } else if (rawActiveOrderId != null &&
        rawActiveOrderId.toString().trim().isNotEmpty &&
        rawActiveOrderId.toString() != '0') {
      parsedActiveOrderId = (rawActiveOrderId.toString().hashCode.abs() % 1000000);
    }

    final rawHasActive = json['has_active_order'] ?? json['hasActiveOrder'];
    final bool hasActive = rawHasActive == true ||
        rawHasActive == 1 ||
        rawHasActive == '1' ||
        rawHasActive == 'true' ||
        rawStatus.toLowerCase() == 'occupied' ||
        (parsedActiveOrderId != null && parsedActiveOrderId > 0);

    final rawTableName = json['table_name'] ??
        json['tableName'] ??
        json['table_number'] ??
        json['tableNumber'] ??
        json['name'];
    final parsedTableName = (rawTableName?.toString().trim().isNotEmpty ?? false)
        ? rawTableName.toString().trim()
        : (parsedId > 0 ? 'Table $parsedId' : '');

    return TableModel(
      id: parsedId,
      floorId: parsedFloorId,
      floorName: (json['floor_name'] ?? json['floorName']) as String?,
      tableName: parsedTableName,
      status: json['status'] as String? ?? 'Available',
      hasActiveOrder: hasActive,
      activeOrderId: parsedActiveOrderId,
      activeOrderNumber:
          (json['active_order_number'] ?? json['activeOrderNumber']) as String?,
      qrUrl: (json['qr_url'] ?? json['qrUrl']) as String?,
      qrDataUrl: (json['qr_data_url'] ?? json['qrDataUrl']) as String?,
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
      docId: rawDocId ?? rawId?.toString(),
      floorDocId: rawFloorDocId ?? rawFloorId?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'floor_id': floorId,
      'floor_name': floorName,
      'table_name': tableName,
      'table_number': tableName,
      'status': status,
      'has_active_order': hasActiveOrder,
      'active_order_id': activeOrderId,
      'active_order_number': activeOrderNumber,
      'qr_url': qrUrl,
      'qr_data_url': qrDataUrl,
      'created_at': createdAt,
      if (docId != null) 'doc_id': docId,
      if (floorDocId != null) 'floor_doc_id': floorDocId,
    };
  }

  bool get isAvailable => status.toLowerCase() == 'available' && !hasActiveOrder;
  bool get isReserved => status.toLowerCase() == 'reserved' && !hasActiveOrder;
  bool get isOccupied => status.toLowerCase() == 'occupied' || hasActiveOrder;
  bool get isInKitchen => hasActiveOrder;
}
