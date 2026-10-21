import '../constants/app_constants.dart';
import 'product_modifier_model.dart';

class ProductModel {
  final int id;
  final String name;
  final String? subtitle;
  final int? categoryId;
  final String? categoryName;
  /// The shop's own code for this product — and the value its barcode carries.
  ///
  /// One string does both jobs: a label is generated from the SKU, a scan
  /// reads the SKU back, and the lookup matches on it. Nothing generates a
  /// separate number and nothing rewrites the SKU to make it scannable.
  final String? sku;

  /// A manufacturer's number stored against this product before the SKU became
  /// the barcode.
  ///
  /// Legacy: nothing writes it any more and no form shows it. It is still read
  /// so that a product set up under the old scheme keeps scanning — see
  /// [scanCode], which prefers the SKU and falls back to this.
  final String? barcode;

  final String? brand;
  final double price;
  final String status;

  /// 'InStock' | 'OutOfStock' — availability, toggled from the Inventory list.
  ///
  /// Separate from any quantity: the kitchen marks a dish sold out mid-service
  /// without counting units.
  final String stockStatus;

  final String? imageUrl;

  /// The local filesystem path where this product's image has been downloaded
  /// and stored during a sync. Null when the product has no image or the sync
  /// has not yet run. When present, the UI reads from this file instead of
  /// fetching from [imageUrl] over the network.
  final String? localImagePath;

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
    this.barcode,
    this.brand,
    required this.price,
    this.status = 'Active',
    this.stockStatus = 'InStock',
    this.imageUrl,
    this.localImagePath,
    this.productType = 'normal',
    this.modifiers = const [],
    this.comboItems = const [],
    this.createdAt,
    this.updatedAt,
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '') ?? 0);
    final rawCatId = json['category_id'] ?? json['categoryId'];
    final parsedCatId = rawCatId != null
        ? (rawCatId is int ? rawCatId : int.tryParse(rawCatId.toString()))
        : null;

    final rawPrice = json['price'];
    final parsedPrice = rawPrice != null
        ? (rawPrice is num ? rawPrice.toDouble() : (double.tryParse(rawPrice.toString()) ?? 0.0))
        : 0.0;

    final rawModifiers = json['modifiers'];
    final rawComboItems = json['combo_items'] ?? json['comboItems'];

    return ProductModel(
      id: parsedId,
      name: json['name'] as String? ?? '',
      subtitle: json['subtitle'] as String?,
      categoryId: parsedCatId,
      categoryName: (json['category_name'] ?? json['categoryName']) as String?,
      sku: json['sku'] as String?,
      barcode: json['barcode']?.toString(),
      brand: json['brand'] as String?,
      price: parsedPrice,
      status: json['status'] as String? ?? 'Active',
      stockStatus: (json['stock_status'] ?? json['stockStatus']) as String? ?? 'InStock',
      imageUrl: (json['image_url'] ?? json['imageUrl']) as String?,
      localImagePath: (json['local_image_path'] ?? json['localImagePath']) as String?,
      productType: (json['product_type'] ?? json['productType']) as String? ?? 'normal',
      modifiers: rawModifiers is List
          ? rawModifiers
              .map((m) => ProductModifierModel.fromJson(m as Map<String, dynamic>))
              .toList()
          : [],
      comboItems: rawComboItems is List
          ? rawComboItems
              .map((c) => ProductModel.fromJson(c as Map<String, dynamic>))
              .toList()
          : [],
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
      updatedAt: (json['updated_at'] ?? json['updatedAt'])?.toString(),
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
      'barcode': barcode,
      'brand': brand,
      'price': price,
      'status': status,
      'stock_status': stockStatus,
      'image_url': imageUrl,
      'local_image_path': localImagePath,
      'product_type': productType,
      'modifiers': modifiers.map((m) => m.toJson()).toList(),
      'combo_items': comboItems.map((c) => c.toJson()).toList(),
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  bool get isActive => status == 'Active';
  bool get isOutOfStock => stockStatus == 'OutOfStock';
  bool get isInStock => !isOutOfStock;

  /// Absolute network URL resolved against AppConstants.baseUrl.
  String? get resolvedImageUrl => AppConstants.resolveImageUrl(imageUrl);

  /// Whether this product may be added to a cart.
  ///
  /// Both conditions in one place so no ordering screen can check availability
  /// and forget the Inactive case, or the other way round.
  bool get isSellable => isActive && isInStock;

  /// The value this product's barcode carries, and the value a scan of it
  /// comes back as.
  ///
  /// The SKU, whenever there is one. [barcode] is the fallback for products
  /// set up before the SKU became the barcode; it is never preferred, because
  /// the SKU is what every label printed from now on will hold.
  ///
  /// Null means the product cannot be scanned at all — give it a SKU.
  String? get scanCode {
    final code = sku?.trim();
    if (code != null && code.isNotEmpty) return code;

    final legacy = barcode?.trim();
    if (legacy != null && legacy.isNotEmpty) return legacy;
    return null;
  }

  /// Whether a scanner can find this product.
  bool get isScannable => scanCode != null;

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
