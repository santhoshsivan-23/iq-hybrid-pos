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

  /// The licensing identity, minted once at registration and never changed.
  /// Shared with the IQ Admin console, which approves and renews against it.
  /// Empty for accounts created before licensing existed.
  final String customerId;

  final String companyName;
  final String ownerName;
  final String username;
  final String email;
  final String phone;
  final String industry;
  final String role;
  final String status;
  final String? createdAt;

  /// `YYYY-MM-DD` the business's license runs out, or null when it carries no
  /// expiry. The date belongs to the business, not to this user — every account
  /// of the business reads back the same one.
  final String? expirationDate;

  /// Whole days until [expirationDate]; negative once past, null when there is
  /// no expiry. Used to warn before the license actually lapses.
  final int? licenseDaysRemaining;

  const UserModel({
    required this.id,
    required this.businessId,
    this.customerId = '',
    this.companyName = '',
    this.ownerName = '',
    required this.username,
    required this.email,
    this.phone = '',
    this.industry = '',
    required this.role,
    this.status = 'Active',
    this.createdAt,
    this.expirationDate,
    this.licenseDaysRemaining,
  });

  /// True for the business owner, who may reach the admin-only screens — and
  /// who is the only account allowed to request a license renewal.
  bool get isAdmin => role == 'Admin';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '') ?? 0);
    final rawRemaining = json['license_days_remaining'] ?? json['licenseDaysRemaining'];

    return UserModel(
      id: parsedId,
      businessId: json['business_id']?.toString() ?? json['businessId']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? json['customerId']?.toString() ?? '',
      companyName: json['company_name']?.toString() ?? json['companyName']?.toString() ?? '',
      ownerName: json['owner_name']?.toString() ?? json['ownerName']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      industry: json['industry']?.toString() ?? '',
      role: json['role']?.toString() ?? 'Staff',
      status: json['status']?.toString() ?? 'Active',
      createdAt: json['created_at']?.toString() ?? json['createdAt']?.toString(),
      expirationDate: json['expiration_date']?.toString() ?? json['expirationDate']?.toString(),
      licenseDaysRemaining: rawRemaining is num ? rawRemaining.toInt() : null,
    );
  }

  UserModel copyWith({
    int? id,
    String? businessId,
    String? customerId,
    String? companyName,
    String? ownerName,
    String? username,
    String? email,
    String? phone,
    String? industry,
    String? role,
    String? status,
    String? createdAt,
    String? expirationDate,
    int? licenseDaysRemaining,
  }) {
    return UserModel(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      customerId: customerId ?? this.customerId,
      companyName: companyName ?? this.companyName,
      ownerName: ownerName ?? this.ownerName,
      username: username ?? this.username,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      industry: industry ?? this.industry,
      role: role ?? this.role,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      expirationDate: expirationDate ?? this.expirationDate,
      licenseDaysRemaining: licenseDaysRemaining ?? this.licenseDaysRemaining,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'customer_id': customerId,
        'company_name': companyName,
        'owner_name': ownerName,
        'username': username,
        'email': email,
        'phone': phone,
        'industry': industry,
        'role': role,
        'status': status,
        'created_at': createdAt,
        'expiration_date': expirationDate,
        'license_days_remaining': licenseDaysRemaining,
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
