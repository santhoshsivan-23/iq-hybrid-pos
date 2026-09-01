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
    return FloorModel(
      id: json['id'] is int ? json['id'] : int.parse(json['id'].toString()),
      name: json['name'] as String? ?? '',
      tableCount: json['table_count'] is int
          ? json['table_count']
          : int.tryParse(json['table_count']?.toString() ?? '0') ?? 0,
      createdAt: json['created_at'] as String?,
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
    final rawHasActive = json['has_active_order'];
    final bool hasActive = rawHasActive == true ||
        rawHasActive == 1 ||
        rawHasActive == '1' ||
        rawHasActive == 'true';

    return TableModel(
      id: json['id'] is int ? json['id'] : int.parse(json['id'].toString()),
      floorId: json['floor_id'] is int
          ? json['floor_id']
          : int.parse(json['floor_id'].toString()),
      floorName: json['floor_name'] as String?,
      tableName: json['table_name'] as String? ?? '',
      status: json['status'] as String? ?? 'Available',
      hasActiveOrder: hasActive,
      activeOrderId: json['active_order_id'] is int
          ? json['active_order_id']
          : int.tryParse(json['active_order_id']?.toString() ?? ''),
      activeOrderNumber: json['active_order_number'] as String?,
      qrUrl: json['qr_url'] as String?,
      qrDataUrl: json['qr_data_url'] as String?,
      createdAt: json['created_at'] as String?,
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

  TableModel copyWith({
    int? id,
    int? floorId,
    String? floorName,
    String? tableName,
    String? status,
    bool? hasActiveOrder,
    int? activeOrderId,
    String? activeOrderNumber,
    String? qrUrl,
    String? qrDataUrl,
    String? createdAt,
  }) {
    return TableModel(
      id: id ?? this.id,
      floorId: floorId ?? this.floorId,
      floorName: floorName ?? this.floorName,
      tableName: tableName ?? this.tableName,
      status: status ?? this.status,
      hasActiveOrder: hasActiveOrder ?? this.hasActiveOrder,
      activeOrderId: activeOrderId ?? this.activeOrderId,
      activeOrderNumber: activeOrderNumber ?? this.activeOrderNumber,
      qrUrl: qrUrl ?? this.qrUrl,
      qrDataUrl: qrDataUrl ?? this.qrDataUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  bool get isAvailable => status == 'Available' && !hasActiveOrder;
  bool get isReserved => status == 'Reserved' && !hasActiveOrder;
  bool get isInKitchen => hasActiveOrder;
}
