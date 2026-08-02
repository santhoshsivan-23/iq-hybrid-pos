import 'dart:convert';

/// Represents an authenticated user returned from the backend.
///
/// Two kinds of account arrive through this model. The business owner is
/// created at registration and has the full company profile. Staff accounts are
/// created from the Terminal Management portal and carry only a username,
/// email and password — their `company_name`, `phone` and `industry` are null,
/// so those fields are optional here and read back as empty strings.
class UserModel {
  final int id;
  final String businessId;
  final String companyName;
  final String username;
  final String email;
  final String phone;
  final String industry;
  final String role;
  final String status;
  final String? createdAt;

  const UserModel({
    required this.id,
    required this.businessId,
    this.companyName = '',
    required this.username,
    required this.email,
    this.phone = '',
    this.industry = '',
    required this.role,
    this.status = 'Active',
    this.createdAt,
  });

  /// True for the business owner, who may reach the admin-only screens.
  bool get isAdmin => role == 'Admin';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as int,
      businessId: json['business_id']?.toString() ?? '',
      companyName: json['company_name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      industry: json['industry']?.toString() ?? '',
      role: json['role']?.toString() ?? 'Staff',
      status: json['status']?.toString() ?? 'Active',
      createdAt: json['created_at']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'company_name': companyName,
        'username': username,
        'email': email,
        'phone': phone,
        'industry': industry,
        'role': role,
        'status': status,
        'created_at': createdAt,
      };

  /// Serialize to a JSON string (for SharedPreferences storage).
  String toJsonString() => jsonEncode(toJson());

  /// Deserialize from a JSON string (from SharedPreferences).
  static UserModel fromJsonString(String jsonString) {
    return UserModel.fromJson(jsonDecode(jsonString) as Map<String, dynamic>);
  }

  @override
  String toString() =>
      'UserModel(id: $id, businessId: $businessId, username: $username, role: $role)';
}
