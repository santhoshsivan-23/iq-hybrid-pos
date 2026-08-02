import 'dart:convert';
import '../constants/app_constants.dart';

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

  bool get isActive => status == 'Active';
}

class ProductModel {
  final int id;
  final String name;
  final String? subtitle;
  final int? categoryId;
  final String? categoryName;
  final double price;
  final String status;
  final String? imageUrl;
  final String productType;

  const ProductModel({
    required this.id,
    required this.name,
    this.subtitle,
    this.categoryId,
    this.categoryName,
    required this.price,
    this.status = 'Active',
    this.imageUrl,
    this.productType = 'normal',
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) => ProductModel(
        id: AppConstants.parseInt(json['id']),
        name: json['name']?.toString() ?? '',
        subtitle: json['subtitle']?.toString(),
        categoryId: json['category_id'] == null
            ? null
            : AppConstants.parseInt(json['category_id']),
        categoryName: json['category_name']?.toString(),
        price: AppConstants.parseDouble(json['price']),
        status: json['status']?.toString() ?? 'Active',
        imageUrl: json['image_url']?.toString(),
        productType: json['product_type']?.toString() ?? 'normal',
      );

  bool get isActive => status == 'Active';

  /// Absolute URL for the thumbnail. Uploads come back as a server-relative
  /// path, which Image.network cannot resolve on its own.
  String? get absoluteImageUrl {
    final raw = imageUrl;
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return '${AppConstants.baseUrl}${raw.startsWith('/') ? '' : '/'}$raw';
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

  const TableModel({
    required this.id,
    required this.floorId,
    this.floorName,
    required this.tableName,
    this.status = 'Available',
  });

  factory TableModel.fromJson(Map<String, dynamic> json) => TableModel(
        id: AppConstants.parseInt(json['id']),
        floorId: AppConstants.parseInt(json['floor_id']),
        floorName: json['floor_name']?.toString(),
        tableName: json['table_name']?.toString() ?? '',
        status: json['status']?.toString() ?? 'Available',
      );

  bool get isAvailable => status == 'Available';
  bool get isReserved => !isAvailable;
}

// ── Cart ────────────────────────────────────────────

/// One line in a cart. Mutable because quantity changes constantly while an
/// order is being built and rebuilding the list on every tap would be wasteful.
class CartItem {
  final ProductModel product;
  int quantity;

  CartItem({required this.product, this.quantity = 1});

  double get lineTotal => product.price * quantity;

  /// Shape the orders API expects for each line.
  Map<String, dynamic> toOrderItem() => {
        'product_id': product.id,
        'product_name': product.name,
        'quantity': quantity,
        'price': product.price,
      };
}
