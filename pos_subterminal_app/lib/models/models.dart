import 'dart:convert';
import '../constants/app_constants.dart';
import '../utils/kitchen_delta.dart';

/// Data shapes the Mobile POS reads from the backend.
///
/// Kept in one file because the mobile app consumes a much narrower slice of
/// the API than the tablet does — it reads the catalogue and the floor plan and
/// writes orders, and nothing here needs the tablet's inventory-editing fields.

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
  final String status;

  const CategoryModel({
    required this.id,
    required this.name,
    this.status = 'Active',
  });

  factory CategoryModel.fromJson(Map<String, dynamic> json) => CategoryModel(
        id: AppConstants.parseInt(json['id']),
        name: json['name']?.toString() ?? '',
        status: json['status']?.toString() ?? 'Active',
      );

  /// The inverse of [CategoryModel.fromJson], so a category can be written to
  /// the local catalogue and read back as the same object.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'status': status,
      };

  bool get isActive => status == 'Active';
}

/// One optional extra on a modifier product — "Extra cheese", "Less spicy".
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

  /// The shop's own code for this product.
  ///
  /// Read but never shown. It is here because the product search used to run on
  /// the server, whose `LIKE` covered the SKU as well as the name — now that the
  /// search is answered from the local catalogue, dropping this field would
  /// quietly stop a waiter finding an item by its code.
  final String? sku;

  final double price;
  final String status;

  /// 'InStock' | 'OutOfStock' — availability, toggled from Inventory on the
  /// main POS. Distinct from any quantity: a dish sells out mid-service
  /// without anyone counting units.
  final String stockStatus;

  final String? imageUrl;
  final String productType;

  /// Extras a modifier product offers. Empty for every other type.
  final List<ProductModifierModel> modifiers;

  /// Products bundled inside a combo. Empty for every other type.
  final List<ProductModel> comboItems;

  const ProductModel({
    required this.id,
    required this.name,
    this.subtitle,
    this.categoryId,
    this.categoryName,
    this.sku,
    required this.price,
    this.status = 'Active',
    this.stockStatus = 'InStock',
    this.imageUrl,
    this.productType = 'normal',
    this.modifiers = const [],
    this.comboItems = const [],
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) => ProductModel(
        id: AppConstants.parseInt(json['id']),
        name: json['name']?.toString() ?? '',
        subtitle: json['subtitle']?.toString(),
        categoryId: json['category_id'] == null
            ? null
            : AppConstants.parseInt(json['category_id']),
        categoryName: json['category_name']?.toString(),
        sku: json['sku']?.toString(),
        price: AppConstants.parseDouble(json['price']),
        status: json['status']?.toString() ?? 'Active',
        // Products predating availability come back null; "unknown" reads as
        // sellable rather than silently off the menu.
        stockStatus: json['stock_status']?.toString() ?? 'InStock',
        imageUrl: json['image_url']?.toString(),
        productType: json['product_type']?.toString() ?? 'normal',
        modifiers: json['modifiers'] is List
            ? (json['modifiers'] as List)
                .map((m) =>
                    ProductModifierModel.fromJson(m as Map<String, dynamic>))
                .toList()
            : const [],
        comboItems: json['combo_items'] is List
            ? (json['combo_items'] as List)
                .map((c) => ProductModel.fromJson(c as Map<String, dynamic>))
                .toList()
            : const [],
      );

  /// The inverse of [ProductModel.fromJson].
  ///
  /// Written whole into the local catalogue so a product comes back off disk
  /// exactly as the API sent it — modifiers and combo contents included, which
  /// are what decide whether a restored line is the same dish to the kitchen.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'category_id': categoryId,
        'category_name': categoryName,
        'sku': sku,
        'price': price,
        'status': status,
        'stock_status': stockStatus,
        'image_url': imageUrl,
        'product_type': productType,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
        'combo_items': comboItems.map((c) => c.toJson()).toList(),
      };

  bool get isActive => status == 'Active';
  bool get isOutOfStock => stockStatus == 'OutOfStock';
  bool get isInStock => !isOutOfStock;

  /// Whether this product may be added to a cart — both conditions in one
  /// place so no screen can check availability and forget the Inactive case.
  bool get isSellable => isActive && isInStock;

  bool get isNormal => productType == 'normal';
  bool get isModifier => productType == 'modifier';
  bool get isCombo => productType == 'combo';

  /// Absolute URL for the thumbnail. Uploads come back as a server-relative
  /// path, which Image.network cannot resolve on its own.
  String? get absoluteImageUrl {
    final raw = imageUrl;
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();

    final uploadsIdx = trimmed.indexOf('/uploads/');
    if (uploadsIdx != -1) {
      final uploadPath = trimmed.substring(uploadsIdx);
      final cleanBase = AppConstants.baseUrl.endsWith('/')
          ? AppConstants.baseUrl.substring(0, AppConstants.baseUrl.length - 1)
          : AppConstants.baseUrl;
      return '$cleanBase$uploadPath';
    }

    if (trimmed.startsWith('uploads/')) {
      final cleanBase = AppConstants.baseUrl.endsWith('/')
          ? AppConstants.baseUrl.substring(0, AppConstants.baseUrl.length - 1)
          : AppConstants.baseUrl;
      return '$cleanBase/$trimmed';
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    final cleanBase = AppConstants.baseUrl.endsWith('/')
        ? AppConstants.baseUrl.substring(0, AppConstants.baseUrl.length - 1)
        : AppConstants.baseUrl;
    final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$cleanBase$cleanPath';
  }
}

// ── Floor plan ──────────────────────────────────────

class FloorModel {
  final int id;
  final String name;
  final int tableCount;

  const FloorModel({
    required this.id,
    required this.name,
    this.tableCount = 0,
  });

  factory FloorModel.fromJson(Map<String, dynamic> json) => FloorModel(
        id: AppConstants.parseInt(json['id']),
        name: json['name']?.toString() ?? '',
        tableCount: AppConstants.parseInt(json['table_count']),
      );
}

class TableModel {
  final int id;
  final int floorId;
  final String? floorName;
  final String tableName;
  final String status;
  final bool hasActiveOrder;

  const TableModel({
    required this.id,
    required this.floorId,
    this.floorName,
    required this.tableName,
    this.status = 'Available',
    this.hasActiveOrder = false,
  });

  factory TableModel.fromJson(Map<String, dynamic> json) {
    final rawActive = json['has_active_order'];
    final bool active = rawActive == true ||
        rawActive == 1 ||
        rawActive == '1' ||
        rawActive == 'true';

    return TableModel(
      id: AppConstants.parseInt(json['id']),
      floorId: AppConstants.parseInt(json['floor_id']),
      floorName: json['floor_name']?.toString(),
      tableName: json['table_name']?.toString() ?? '',
      status: json['status']?.toString() ?? 'Available',
      hasActiveOrder: active,
    );
  }

  bool get isAvailable => status == 'Available' && !hasActiveOrder;
  bool get isReserved => status == 'Reserved' && !hasActiveOrder;
  bool get isInKitchen => hasActiveOrder;
}

// ── Cart ────────────────────────────────────────────

/// One line in a cart. Mutable because quantity changes constantly while an
/// order is being built and rebuilding the list on every tap would be wasteful.
class CartItem {
  final ProductModel product;
  int quantity;

  /// The extras chosen for this line. A modifier picked twice appears twice,
  /// which is how quantity per modifier is represented.
  final List<ProductModifierModel> selectedModifiers;

  CartItem({
    required this.product,
    this.quantity = 1,
    List<ProductModifierModel>? selectedModifiers,
  }) : selectedModifiers = selectedModifiers ?? [];

  /// Price for one of this line.
  ///
  /// A combo charges its own bundle price — the items inside are already paid
  /// for by it. Anything else adds the chosen extras on top of the base price.
  double get unitPrice => product.isCombo
      ? product.price
      : product.price +
          selectedModifiers.fold<double>(0, (sum, m) => sum + m.price);

  double get lineTotal => unitPrice * quantity;

  /// Identity used to decide whether adding a product tops up an existing line
  /// or starts a new one.
  ///
  /// Product alone is not enough: the same coffee with different extras is two
  /// different things to make. A combo's contents are fixed by the product, so
  /// its id already covers them.
  ///
  /// Mirrors `cartSignature` in the tablet POS (`lib/utils/cart_signature.dart`)
  /// — the two apps have to group lines the same way, or the same order would
  /// reach Sales History differently depending on which one rang it.
  String get signature => cartSignature(product, selectedModifiers, unitPrice);

  /// Modifier names collapsed to counts: ["Extra cheese", "Extra cheese"]
  /// becomes {"Extra cheese": 2}, which is how they are shown and printed.
  Map<String, int> get modifierCounts {
    final counts = <String, int>{};
    for (final m in selectedModifiers) {
      counts[m.name] = (counts[m.name] ?? 0) + 1;
    }
    return counts;
  }

  /// The line's name exactly as the orders API stores it.
  ///
  /// Combo contents and chosen extras are folded in as newline-separated
  /// sub-lines, byte-for-byte the same as the tablet POS builds them. The
  /// kitchen ticket and the receipt both render that name verbatim, and the
  /// kitchen's memory of the order is keyed on it, so the two apps have to
  /// agree or the same dish would look like two different ones.
  String get formattedName {
    if (product.isCombo && product.comboItems.isNotEmpty) {
      return '${product.name}\n'
          '${product.comboItems.map((c) => '> ${c.name}').join('\n')}';
    }

    if (selectedModifiers.isNotEmpty) {
      return '${product.name}\n'
          '${modifierCounts.entries.map((e) => e.value > 1 ? '• ${e.key} (x${e.value})' : '• ${e.key}').join('\n')}';
    }

    return product.name;
  }

  /// Identity the kitchen tracks this line by — see [kitchenItemKey].
  ///
  /// Distinct from [signature] on purpose. That one groups taps in the cart and
  /// is built from the live modifier objects; this one has to survive a round
  /// trip through the database, where the extras exist only as the sub-lines
  /// inside [formattedName].
  String get kitchenKey => kitchenItemKey(product.id, formattedName, unitPrice);

  /// Shape the orders API expects for each line.
  Map<String, dynamic> toOrderItem() => {
        'product_id': product.id,
        'product_name': formattedName,
        'quantity': quantity,
        'price': unitPrice,
      };
}

/// Builds a [CartItem.signature] for a configuration that is not in the cart
/// yet, so an incoming tap can be compared against the lines already there.
String cartSignature(
  ProductModel product,
  List<ProductModifierModel> modifiers,
  double unitPrice,
) {
  // Sorted: the same two extras chosen in a different order are the same line.
  final names = modifiers.map((m) => m.name).toList()..sort();
  return '${product.id}|${names.join(',')}|${unitPrice.toStringAsFixed(2)}';
}
