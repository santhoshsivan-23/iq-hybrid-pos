import 'dart:convert';

/// Represents an authenticated user returned from the backend.
class UserModel {
  final int id;
  final String businessId;
  final String companyName;
  final String username;
  final String email;
  final String phone;
  final String industry;
  final String role;
  final String? createdAt;

  const UserModel({
    required this.id,
    required this.businessId,
    required this.companyName,
    required this.username,
    required this.email,
    required this.phone,
    required this.industry,
    required this.role,
    this.createdAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as int,
      businessId: json['business_id'] as String,
      companyName: json['company_name'] as String,
      username: json['username'] as String,
      email: json['email'] as String,
      phone: json['phone'] as String,
      industry: json['industry'] as String,
      role: json['role'] as String,
      createdAt: json['created_at'] as String?,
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
