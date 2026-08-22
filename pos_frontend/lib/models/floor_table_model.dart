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
  final String? qrUrl;
  final String? qrDataUrl;
  final String? createdAt;

  TableModel({
    required this.id,
    required this.floorId,
    this.floorName,
    required this.tableName,
    this.status = 'Available',
    this.qrUrl,
    this.qrDataUrl,
    this.createdAt,
  });

  factory TableModel.fromJson(Map<String, dynamic> json) {
    return TableModel(
      id: json['id'] is int ? json['id'] : int.parse(json['id'].toString()),
      floorId: json['floor_id'] is int
          ? json['floor_id']
          : int.parse(json['floor_id'].toString()),
      floorName: json['floor_name'] as String?,
      tableName: json['table_name'] as String? ?? '',
      status: json['status'] as String? ?? 'Available',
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
      'qr_url': qrUrl,
      'qr_data_url': qrDataUrl,
      'created_at': createdAt,
    };
  }

  bool get isAvailable => status == 'Available';
  bool get isReserved => status == 'Reserved';
}
