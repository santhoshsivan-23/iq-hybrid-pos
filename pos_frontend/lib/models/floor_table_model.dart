class FloorModel {
  final int id;
  final String name;
  final int tableCount;
  final String? createdAt;

  FloorModel({
    required this.id,
    required this.name,
    this.tableCount = 0,
    this.createdAt,
  });

  factory FloorModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '') ?? 0);
    final rawCount = json['table_count'] ?? json['tableCount'];
    return FloorModel(
      id: parsedId,
      name: json['name'] as String? ?? '',
      tableCount: rawCount is int
          ? rawCount
          : int.tryParse(rawCount?.toString() ?? '0') ?? 0,
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'table_count': tableCount,
      'created_at': createdAt,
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
  });

  factory TableModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '') ?? 0);
    final rawFloorId = json['floor_id'] ?? json['floorId'];
    final parsedFloorId = rawFloorId is int ? rawFloorId : (int.tryParse(rawFloorId?.toString() ?? '') ?? 0);

    final rawHasActive = json['has_active_order'] ?? json['hasActiveOrder'];
    final bool hasActive = rawHasActive == true ||
        rawHasActive == 1 ||
        rawHasActive == '1' ||
        rawHasActive == 'true';

    final rawActiveOrderId = json['active_order_id'] ?? json['activeOrderId'];
    final parsedActiveOrderId = rawActiveOrderId is int
        ? rawActiveOrderId
        : int.tryParse(rawActiveOrderId?.toString() ?? '');

    return TableModel(
      id: parsedId,
      floorId: parsedFloorId,
      floorName: (json['floor_name'] ?? json['floorName']) as String?,
      tableName: (json['table_name'] ?? json['tableName']) as String? ?? '',
      status: json['status'] as String? ?? 'Available',
      hasActiveOrder: hasActive,
      activeOrderId: parsedActiveOrderId,
      activeOrderNumber: (json['active_order_number'] ?? json['activeOrderNumber']) as String?,
      qrUrl: (json['qr_url'] ?? json['qrUrl']) as String?,
      qrDataUrl: (json['qr_data_url'] ?? json['qrDataUrl']) as String?,
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'floor_id': floorId,
      'floor_name': floorName,
      'table_name': tableName,
      'status': status,
      'has_active_order': hasActiveOrder,
      'active_order_id': activeOrderId,
      'active_order_number': activeOrderNumber,
      'qr_url': qrUrl,
      'qr_data_url': qrDataUrl,
      'created_at': createdAt,
    };
  }

  bool get isAvailable => status == 'Available' && !hasActiveOrder;
  bool get isReserved => status == 'Reserved' && !hasActiveOrder;
  bool get isInKitchen => hasActiveOrder;
}
