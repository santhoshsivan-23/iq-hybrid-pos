import 'dart:convert';

/// A till/station registered in the Terminal Management portal.
///
/// A business has exactly one Primary terminal and any number of Sub terminals.
/// The distinction is not cosmetic: Primary owns receipt and kitchen printing
/// and receives the live order feed, while Sub terminals only create and update
/// orders. [isPrimary] is what the POS gates those features on.
///
/// [printReceipt] is set by the Primary Terminal operator in the Terminals
/// settings screen. When true, any completed order from this terminal triggers
/// the Primary POS to auto-print the customer receipt via its local printers.
class TerminalModel {
  final int id;
  final String businessId;
  final String terminalName;
  final String terminalCode;
  final String terminalType;
  final String status;
  final bool printReceipt;
  final String? createdAt;

  const TerminalModel({
    required this.id,
    required this.businessId,
    required this.terminalName,
    required this.terminalCode,
    required this.terminalType,
    required this.status,
    this.printReceipt = true,
    this.createdAt,
  });

  static const String typePrimary = 'Primary';
  static const String typeSub = 'Sub';

  bool get isPrimary =>
      terminalType.trim().toLowerCase() == 'primary' ||
      terminalType.trim().toLowerCase() == 'main';
  bool get isSub => !isPrimary;
  bool get isActive => status.toLowerCase() == 'active';

  /// Whether this terminal may print receipts and kitchen tickets.
  /// Only the Primary terminal owns printing.
  bool get canPrint => isPrimary && isActive;

  factory TerminalModel.fromJson(Map<String, dynamic> json) {
    // Backend returns TINYINT(1) as integer 0/1. Accept both bool and int.
    bool parsePrintReceipt(dynamic v) {
      if (v == null) return true;
      if (v is bool) return v;
      return v != 0;
    }

    return TerminalModel(
      id: json['id'] is int
          ? json['id'] as int
          : int.tryParse('${json['id']}') ?? 0,
      businessId: json['business_id']?.toString() ?? '',
      terminalName: json['terminal_name']?.toString() ?? '',
      terminalCode: json['terminal_code']?.toString() ?? '',
      terminalType: json['terminal_type']?.toString() ?? typeSub,
      status: json['status']?.toString() ?? 'Active',
      printReceipt: parsePrintReceipt(json['print_receipt']),
      createdAt: json['created_at']?.toString(),
    );
  }

  TerminalModel copyWith({
    int? id,
    String? businessId,
    String? terminalName,
    String? terminalCode,
    String? terminalType,
    String? status,
    bool? printReceipt,
    String? createdAt,
  }) {
    return TerminalModel(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      terminalName: terminalName ?? this.terminalName,
      terminalCode: terminalCode ?? this.terminalCode,
      terminalType: terminalType ?? this.terminalType,
      status: status ?? this.status,
      printReceipt: printReceipt ?? this.printReceipt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_id': businessId,
        'terminal_name': terminalName,
        'terminal_code': terminalCode,
        'terminal_type': terminalType,
        'status': status,
        'print_receipt': printReceipt,
        'created_at': createdAt,
      };

  String toJsonString() => jsonEncode(toJson());

  static TerminalModel fromJsonString(String source) =>
      TerminalModel.fromJson(jsonDecode(source) as Map<String, dynamic>);

  @override
  String toString() =>
      'TerminalModel($id, $terminalName, $terminalType, $status, printReceipt: $printReceipt)';
}
