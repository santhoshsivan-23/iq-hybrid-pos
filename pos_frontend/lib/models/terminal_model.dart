import 'dart:convert';

/// A till/station registered in the Terminal Management portal.
///
/// A business has exactly one Primary terminal and any number of Sub terminals.
/// The distinction is not cosmetic: Primary owns receipt and kitchen printing
/// and receives the live order feed, while Sub terminals only create and update
/// orders. [isPrimary] is what the POS gates those features on.
class TerminalModel {
  final int id;
  final String businessId;
  final String terminalName;
  final String terminalCode;
  final String terminalType;
  final String status;
  final String? createdAt;

  const TerminalModel({
    required this.id,
    required this.businessId,
    required this.terminalName,
    required this.terminalCode,
    required this.terminalType,
    required this.status,
    this.createdAt,
  });

  static const String typePrimary = 'Primary';
  static const String typeSub = 'Sub';

  bool get isPrimary => terminalType == typePrimary;
  bool get isSub => !isPrimary;
  bool get isActive => status == 'Active';

  /// Whether this terminal may print receipts and kitchen tickets.
  ///
  /// Reads as a tautology today, but the call sites say what they mean instead
  /// of testing the type directly, so a future third terminal type changes
  /// this one line rather than every print button.
  bool get canPrint => isPrimary;

  factory TerminalModel.fromJson(Map<String, dynamic> json) {
    return TerminalModel(
      id: json['id'] is int
          ? json['id'] as int
          : int.tryParse('${json['id']}') ?? 0,
      businessId: json['business_id']?.toString() ?? '',
      terminalName: json['terminal_name']?.toString() ?? '',
      terminalCode: json['terminal_code']?.toString() ?? '',
      terminalType: json['terminal_type']?.toString() ?? typeSub,
      status: json['status']?.toString() ?? 'Active',
      createdAt: json['created_at']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'terminal_name': terminalName,
        'terminal_code': terminalCode,
        'terminal_type': terminalType,
        'status': status,
        'created_at': createdAt,
      };

  String toJsonString() => jsonEncode(toJson());

  static TerminalModel fromJsonString(String source) =>
      TerminalModel.fromJson(jsonDecode(source) as Map<String, dynamic>);

  @override
  String toString() =>
      'TerminalModel($id, $terminalName, $terminalType, $status)';
}
