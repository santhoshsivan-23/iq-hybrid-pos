import 'dart:convert';
import '../constants/app_constants.dart';
import '../utils/cart_signature.dart';
import '../utils/kitchen_delta.dart';
import '../utils/serving_schedule_helper.dart';
import 'modifier_model.dart';

export 'floor_table_model.dart';
export 'modifier_model.dart';

/// Data shapes the Sub-Terminal POS reads and stores locally.

// ── User ────────────────────────────────────────────

class UserModel {
  final int id;
  final String businessId;
  final String username;
  final String email;
  final String role;
  final String status;

  const UserModel({
    required this.id,
    required this.businessId,
    required this.username,
    required this.email,
    required this.role,
    this.status = 'Active',
  });

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: AppConstants.parseInt(json['id']),
        businessId: json['business_id']?.toString() ?? '',
        username: json['username']?.toString() ?? '',
        email: json['email']?.toString() ?? '',
        role: json['role']?.toString() ?? 'Staff',
        status: json['status']?.toString() ?? 'Active',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'username': username,
        'email': email,
        'role': role,
        'status': status,
      };

  String toJsonString() => jsonEncode(toJson());

  static UserModel fromJsonString(String source) =>
      UserModel.fromJson(jsonDecode(source) as Map<String, dynamic>);
}

// ── Terminal ────────────────────────────────────────

class TerminalModel {
  final int id;
  final String businessId;
  final String terminalName;
  final String terminalCode;
  final String terminalType;
  final String status;

  const TerminalModel({
    required this.id,
    required this.businessId,
    required this.terminalName,
    required this.terminalCode,
    required this.terminalType,
    required this.status,
  });

  static const String typePrimary = 'Primary';
  static const String typeSub = 'Sub';

  bool get isPrimary => terminalType == typePrimary;
  bool get isSub => !isPrimary;

  factory TerminalModel.fromJson(Map<String, dynamic> json) => TerminalModel(
        id: AppConstants.parseInt(json['id']),
        businessId: json['business_id']?.toString() ?? '',
        terminalName: json['terminal_name']?.toString() ?? '',
        terminalCode: json['terminal_code']?.toString() ?? '',
        terminalType: json['terminal_type']?.toString() ?? typeSub,
        status: json['status']?.toString() ?? 'Active',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'terminal_name': terminalName,
        'terminal_code': terminalCode,
        'terminal_type': terminalType,
        'status': status,
      };

  String toJsonString() => jsonEncode(toJson());

  static TerminalModel fromJsonString(String source) =>
      TerminalModel.fromJson(jsonDecode(source) as Map<String, dynamic>);
}

// ── Catalogue ───────────────────────────────────────

class CategoryModel {
  final int id;
  final String name;
  final String? description;
  final String status;

  const CategoryModel({
    required this.id,
    required this.name,
    this.description,
    this.status = 'Active',
  });

  factory CategoryModel.fromJson(Map<String, dynamic> json) => CategoryModel(
        id: AppConstants.parseInt(json['id']),
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString(),
        status: json['status']?.toString() ?? 'Active',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description != null) 'description': description,
        'status': status,
      };

  bool get isActive => status == 'Active';
}

/// Legacy embedded modifier on a `product_type == 'modifier'` product.
class ProductModifierModel {
  final int? id;
  final int? productId;
  final String name;
  final double price;

  const ProductModifierModel({
    this.id,
    this.productId,
    required this.name,
    required this.price,
  });

  factory ProductModifierModel.fromJson(Map<String, dynamic> json) =>
      ProductModifierModel(
        id: json['id'] == null ? null : AppConstants.parseInt(json['id']),
        productId: json['product_id'] == null
            ? null
            : AppConstants.parseInt(json['product_id']),
        name: json['name']?.toString() ?? '',
        price: AppConstants.parseDouble(json['price']),
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        if (productId != null) 'product_id': productId,
        'name': name,
        'price': price,
      };
}

class ProductModel {
  final int id;
  final String name;
  final String? subtitle;
  final int? categoryId;
  final String? categoryName;
  final String? sku;
  final String? barcode;
  final String? brand;
  final double price;
  final String status;
  final String stockStatus;
  final bool trackStock;
  final int? stock;
  final String? imageUrl;
  final String? localImagePath;
  final String productType; // 'normal' | 'modifier' | 'combo'
  final List<ProductModifierModel> modifiers;
  final List<ModifierSetModel> modifierSets;
  final List<ProductModel> comboItems;
  final String? createdAt;
  final String? updatedAt;
  final String? servingStartDate;
  final String? servingEndDate;
  final String? servingStartTime;
  final String? servingEndTime;
  final String? servingDays;
  final int? servingSequence;

  const ProductModel({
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
    this.trackStock = false,
    this.stock,
    this.imageUrl,
    this.localImagePath,
    this.productType = 'normal',
    this.modifiers = const [],
    this.modifierSets = const [],
    this.comboItems = const [],
    this.createdAt,
    this.updatedAt,
    this.servingStartDate,
    this.servingEndDate,
    this.servingStartTime,
    this.servingEndTime,
    this.servingDays,
    this.servingSequence,
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    final trackStockVal = json['track_stock'] == true ||
        json['track_stock'] == 1 ||
        json['track_stock'] == '1' ||
        json['track_stock'] == 'true';
    final parsedStock = json['stock'] != null
        ? AppConstants.parseInt(json['stock'])
        : null;

    return ProductModel(
      id: AppConstants.parseInt(json['id']),
      name: json['name']?.toString() ?? '',
      subtitle: json['subtitle']?.toString(),
      categoryId: json['category_id'] == null
          ? null
          : AppConstants.parseInt(json['category_id']),
      categoryName: json['category_name']?.toString(),
      sku: json['sku']?.toString(),
      barcode: json['barcode']?.toString(),
      brand: json['brand']?.toString(),
      price: AppConstants.parseDouble(json['price']),
      status: json['status']?.toString() ?? 'Active',
      stockStatus: json['stock_status']?.toString() ?? 'InStock',
      trackStock: trackStockVal,
      stock: trackStockVal ? (parsedStock ?? 0) : null,
      imageUrl: json['image_url']?.toString(),
      localImagePath: json['local_image_path']?.toString(),
      productType: json['product_type']?.toString() ?? 'normal',
      modifiers: (json['modifiers'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) =>
              ProductModifierModel.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      modifierSets: (json['modifier_sets'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((s) => ModifierSetModel.fromJson(Map<String, dynamic>.from(s)))
          .toList(),
      comboItems: (json['combo_items'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((c) => ProductModel.fromJson(Map<String, dynamic>.from(c)))
          .toList(),
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
      servingStartDate:
          ServingScheduleHelper.normalizeDateYmd(json['serving_start_date']),
      servingEndDate:
          ServingScheduleHelper.normalizeDateYmd(json['serving_end_date']),
      servingStartTime:
          ServingScheduleHelper.normalizeTimeHms(json['serving_start_time']),
      servingEndTime:
          ServingScheduleHelper.normalizeTimeHms(json['serving_end_time']),
      servingDays: ServingScheduleHelper.normalizeDaysCsv(json['serving_days']),
      servingSequence:
          ServingScheduleHelper.normalizeSequence(json['serving_sequence']),
    );
  }

  Map<String, dynamic> toJson() => {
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
        'track_stock': trackStock ? 1 : 0,
        'stock': stock,
        'image_url': imageUrl,
        'local_image_path': localImagePath,
        'product_type': productType,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
        'modifier_sets': modifierSets.map((s) => s.toJson()).toList(),
        'combo_items': comboItems.map((c) => c.toJson()).toList(),
        'created_at': createdAt,
        'updated_at': updatedAt,
        'serving_start_date': servingStartDate,
        'serving_end_date': servingEndDate,
        'serving_start_time': servingStartTime,
        'serving_end_time': servingEndTime,
        'serving_days': servingDays,
        'serving_sequence': servingSequence,
      };

  ProductModel copyWith({
    int? id,
    String? name,
    String? subtitle,
    int? categoryId,
    String? categoryName,
    String? sku,
    String? barcode,
    String? brand,
    double? price,
    String? status,
    String? stockStatus,
    bool? trackStock,
    int? stock,
    String? imageUrl,
    String? localImagePath,
    bool clearLocalImagePath = false,
    String? productType,
    List<ProductModifierModel>? modifiers,
    List<ModifierSetModel>? modifierSets,
    List<ProductModel>? comboItems,
    String? createdAt,
    String? updatedAt,
    String? servingStartDate,
    String? servingEndDate,
    String? servingStartTime,
    String? servingEndTime,
    String? servingDays,
    int? servingSequence,
    bool clearServingSchedule = false,
  }) {
    return ProductModel(
      id: id ?? this.id,
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      brand: brand ?? this.brand,
      price: price ?? this.price,
      status: status ?? this.status,
      stockStatus: stockStatus ?? this.stockStatus,
      trackStock: trackStock ?? this.trackStock,
      stock: stock ?? this.stock,
      imageUrl: imageUrl ?? this.imageUrl,
      localImagePath:
          clearLocalImagePath ? null : (localImagePath ?? this.localImagePath),
      productType: productType ?? this.productType,
      modifiers: modifiers ?? this.modifiers,
      modifierSets: modifierSets ?? this.modifierSets,
      comboItems: comboItems ?? this.comboItems,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      servingStartDate: clearServingSchedule
          ? null
          : (servingStartDate ?? this.servingStartDate),
      servingEndDate:
          clearServingSchedule ? null : (servingEndDate ?? this.servingEndDate),
      servingStartTime: clearServingSchedule
          ? null
          : (servingStartTime ?? this.servingStartTime),
      servingEndTime:
          clearServingSchedule ? null : (servingEndTime ?? this.servingEndTime),
      servingDays:
          clearServingSchedule ? null : (servingDays ?? this.servingDays),
      servingSequence:
          clearServingSchedule ? null : (servingSequence ?? this.servingSequence),
    );
  }

  bool get isActive => status == 'Active';
  bool get isOutOfStock =>
      stockStatus == 'OutOfStock' || (trackStock && (stock ?? 0) <= 0);
  bool get isInStock => !isOutOfStock;
  bool get isUnlimited => !trackStock;
  int get availableQuantity => trackStock ? (stock ?? 0) : 999999;
  bool get isSellable => isActive && isInStock && (isUnlimited || (stock ?? 0) > 0);
  bool get isNormal => productType == 'normal';
  bool get isModifier => productType == 'modifier';
  bool get isCombo => productType == 'combo';

  bool get hasServingSchedule =>
      servingStartDate != null ||
      servingEndDate != null ||
      servingStartTime != null ||
      servingEndTime != null ||
      servingDays != null ||
      servingSequence != null;

  bool isAvailableByServingSchedule([DateTime? now]) =>
      ServingScheduleHelper.isProductAvailableAt(this, now);

  String? get resolvedImageUrl => AppConstants.resolveImageUrl(imageUrl);

  /// Kept as an alias so existing callers & tests on `absoluteImageUrl` keep working.
  String? get absoluteImageUrl => resolvedImageUrl;
}

// ── Cart ────────────────────────────────────────────

/// One line in a cart supporting legacy per-product modifiers, centralized
/// Modifier Sets (`modifierEntries`), and Combo included-item selections
/// (`comboSelections`).
class CartItem {
  final ProductModel product;
  int quantity;
  final List<ProductModifierModel> selectedModifiers;
  final List<SelectedModifierEntry> modifierEntries;
  final List<SelectedComboItemConfig> comboSelections;
  final double? customPrice;

  CartItem({
    required this.product,
    this.quantity = 1,
    List<ProductModifierModel>? selectedModifiers,
    this.modifierEntries = const [],
    this.comboSelections = const [],
    this.customPrice,
  }) : selectedModifiers = selectedModifiers ?? const [];

  static double _round2(double v) => ((v + (v >= 0 ? 1e-9 : -1e-9)) * 100.0).roundToDouble() / 100.0;

  double get defaultUnitPrice {
    if (product.isCombo) {
      if (comboSelections.isNotEmpty) {
        return _round2(
          product.price +
              comboSelections.fold<double>(0, (s, c) => s + c.modifiersTotal),
        );
      }
      return _round2(product.price);
    }
    if (modifierEntries.isNotEmpty) {
      return _round2(
        product.price +
            modifierEntries.fold<double>(
              0,
              (sum, m) => sum + m.totalPerParentUnit,
            ),
      );
    }
    return _round2(
      product.price + selectedModifiers.fold<double>(0, (sum, m) => sum + m.price),
    );
  }

  double get unitPrice => customPrice != null ? _round2(customPrice!) : defaultUnitPrice;

  double get lineTotal => _round2(unitPrice * quantity);

  CartItem copyWith({
    ProductModel? product,
    int? quantity,
    List<ProductModifierModel>? selectedModifiers,
    List<SelectedModifierEntry>? modifierEntries,
    List<SelectedComboItemConfig>? comboSelections,
    double? customPrice,
  }) {
    return CartItem(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      selectedModifiers: selectedModifiers ?? this.selectedModifiers,
      modifierEntries: modifierEntries ?? this.modifierEntries,
      comboSelections: comboSelections ?? this.comboSelections,
      customPrice: customPrice ?? this.customPrice,
    );
  }

  String get signature => cartSignatureV2(
        product: product,
        unitPrice: unitPrice,
        legacyModifiers: selectedModifiers,
        modifierEntries: modifierEntries,
        comboSelections: comboSelections,
      );

  Map<String, int> get modifierCounts {
    final counts = <String, int>{};
    if (modifierEntries.isNotEmpty) {
      for (final m in modifierEntries) {
        counts[m.modifierName] = (counts[m.modifierName] ?? 0) + m.quantity;
      }
      return counts;
    }
    for (final m in selectedModifiers) {
      counts[m.name] = (counts[m.name] ?? 0) + 1;
    }
    return counts;
  }

  String get formattedName => formatOrderItemDisplayName(
        product: product,
        modifierEntries: modifierEntries,
        comboSelections: comboSelections,
        legacyModifiers: selectedModifiers,
        formatPrice: AppConstants.money,
      );

  String get kitchenKey => kitchenItemKey(product.id, formattedName, unitPrice);

  Map<String, dynamic> toOrderItem() {
    final modsPayload = buildOrderItemModifiersPayload(
      isCombo: product.isCombo,
      modifierEntries: modifierEntries,
      selectedModifiers: selectedModifiers,
    );
    final comboPayload = product.isCombo && comboSelections.isNotEmpty
        ? comboSelections.map((c) => c.toOrderJson()).toList()
        : null;
    final hasCustom = modifierEntries.isNotEmpty ||
        comboSelections.isNotEmpty ||
        selectedModifiers.isNotEmpty ||
        product.isCombo;

    return {
      'product_id': product.id,
      'product_name': formattedName,
      'product_type': product.productType,
      'base_price': product.price,
      'quantity': quantity,
      'price': unitPrice,
      'modifiers': ?modsPayload,
      'combo_selections': ?comboPayload,
      if (hasCustom) 'preserve_snapshot': true,
    };
  }
}
