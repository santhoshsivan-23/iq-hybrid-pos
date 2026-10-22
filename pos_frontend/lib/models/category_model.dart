class CategoryModel {
  final int id;
  final String name;
  final String? description;
  final String status;
  final int sortOrder;
  final String? imageUrl;
  final String? createdAt;
  final String? updatedAt;

  CategoryModel({
    required this.id,
    required this.name,
    this.description,
    this.status = 'Active',
    this.sortOrder = 0,
    this.imageUrl,
    this.createdAt,
    this.updatedAt,
  });

  factory CategoryModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '') ?? 0);
    final rawOrder = json['sort_order'] ?? json['sortOrder'];
    final parsedOrder = rawOrder is int ? rawOrder : (int.tryParse(rawOrder?.toString() ?? '') ?? 0);
    return CategoryModel(
      id: parsedId,
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
      status: json['status'] as String? ?? 'Active',
      sortOrder: parsedOrder,
      imageUrl: (json['image_url'] ?? json['imageUrl'])?.toString(),
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
      updatedAt: (json['updated_at'] ?? json['updatedAt'])?.toString(),
    );
  }

  CategoryModel copyWith({
    int? id,
    String? name,
    String? description,
    String? status,
    int? sortOrder,
    String? imageUrl,
    String? createdAt,
    String? updatedAt,
  }) {
    return CategoryModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      status: status ?? this.status,
      sortOrder: sortOrder ?? this.sortOrder,
      imageUrl: imageUrl ?? this.imageUrl,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'status': status,
      'sort_order': sortOrder,
      'image_url': imageUrl,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  bool get isActive => status == 'Active';
}
