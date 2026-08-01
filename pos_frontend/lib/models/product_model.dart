import 'product_modifier_model.dart';

class ProductModel {
  final int id;
  final String name;
  final String? subtitle;
  final int? categoryId;
  final String? categoryName;
  final String? sku;
  final String? brand;
  final double price;
  final String status;
  final String? imageUrl;
  final String productType; // 'normal' | 'modifier' | 'combo'
  final List<ProductModifierModel> modifiers;
  final List<ProductModel> comboItems;
  final String? createdAt;
  final String? updatedAt;

  ProductModel({
    required this.id,
    required this.name,
    this.subtitle,
    this.categoryId,
    this.categoryName,
    this.sku,
    this.brand,
    required this.price,
    this.status = 'Active',
    this.imageUrl,
    this.productType = 'normal',
    this.modifiers = const [],
    this.comboItems = const [],
    this.createdAt,
    this.updatedAt,
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    return ProductModel(
      id: json['id'] is int ? json['id'] : int.parse(json['id'].toString()),
      name: json['name'] as String? ?? '',
      subtitle: json['subtitle'] as String?,
      categoryId: json['category_id'] != null
          ? (json['category_id'] is int
              ? json['category_id']
              : int.tryParse(json['category_id'].toString()))
          : null,
      categoryName: json['category_name'] as String?,
      sku: json['sku'] as String?,
      brand: json['brand'] as String?,
      price: json['price'] != null
          ? (json['price'] is num
              ? (json['price'] as num).toDouble()
              : double.tryParse(json['price'].toString()) ?? 0.0)
          : 0.0,
      status: json['status'] as String? ?? 'Active',
      imageUrl: json['image_url'] as String?,
      productType: json['product_type'] as String? ?? 'normal',
      modifiers: json['modifiers'] != null && json['modifiers'] is List
          ? (json['modifiers'] as List)
              .map((m) => ProductModifierModel.fromJson(m as Map<String, dynamic>))
              .toList()
          : [],
      comboItems: json['combo_items'] != null && json['combo_items'] is List
          ? (json['combo_items'] as List)
              .map((c) => ProductModel.fromJson(c as Map<String, dynamic>))
              .toList()
          : [],
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'subtitle': subtitle,
      'category_id': categoryId,
      'category_name': categoryName,
      'sku': sku,
      'brand': brand,
      'price': price,
      'status': status,
      'image_url': imageUrl,
      'product_type': productType,
      'modifiers': modifiers.map((m) => m.toJson()).toList(),
      'combo_items': comboItems.map((c) => c.toJson()).toList(),
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  bool get isActive => status == 'Active';
  bool get isNormal => productType == 'normal';
  bool get isModifier => productType == 'modifier';
  bool get isCombo => productType == 'combo';
}

class InventoryStats {
  final int totalProducts;
  final int totalCategories;
  final int activeItems;

  InventoryStats({
    this.totalProducts = 0,
    this.totalCategories = 0,
    this.activeItems = 0,
  });

  factory InventoryStats.fromJson(Map<String, dynamic> json) {
    return InventoryStats(
      totalProducts: json['totalProducts'] is int
          ? json['totalProducts']
          : int.tryParse(json['totalProducts']?.toString() ?? '0') ?? 0,
      totalCategories: json['totalCategories'] is int
          ? json['totalCategories']
          : int.tryParse(json['totalCategories']?.toString() ?? '0') ?? 0,
      activeItems: json['activeItems'] is int
          ? json['activeItems']
          : int.tryParse(json['activeItems']?.toString() ?? '0') ?? 0,
    );
  }
}
